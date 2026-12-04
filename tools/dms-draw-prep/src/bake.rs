use std::path::Path;

use anyhow::{Context, Result};
use image::{GrayImage, RgbaImage};
use serde::{Deserialize, Serialize};

use crate::plan::Event;
use crate::raster;
use crate::strokes::Stroke;

pub const META_VERSION: u32 = 1;
pub const DRAWING_FILE: &str = "drawing.png";
pub const TIMING_FILE: &str = "timing.png";
pub const META_FILE: &str = "meta.json";

const ATTRIBUTE_COVERAGE: f32 = 0.35;
const HUE_SEED: f32 = 7.31;
const HUE_WIDTH: f32 = 0.013;
const LENGTH_FLOOR: f32 = 1e-6;
const ARRIVAL_SCALE: f32 = 250.0;
const UNCOVERED_R: u8 = 255;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct Meta {
    pub version: u32,
    pub source_sha256: String,
    pub width: u32,
    pub height: u32,
    pub timing_width: u32,
    pub timing_height: u32,
    pub focus: [f32; 2],
    pub stroke_count: usize,
    #[serde(default)]
    pub profile: Option<String>,
    #[serde(default)]
    pub choreography: Option<String>,
    #[serde(default)]
    pub pens: Option<usize>,
    #[serde(default)]
    pub detail: Option<String>,
}

/// Bakes ordered stroke events into a static RGBA8 timing map for single-pass GLSL playback.
///
/// Channel encoding:
/// - R: earliest stroke arrival [0..250] representing normalized [0..1]; 255 marks uncovered pixels
/// - G: rainbow hue seed (`fract(start * 7.31 + width * 0.013)`)
/// - B: normalized arc-length `s` along the stroke [0..255]
/// - A: max capsule coverage [0..255]
pub fn bake_timing(strokes: &[Stroke], events: &[Event], timing_size: [usize; 2]) -> RgbaImage {
    let [width, height] = timing_size;
    let total_pixels = width * height;
    let mut best_arrival = vec![f32::INFINITY; total_pixels];
    let mut best_hue = vec![0.0f32; total_pixels];
    let mut best_s = vec![0.0f32; total_pixels];
    let mut best_cov = vec![0.0f32; total_pixels];

    for event in events {
        let stroke = &strokes[event.stroke];
        if stroke.points.len() < 2 {
            continue;
        }
        let mut lengths = Vec::with_capacity(stroke.points.len());
        lengths.push(0.0f32);
        for pair in stroke.points.windows(2) {
            let run = (pair[1][0] - pair[0][0]).hypot(pair[1][1] - pair[0][1]);
            lengths.push(lengths[lengths.len() - 1] + run);
        }
        let total = lengths[lengths.len() - 1].max(LENGTH_FLOOR);
        let span = event.end - event.start;
        let hue = (event.start * HUE_SEED + stroke.width * HUE_WIDTH).rem_euclid(1.0);

        for (pair, run) in stroke.points.windows(2).zip(lengths.windows(2)) {
            let s0 = run[0] / total;
            let s1 = run[1] / total;
            let t0 = event.start + span * s0;
            let t1 = event.start + span * s1;
            raster::stamp(pair[0], pair[1], stroke.width, timing_size, |idx, cov, frac| {
                best_cov[idx] = best_cov[idx].max(cov);
                let arrival = (t0 + (t1 - t0) * frac).clamp(0.0, 1.0);
                let s = (s0 + (s1 - s0) * frac).clamp(0.0, 1.0);
                if arrival < best_arrival[idx]
                    && (cov >= ATTRIBUTE_COVERAGE || best_arrival[idx].is_infinite())
                {
                    best_arrival[idx] = arrival;
                    best_hue[idx] = hue;
                    best_s[idx] = s;
                }
            });
        }
    }

    let mut rgba = vec![0u8; total_pixels * 4];
    for idx in 0..total_pixels {
        let base = idx * 4;
        let a_q = (best_cov[idx] * 255.0).round().clamp(0.0, 255.0) as u8;
        if best_arrival[idx].is_finite() && a_q > 0 {
            rgba[base] = (best_arrival[idx] * ARRIVAL_SCALE).round().clamp(0.0, ARRIVAL_SCALE) as u8;
            rgba[base + 1] = (best_hue[idx] * 255.0).round().clamp(0.0, 255.0) as u8;
            rgba[base + 2] = (best_s[idx] * 255.0).round().clamp(0.0, 255.0) as u8;
            rgba[base + 3] = a_q;
        } else {
            rgba[base] = UNCOVERED_R;
        }
    }

    RgbaImage::from_raw(width as u32, height as u32, rgba).expect("timing image buffer size")
}

/// Writes `drawing.png`, `timing.png`, and atomically commits `meta.json` last.
pub fn write_artifacts(
    output_dir: &Path,
    ink: &[u8],
    ink_size: [usize; 2],
    timing: &RgbaImage,
    meta: &Meta,
) -> Result<()> {
    std::fs::create_dir_all(output_dir)
        .with_context(|| format!("create cache dir {}", output_dir.display()))?;

    let drawing_img = GrayImage::from_raw(ink_size[0] as u32, ink_size[1] as u32, ink.to_vec())
        .context("drawing ink image size mismatch")?;
    drawing_img
        .save(output_dir.join(DRAWING_FILE))
        .context("save drawing.png")?;

    timing
        .save(output_dir.join(TIMING_FILE))
        .context("save timing.png")?;

    let meta_tmp = output_dir.join("meta.json.tmp");
    let meta_path = output_dir.join(META_FILE);
    std::fs::write(&meta_tmp, serde_json::to_vec(meta)?).context("write temporary meta.json")?;
    std::fs::rename(&meta_tmp, &meta_path).context("commit meta.json")?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::strokes::Kind;

    #[test]
    fn uncovered_pixels_encode_r255_a0() {
        let img = bake_timing(&[], &[], [16, 16]);
        for pixel in img.pixels() {
            assert_eq!(pixel.0, [255, 0, 0, 0]);
        }
    }

    #[test]
    fn subpixel_fringe_rounding_to_zero_alpha_encodes_r255() {
        let strokes = vec![Stroke {
            points: vec![[8.0, 8.0], [12.0, 8.0]],
            width: 1.0,
            kind: Kind::Trace,
        }];
        let events = vec![Event { stroke: 0, start: 0.4, end: 0.6 }];
        let img = bake_timing(&strokes, &events, [16, 16]);
        for pixel in img.pixels() {
            if pixel.0[3] == 0 {
                assert_eq!(pixel.0, [255, 0, 0, 0]);
            } else {
                assert!(pixel.0[0] <= 250);
            }
        }
    }

    #[test]
    fn overlapping_strokes_keep_earliest_arrival_and_max_coverage() {
        let strokes = vec![
            Stroke { points: vec![[8.0, 8.0], [8.0, 8.0]], width: 4.0, kind: Kind::Trace },
            Stroke { points: vec![[8.0, 8.0], [8.0, 8.0]], width: 8.0, kind: Kind::Trace },
        ];
        let events = vec![
            Event { stroke: 1, start: 0.8, end: 0.9 },
            Event { stroke: 0, start: 0.2, end: 0.3 },
        ];
        let img = bake_timing(&strokes, &events, [17, 17]);
        let center = img.get_pixel(8, 8).0;
        assert_eq!(center[0], 50); // 0.2 * 250.0
        assert_eq!(center[3], 255); // full coverage from overlapping strokes
        let outer = img.get_pixel(11, 8).0;
        assert_eq!(outer[0], 200); // 0.8 * 250.0 from wider stroke only
        assert!(outer[3] > 0);
    }

    #[test]
    fn single_multi_segment_stroke_increases_arrival_and_arc_length() {
        let strokes = vec![Stroke {
            points: vec![[4.0, 8.0], [16.0, 8.0], [28.0, 8.0]],
            width: 3.0,
            kind: Kind::Trace,
        }];
        let events = vec![Event { stroke: 0, start: 0.1, end: 0.9 }];
        let img = bake_timing(&strokes, &events, [32, 16]);
        let p_start = img.get_pixel(4, 8).0;
        let p_mid = img.get_pixel(16, 8).0;
        let p_end = img.get_pixel(28, 8).0;

        assert!(p_start[0] < p_mid[0] && p_mid[0] < p_end[0]);
        assert!(p_start[2] < p_mid[2] && p_mid[2] < p_end[2]);
        assert_eq!(p_start[1], p_end[1]); // constant hue seed across stroke
    }

    #[test]
    fn write_artifacts_persists_valid_outputs() {
        let dir = tempfile::tempdir().unwrap();
        let timing = bake_timing(&[], &[], [8, 8]);
        let ink = vec![128u8; 64];
        let meta = Meta {
            version: META_VERSION,
            source_sha256: "abc".into(),
            width: 8,
            height: 8,
            timing_width: 8,
            timing_height: 8,
            focus: [0.5, 0.4],
            stroke_count: 0,
            profile: None,
            choreography: None,
            pens: None,
            detail: None,
        };
        write_artifacts(dir.path(), &ink, [8, 8], &timing, &meta).unwrap();

        assert!(dir.path().join(DRAWING_FILE).is_file());
        assert!(dir.path().join(TIMING_FILE).is_file());
        let saved: Meta =
            serde_json::from_slice(&std::fs::read(dir.path().join(META_FILE)).unwrap()).unwrap();
        assert_eq!(saved, meta);
    }
}

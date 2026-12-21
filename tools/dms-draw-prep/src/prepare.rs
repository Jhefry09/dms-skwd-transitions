// Adapted from skwd-deck (skwd-wall-draw) by liixini (MIT License)

use std::path::Path;

use anyhow::{Context, Result, ensure};
use image::imageops::FilterType;
use serde::Serialize;

use crate::bake::{self, DRAWING_FILE, META_VERSION, Meta, TIMING_FILE};
use crate::cache;
use crate::models::{Locator, Models};
use crate::pack::Profile;
use crate::plan::{self, Choreography, PlanOptions};
use crate::plane::Plane;
use crate::strokes::{self, DetailLevel, STROKE};
use crate::subject::{self, Found, Subject};

const INK_SIDE: f32 = 2560.0;
const TIMING_SIDE: f32 = 1920.0;

#[derive(Clone, Copy, Debug)]
pub struct PrepOptions {
    pub profile: Profile,
    pub choreography: Choreography,
    pub pens: usize,
    pub detail: DetailLevel,
}

impl Default for PrepOptions {
    fn default() -> Self {
        Self {
            profile: Profile::Full,
            choreography: Choreography::SubjectFirst,
            pens: 5,
            detail: DetailLevel::Full,
        }
    }
}

#[derive(Serialize)]
struct ProgressLine<'a> {
    event: &'static str,
    stage: &'a str,
    progress: f32,
    #[serde(skip_serializing_if = "Option::is_none")]
    index: Option<usize>,
    #[serde(skip_serializing_if = "Option::is_none")]
    total: Option<usize>,
    #[serde(skip_serializing_if = "Option::is_none")]
    skipped_cached: Option<usize>,
    #[serde(skip_serializing_if = "Option::is_none")]
    input: Option<String>,
}

#[derive(Debug, Serialize)]
pub struct PrepResult {
    pub event: &'static str,
    pub cached: bool,
    pub backend: String,
    pub sha256: String,
    pub entry_dir: String,
    pub drawing_path: String,
    pub timing_path: String,
    pub meta: Meta,
}

pub struct Job<'a> {
    pub input: &'a Path,
    pub cache_dir: &'a Path,
    pub force: bool,
    pub batch_pos: Option<(usize, usize)>,
    pub skipped_cached: usize,
    pub options: PrepOptions,
}

pub fn emit_progress(
    stage: &str,
    progress: f32,
    batch: Option<(usize, usize)>,
    skipped_cached: usize,
    input: Option<&Path>,
) {
    let line = ProgressLine {
        event: "progress",
        stage,
        progress,
        index: batch.map(|(i, _)| i),
        total: batch.map(|(_, total)| total),
        skipped_cached: (skipped_cached > 0).then_some(skipped_cached),
        input: input.map(|p| p.display().to_string()),
    };
    println!("{}", serde_json::to_string(&line).expect("progress json"));
}

fn fit(size: [usize; 2], side: f32) -> [usize; 2] {
    let scale = (side / size[0].max(size[1]) as f32).min(1.0);
    size.map(|length| ((length as f32 * scale).round() as usize).max(1))
}

fn ink_layers(strength: &Plane, timing: [usize; 2], cutoff: f32) -> (Vec<u8>, Plane) {
    let native = strength.ink(cutoff);
    let occupied = Plane {
        width: strength.width,
        height: strength.height,
        data: native.iter().map(|&value| f32::from(u8::from(value > 0))).collect(),
    }
    .resize(timing[0], timing[1], FilterType::Triangle);
    let mut working = strength.resize(timing[0], timing[1], FilterType::Triangle);
    for (value, occupancy) in working.data.iter_mut().zip(&occupied.data) {
        if *occupancy > 0.0 {
            *value = value.max(cutoff);
        }
    }
    (native, working)
}

pub fn run(models: &Models, job: &Job) -> Result<PrepResult> {
    let source = job.input.canonicalize().context("wallpaper is unavailable")?;
    ensure!(source.is_file(), "wallpaper must be a file");
    let sha256 = cache::hash_file(&source)?;
    let entry_dir = job.cache_dir.join(&sha256);

    if !job.force
        && let Some(meta) = cache::check_entry(&entry_dir, &sha256)
    {
        emit_progress("ready", 1.0, job.batch_pos, job.skipped_cached, Some(&source));
        return Ok(PrepResult {
            event: "result",
            cached: true,
            backend: models.backend().label().to_owned(),
            sha256,
            entry_dir: entry_dir.display().to_string(),
            drawing_path: entry_dir.join(DRAWING_FILE).display().to_string(),
            timing_path: entry_dir.join(TIMING_FILE).display().to_string(),
            meta,
        });
    }

    emit_progress("source", 0.05, job.batch_pos, job.skipped_cached, Some(&source));
    let original = image::ImageReader::open(&source)?.with_guessed_format()?.decode()?.into_rgb8();
    let orig_size = [original.width() as usize, original.height() as usize];
    let ink_size = fit(orig_size, INK_SIDE);
    let timing_size = fit(ink_size, TIMING_SIDE);
    let image = if orig_size == ink_size {
        original
    } else {
        image::imageops::resize(
            &original,
            ink_size[0] as u32,
            ink_size[1] as u32,
            FilterType::Lanczos3,
        )
    };

    let strength = models.lineart(&image)?;
    emit_progress("lineart", 0.28, job.batch_pos, job.skipped_cached, Some(&source));

    let (farther, subject) = match job.options.profile {
        Profile::Lite => (
            Plane::filled(timing_size[0], timing_size[1], 0.5),
            Subject::new(
                None,
                Plane::filled(timing_size[0], timing_size[1], 0.0),
                [timing_size[0] as f32 / 2.0, timing_size[1] as f32 / 2.0],
            ),
        ),
        Profile::Full => {
            let farther = models.depth(&image, timing_size)?;
            emit_progress("depth", 0.49, job.batch_pos, job.skipped_cached, Some(&source));

            let found = Found {
                faces: models.locate(Locator::Faces, &image, timing_size)?,
                heads: models.locate(Locator::Heads, &image, timing_size)?,
                matte: subject::matte(models.character(&image, timing_size)?, || {
                    models.salient(&image, timing_size)
                })?,
                detections: models.subjects(&image, timing_size)?,
            };
            emit_progress("subjects", 0.64, job.batch_pos, job.skipped_cached, Some(&source));
            let subject = subject::find(&found, &farther);
            (farther, subject)
        }
    };

    let (native, working) = ink_layers(&strength, timing_size, STROKE.ink_cutoff);
    let strokes = strokes::extract_with_detail(
        &working,
        &strokes::bands(&farther),
        job.options.detail,
    )?;
    let events = plan::plan_with_options(
        &strokes,
        &subject,
        PlanOptions {
            choreography: job.options.choreography,
            subject_pens: job.options.pens,
        },
    );
    emit_progress("strokes", 0.82, job.batch_pos, job.skipped_cached, Some(&source));

    let timing_img = bake::bake_timing(&strokes, &events, timing_size);
    emit_progress("baking", 0.92, job.batch_pos, job.skipped_cached, Some(&source));

    let focus = [
        (subject.start[0] / timing_size[0] as f32).clamp(0.0, 1.0),
        (subject.start[1] / timing_size[1] as f32).clamp(0.0, 1.0),
    ];
    let meta = Meta {
        version: META_VERSION,
        source_sha256: sha256.clone(),
        width: ink_size[0] as u32,
        height: ink_size[1] as u32,
        timing_width: timing_size[0] as u32,
        timing_height: timing_size[1] as u32,
        focus,
        stroke_count: events.len(),
        profile: Some(job.options.profile.label().to_owned()),
        choreography: Some(job.options.choreography.label().to_owned()),
        pens: Some(job.options.pens),
        detail: Some(job.options.detail.label().to_owned()),
    };
    bake::write_artifacts(&entry_dir, &native, ink_size, &timing_img, &meta)?;
    emit_progress("complete", 1.0, job.batch_pos, job.skipped_cached, Some(&source));

    Ok(PrepResult {
        event: "result",
        cached: false,
        backend: models.backend().label().to_owned(),
        sha256,
        entry_dir: entry_dir.display().to_string(),
        drawing_path: entry_dir.join(DRAWING_FILE).display().to_string(),
        timing_path: entry_dir.join(TIMING_FILE).display().to_string(),
        meta,
    })
}

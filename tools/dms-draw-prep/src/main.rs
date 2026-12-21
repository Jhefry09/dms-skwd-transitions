mod bake;
mod cache;
mod cluster;
mod fetch;
mod models;
mod pack;
mod plan;
mod plane;
mod prepare;
mod raster;
mod strokes;
mod subject;

use std::ffi::OsString;
use std::path::PathBuf;
use std::process::ExitCode;

use anyhow::{Context, Result, bail};
use serde::Serialize;

use crate::cache::{CacheStats, ClearResult};
use crate::models::Models;
use crate::pack::{Device, Pack, Profile, PackStatus};
use crate::plan::Choreography;
use crate::prepare::{Job, PrepOptions};
use crate::strokes::DetailLevel;

#[derive(Serialize)]
struct StatusReport {
    pack: PackStatus,
    cache: CacheStats,
}

#[derive(Serialize)]
struct BatchSummary {
    event: &'static str,
    total: usize,
    processed: usize,
    cached: usize,
    failed: usize,
}

fn next_val(words: &mut impl Iterator<Item = OsString>, flag: &str) -> Result<OsString> {
    words.next().with_context(|| format!("{flag} requires a value"))
}

fn expand_path(raw: OsString) -> PathBuf {
    let text = raw.to_string_lossy();
    if let Some(home) = std::env::var_os("HOME").filter(|h| !h.is_empty()) {
        if text == "~" {
            return PathBuf::from(home);
        }
        if let Some(rest) = text.strip_prefix("~/") {
            return PathBuf::from(home).join(rest);
        }
    }
    PathBuf::from(raw)
}

fn run() -> Result<()> {
    let mut args = std::env::args_os().skip(1);
    let Some(cmd_os) = args.next() else {
        bail!("usage: dms-draw-prep <status|check|prep|batch|clear-cache|fetch-models> [options]");
    };
    let cmd = cmd_os.to_string_lossy();

    let mut pack_path: Option<PathBuf> = None;
    let mut cache_dir: Option<PathBuf> = None;
    let mut inputs: Vec<PathBuf> = Vec::new();
    let mut folder: Option<PathBuf> = None;
    let mut lock_path: Option<PathBuf> = None;
    let mut dest_dir: Option<PathBuf> = None;
    let mut device: Option<Device> = None;
    let mut force = false;
    let mut options = PrepOptions::default();

    while let Some(word) = args.next() {
        let flag = word.to_string_lossy();
        match flag.as_ref() {
            "--pack" => pack_path = Some(expand_path(next_val(&mut args, "--pack")?)),
            "--cache-dir" => cache_dir = Some(expand_path(next_val(&mut args, "--cache-dir")?)),
            "--input" => inputs.push(expand_path(next_val(&mut args, "--input")?)),
            "--folder" => folder = Some(expand_path(next_val(&mut args, "--folder")?)),
            "--lock" => lock_path = Some(expand_path(next_val(&mut args, "--lock")?)),
            "--dest" => dest_dir = Some(expand_path(next_val(&mut args, "--dest")?)),
            "--device" => {
                let raw = next_val(&mut args, "--device")?;
                let label = raw.to_string_lossy();
                device = Some(
                    Device::parse(&label)
                        .with_context(|| format!("unknown device {label}"))?,
                );
            }
            "--profile" => {
                let raw = next_val(&mut args, "--profile")?;
                let label = raw.to_string_lossy();
                options.profile = Profile::parse(&label)
                    .with_context(|| format!("unknown profile {label}"))?;
            }
            "--choreography" => {
                let raw = next_val(&mut args, "--choreography")?;
                let label = raw.to_string_lossy();
                options.choreography = Choreography::parse(&label)
                    .with_context(|| format!("unknown choreography {label}"))?;
            }
            "--pens" => {
                let raw = next_val(&mut args, "--pens")?;
                let text = raw.to_string_lossy();
                let count: usize = text
                    .parse()
                    .with_context(|| format!("invalid --pens value {text}"))?;
                options.pens = count.clamp(1, 12);
            }
            "--detail" => {
                let raw = next_val(&mut args, "--detail")?;
                let label = raw.to_string_lossy();
                options.detail = DetailLevel::parse(&label)
                    .with_context(|| format!("unknown detail level {label}"))?;
            }
            "--force" => force = true,
            other => bail!("unknown argument {other}"),
        }
    }

    let cache_root = cache_dir.unwrap_or_else(cache::default_cache_dir);

    match cmd.as_ref() {
        "status" => {
            let report = StatusReport {
                pack: pack::inspect_pack(pack_path.as_deref()),
                cache: cache::stats(&cache_root, folder.as_deref())?,
            };
            println!("{}", serde_json::to_string(&report)?);
        }
        "check" => {
            let file = inputs.first().context("--input is required for check")?;
            let result = cache::check(&cache_root, file)?;
            println!("{}", serde_json::to_string(&result)?);
        }
        "clear-cache" => {
            let result: ClearResult = cache::clear(&cache_root)?;
            println!("{}", serde_json::to_string(&result)?);
        }
        "fetch-models" => {
            let lock = lock_path.unwrap_or_else(fetch::default_lock_path);
            let dest = dest_dir.unwrap_or_else(pack::local_models_dir);
            fetch::run_fetch(&lock, &dest)?;
        }
        "prep" => {
            let file = inputs.first().context("--input is required for prep")?;
            if !force {
                let quick = cache::check(&cache_root, file)?;
                if quick.hit && let Some(meta) = quick.meta {
                    let out = prepare::PrepResult {
                        event: "result",
                        cached: true,
                        backend: "cache".into(),
                        sha256: quick.sha256,
                        entry_dir: quick.entry_dir,
                        drawing_path: quick.drawing_path.unwrap_or_default(),
                        timing_path: quick.timing_path.unwrap_or_default(),
                        meta,
                    };
                    println!("{}", serde_json::to_string(&out)?);
                    return Ok(());
                }
            }

            rayon::ThreadPoolBuilder::new().num_threads(models::THREADS).build_global()?;
            let (resolved_pack, _) = pack::discover_pack(pack_path.as_deref())
                .context("no drawing model pack found (run fetch-models or install skwd-drawing-model)")?;
            let pack = Pack::read_for_profile(&resolved_pack, options.profile)?;
            let chosen_device = device.unwrap_or(pack.device);
            let models = Models::load(&pack, chosen_device)?;
            let job = Job {
                input: file,
                cache_dir: &cache_root,
                force,
                batch_pos: None,
                skipped_cached: 0,
                options,
            };
            let result = match prepare::run(&models, &job) {
                Ok(res) => res,
                Err(error) if models::falls_back(chosen_device, models.backend(), &error) => {
                    eprintln!("drawing: {} failed, retrying on cpu: {error:#}", models.backend().label());
                    drop(models);
                    let cpu_models = Models::load(&pack, Device::Cpu)?;
                    prepare::run(&cpu_models, &job)?
                }
                Err(error) => return Err(error),
            };
            println!("{}", serde_json::to_string(&result)?);
        }
        "batch" => {
            let images = if !inputs.is_empty() {
                inputs
            } else {
                let dir = folder.as_ref().context("--folder or --input is required for batch")?;
                if !dir.is_dir() {
                    bail!("folder not found: {}", dir.display());
                }
                cache::collect_images(dir)?
            };
            let total = images.len();

            if !force {
                let mut pending = Vec::new();
                let mut cached_count = 0usize;
                for img in images {
                    if cache::check(&cache_root, &img).is_ok_and(|c| c.hit) {
                        cached_count += 1;
                    } else {
                        pending.push(img);
                    }
                }
                if pending.is_empty() {
                    let summary = BatchSummary {
                        event: "result",
                        total,
                        processed: 0,
                        cached: cached_count,
                        failed: 0,
                    };
                    println!("{}", serde_json::to_string(&summary)?);
                    return Ok(());
                }
                return run_batch(
                    &pending,
                    total,
                    cached_count,
                    pack_path.as_deref(),
                    &cache_root,
                    device,
                    force,
                    options,
                );
            }

            run_batch(&images, total, 0, pack_path.as_deref(), &cache_root, device, force, options)?;
        }
        other => bail!("unknown command {other}"),
    }

    Ok(())
}

fn run_batch(
    images: &[PathBuf],
    total: usize,
    mut cached_count: usize,
    pack_override: Option<&std::path::Path>,
    cache_root: &std::path::Path,
    device: Option<Device>,
    force: bool,
    options: PrepOptions,
) -> Result<()> {
    rayon::ThreadPoolBuilder::new().num_threads(models::THREADS).build_global()?;
    let (resolved_pack, _) = pack::discover_pack(pack_override)
        .context("no drawing model pack found (run fetch-models or install skwd-drawing-model)")?;
    let pack = Pack::read_for_profile(&resolved_pack, options.profile)?;
    let chosen_device = device.unwrap_or(pack.device);
    let mut models = Models::load(&pack, chosen_device)?;
    let mut active_device = chosen_device;

    let mut processed = 0usize;
    let mut failed = 0usize;

    for (idx, img) in images.iter().enumerate() {
        let job = Job {
            input: img,
            cache_dir: cache_root,
            force,
            batch_pos: Some((idx + 1, images.len())),
            skipped_cached: cached_count,
            options,
        };
        let outcome = match prepare::run(&models, &job) {
            Ok(res) => Ok(res),
            Err(error) if models::falls_back(active_device, models.backend(), &error) => {
                eprintln!(
                    "drawing: {} failed on {}, retrying on cpu: {error:#}",
                    models.backend().label(),
                    img.display()
                );
                drop(models);
                active_device = Device::Cpu;
                models = Models::load(&pack, Device::Cpu)?;
                prepare::run(&models, &job)
            }
            Err(error) => Err(error),
        };
        match outcome {
            Ok(res) => {
                if res.cached {
                    cached_count += 1;
                } else {
                    processed += 1;
                }
            }
            Err(error) => {
                eprintln!("drawing: failed {}: {error:#}", img.display());
                failed += 1;
            }
        }
    }

    let summary = BatchSummary {
        event: "result",
        total,
        processed,
        cached: cached_count,
        failed,
    };
    println!("{}", serde_json::to_string(&summary)?);
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("dms-draw-prep failed: {error:#}");
            ExitCode::FAILURE
        }
    }
}

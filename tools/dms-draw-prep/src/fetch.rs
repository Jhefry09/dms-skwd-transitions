use std::path::{Path, PathBuf};
use std::process::Command;

use anyhow::{Context, Result, bail, ensure};
use serde::{Deserialize, Serialize};

use crate::cache;
use crate::pack;

const SYSTEM_MODELS_DIR: &str = "/usr/share/skwd-deck/models/drawing";
const RUNTIME_CANDIDATES: [&str; 3] = [
    "/usr/share/skwd-lens/models/semantic/runtime/libonnxruntime.so.1.27.0",
    "/usr/lib64/libonnxruntime.so",
    "/usr/lib/libonnxruntime.so",
];

#[derive(Debug, Deserialize)]
pub struct ModelLock {
    pub format: u32,
    pub subject_classes: Vec<usize>,
    pub subject_confidence: f32,
    #[serde(default)]
    pub lineart_cpu_nodes: Vec<String>,
    pub files: Vec<LockedFile>,
}

#[derive(Debug, Deserialize)]
pub struct LockedFile {
    pub path: String,
    pub role: String,
    #[allow(dead_code)]
    pub size: u64,
    pub sha256: String,
    #[serde(default)]
    pub url: Option<String>,
    #[serde(default)]
    pub optional: bool,
}

#[derive(Serialize)]
struct FetchProgress<'a> {
    event: &'static str,
    stage: &'a str,
    progress: f32,
    file: &'a str,
    index: usize,
    total: usize,
}

#[derive(Serialize)]
struct FetchResult {
    event: &'static str,
    dest: String,
    pack_path: String,
    verified: usize,
    copied: usize,
    downloaded: usize,
}

#[derive(Serialize)]
struct GeneratedPack<'a> {
    version: u32,
    runtime: &'a str,
    device: &'static str,
    #[serde(skip_serializing_if = "Option::is_none")]
    webgpu: Option<&'a str>,
    lineart: &'static str,
    lineart_cpu_nodes: &'a [String],
    depth: &'static str,
    subject: &'static str,
    character: &'static str,
    salient: &'static str,
    faces: &'static str,
    heads: &'static str,
    subject_classes: &'a [usize],
    subject_confidence: f32,
}

fn emit(stage: &str, progress: f32, file: &str, index: usize, total: usize) {
    let msg = FetchProgress { event: "progress", stage, progress, file, index, total };
    println!("{}", serde_json::to_string(&msg).expect("fetch progress json"));
}

pub fn default_lock_path() -> PathBuf {
    if let Ok(exe) = std::env::current_exe() {
        for ancestor in exe.ancestors() {
            let candidate = ancestor.join("models.lock.json");
            if candidate.is_file() {
                return candidate;
            }
        }
    }
    PathBuf::from("models.lock.json")
}

pub fn parse_lock(path: &Path) -> Result<ModelLock> {
    let bytes = std::fs::read(path).with_context(|| format!("read lock {}", path.display()))?;
    let lock: ModelLock = serde_json::from_slice(&bytes).context("parse models.lock.json")?;
    ensure!(lock.format == 1, "unsupported models.lock.json format {}", lock.format);
    Ok(lock)
}

fn verify_sha256(path: &Path, expected: &str) -> Result<bool> {
    Ok(path.is_file() && cache::hash_file(path)? == expected)
}

fn copy_atomic(src: &Path, dst: &Path) -> Result<()> {
    let part = dst.with_extension("part");
    std::fs::copy(src, &part)
        .with_context(|| format!("copy {} to {}", src.display(), part.display()))?;
    std::fs::rename(&part, dst)
        .with_context(|| format!("commit {}", dst.display()))?;
    Ok(())
}

fn download_curl(url: &str, dst: &Path, expected_sha256: &str) -> Result<()> {
    let part = dst.with_extension("part");
    let status = Command::new("curl")
        .args(["-fL", "--retry", "2", "--output"])
        .arg(&part)
        .arg(url)
        .status()
        .context("launch curl to download model")?;
    if !status.success() {
        let _ = std::fs::remove_file(&part);
        bail!("curl failed downloading {url} (exit {:?})", status.code());
    }
    if !verify_sha256(&part, expected_sha256)? {
        let _ = std::fs::remove_file(&part);
        bail!("sha256 mismatch for downloaded {}", dst.display());
    }
    std::fs::rename(&part, dst).context("commit downloaded model")?;
    Ok(())
}

fn resolve_runtime(dest: &Path) -> Result<String> {
    let local_rt = dest.join("libonnxruntime.so");
    if local_rt.is_file() {
        return Ok("libonnxruntime.so".to_owned());
    }
    for candidate in RUNTIME_CANDIDATES {
        let path = Path::new(candidate);
        if path.is_file() {
            return Ok(candidate.to_owned());
        }
    }
    bail!(
        "ONNX Runtime shared library not found; checked local {} and system paths",
        local_rt.display()
    );
}

pub fn build_pack_json(lock: &ModelLock, runtime: &str, has_webgpu: bool) -> Result<Vec<u8>> {
    let pack = GeneratedPack {
        version: pack::VERSION,
        runtime,
        device: "auto",
        webgpu: has_webgpu.then_some("libonnxruntime_providers_webgpu.so"),
        lineart: "lineart.onnx",
        lineart_cpu_nodes: &lock.lineart_cpu_nodes,
        depth: "depth.onnx",
        subject: "subject.onnx",
        character: "character.onnx",
        salient: "salient.onnx",
        faces: "faces.onnx",
        heads: "heads.onnx",
        subject_classes: &lock.subject_classes,
        subject_confidence: lock.subject_confidence,
    };
    Ok(serde_json::to_vec_pretty(&pack)?)
}

pub fn run_fetch(lock_path: &Path, dest_dir: &Path) -> Result<()> {
    let lock = parse_lock(lock_path)?;
    std::fs::create_dir_all(dest_dir)
        .with_context(|| format!("create models dir {}", dest_dir.display()))?;

    let system_dir = Path::new(SYSTEM_MODELS_DIR);
    let total = lock.files.len();
    let mut verified = 0usize;
    let mut copied = 0usize;
    let mut downloaded = 0usize;
    let mut has_webgpu = false;

    for (idx, item) in lock.files.iter().enumerate() {
        let target = dest_dir.join(&item.path);
        let frac = idx as f32 / total.max(1) as f32;

        if verify_sha256(&target, &item.sha256)? {
            verified += 1;
            if item.role == "webgpu" {
                has_webgpu = true;
            }
            emit("verified", (idx + 1) as f32 / total.max(1) as f32, &item.path, idx + 1, total);
            continue;
        }

        let sys_candidate = system_dir.join(&item.path);
        if verify_sha256(&sys_candidate, &item.sha256)? {
            emit("copying", frac, &item.path, idx + 1, total);
            copy_atomic(&sys_candidate, &target)?;
            copied += 1;
            if item.role == "webgpu" {
                has_webgpu = true;
            }
            emit("copied", (idx + 1) as f32 / total.max(1) as f32, &item.path, idx + 1, total);
            continue;
        }

        if let Some(url) = item.url.as_deref().filter(|u| !u.is_empty()) {
            emit("downloading", frac, &item.path, idx + 1, total);
            download_curl(url, &target, &item.sha256)?;
            downloaded += 1;
            if item.role == "webgpu" {
                has_webgpu = true;
            }
            emit("downloaded", (idx + 1) as f32 / total.max(1) as f32, &item.path, idx + 1, total);
            continue;
        }

        if item.optional {
            continue;
        }

        bail!(
            "{} is missing and has no download url in {}; install skwd-drawing-model or configure a release asset url",
            item.path,
            lock_path.display()
        );
    }

    let runtime = resolve_runtime(dest_dir)?;
    let pack_bytes = build_pack_json(&lock, &runtime, has_webgpu)?;
    let pack_tmp = dest_dir.join("pack.json.tmp");
    let pack_path = dest_dir.join("pack.json");
    std::fs::write(&pack_tmp, pack_bytes).context("write temporary pack.json")?;
    std::fs::rename(&pack_tmp, &pack_path).context("commit pack.json")?;

    let result = FetchResult {
        event: "result",
        dest: dest_dir.display().to_string(),
        pack_path: pack_path.display().to_string(),
        verified,
        copied,
        downloaded,
    };
    println!("{}", serde_json::to_string(&result)?);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_repo_models_lock_and_generates_valid_pack_v3() {
        let lock_path = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../models.lock.json");
        let lock = parse_lock(&lock_path).unwrap();
        assert_eq!(lock.files.len(), 9);
        assert!(lock.files.iter().any(|f| f.path == "lineart.onnx"));
        assert!(lock.files.iter().any(|f| f.path == "libonnxruntime.so"));
        assert!(lock.files.iter().all(|f| f.url.as_deref().is_some_and(|u| !u.is_empty())));

        let bytes = build_pack_json(&lock, "/usr/lib64/libonnxruntime.so", false).unwrap();
        let parsed: serde_json::Value = serde_json::from_slice(&bytes).unwrap();
        assert_eq!(parsed["version"], 3);
        assert_eq!(parsed["lineart"], "lineart.onnx");
        assert!(parsed.get("webgpu").is_none());
    }

    #[test]
    fn sha256_verification_detects_match_and_mismatch() {
        let dir = tempfile::tempdir().unwrap();
        let file = dir.path().join("sample.bin");
        std::fs::write(&file, b"hello").unwrap();
        let expected = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824";
        assert!(verify_sha256(&file, expected).unwrap());
        assert!(!verify_sha256(&file, "0000").unwrap());
    }
}

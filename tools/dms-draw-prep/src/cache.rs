use std::fs::File;
use std::io::{BufReader, Read};
use std::path::{Path, PathBuf};

use anyhow::{Context, Result};
use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::bake::{DRAWING_FILE, META_FILE, META_VERSION, Meta, TIMING_FILE};

const SUPPORTED_EXTENSIONS: [&str; 8] = ["png", "jpg", "jpeg", "webp", "bmp", "gif", "tiff", "tif"];

#[derive(Debug, Serialize)]
pub struct CheckResult {
    pub hit: bool,
    pub sha256: String,
    pub entry_dir: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub drawing_path: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub timing_path: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub meta: Option<Meta>,
}

#[derive(Debug, Serialize)]
pub struct CacheStats {
    pub cache_dir: String,
    pub cached_entries: usize,
    pub cache_bytes: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub folder_exists: Option<bool>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub folder_images: Option<usize>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub folder_cached: Option<usize>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub folder_pending: Option<usize>,
}

#[derive(Debug, Serialize)]
pub struct ClearResult {
    pub cache_dir: String,
    pub removed_entries: usize,
    pub freed_bytes: u64,
}

pub fn default_cache_dir() -> PathBuf {
    if let Some(xdg) = std::env::var_os("XDG_CACHE_HOME").filter(|value| !value.is_empty()) {
        return PathBuf::from(xdg).join("dms-transitions");
    }
    if let Some(home) = std::env::var_os("HOME").filter(|value| !value.is_empty()) {
        return PathBuf::from(home).join(".cache/dms-transitions");
    }
    PathBuf::from(".cache/dms-transitions")
}

pub fn hash_file(path: &Path) -> Result<String> {
    let file = File::open(path).with_context(|| format!("open {}", path.display()))?;
    let mut reader = BufReader::with_capacity(64 * 1024, file);
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let count = reader.read(&mut buf)?;
        if count == 0 {
            break;
        }
        hasher.update(&buf[..count]);
    }
    let digest = hasher.finalize();
    Ok(digest.iter().map(|byte| format!("{byte:02x}")).collect())
}

pub fn is_supported_image(path: &Path) -> bool {
    path.is_file()
        && path
            .extension()
            .and_then(|ext| ext.to_str())
            .is_some_and(|ext| SUPPORTED_EXTENSIONS.contains(&ext.to_ascii_lowercase().as_str()))
}

pub fn collect_images(folder: &Path) -> Result<Vec<PathBuf>> {
    use std::collections::HashSet;

    let mut files = Vec::new();
    let mut visited_dirs: HashSet<PathBuf> = HashSet::new();
    let mut seen_files: HashSet<PathBuf> = HashSet::new();
    let root_canon = folder.canonicalize().unwrap_or_else(|_| folder.to_path_buf());
    visited_dirs.insert(root_canon);
    let mut stack = vec![folder.to_path_buf()];

    while let Some(dir) = stack.pop() {
        let Ok(entries) = std::fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            let name = entry.file_name();
            if name.to_string_lossy().starts_with('.') {
                continue;
            }
            let path = entry.path();
            // Follow symlinks while skipping broken ones.
            let Ok(meta) = std::fs::metadata(&path) else {
                continue;
            };
            if meta.is_dir() {
                let Ok(canon) = path.canonicalize() else {
                    continue;
                };
                if visited_dirs.insert(canon) {
                    stack.push(path);
                }
            } else if meta.is_file() && is_supported_image(&path) {
                let canon = path.canonicalize().unwrap_or_else(|_| path.clone());
                if seen_files.insert(canon) {
                    files.push(path);
                }
            }
        }
    }
    files.sort();
    Ok(files)
}

pub fn check_entry(entry_dir: &Path, expected_sha256: &str) -> Option<Meta> {
    let meta_path = entry_dir.join(META_FILE);
    let drawing_path = entry_dir.join(DRAWING_FILE);
    let timing_path = entry_dir.join(TIMING_FILE);
    if !meta_path.is_file() || !drawing_path.is_file() || !timing_path.is_file() {
        return None;
    }
    let bytes = std::fs::read(&meta_path).ok()?;
    let meta: Meta = serde_json::from_slice(&bytes).ok()?;
    if meta.version != META_VERSION || meta.source_sha256 != expected_sha256 {
        return None;
    }
    Some(meta)
}

pub fn check(cache_dir: &Path, input: &Path) -> Result<CheckResult> {
    let source = input.canonicalize().context("input image is unavailable")?;
    let sha256 = hash_file(&source)?;
    let entry_dir = cache_dir.join(&sha256);
    if let Some(meta) = check_entry(&entry_dir, &sha256) {
        return Ok(CheckResult {
            hit: true,
            sha256,
            entry_dir: entry_dir.display().to_string(),
            drawing_path: Some(entry_dir.join(DRAWING_FILE).display().to_string()),
            timing_path: Some(entry_dir.join(TIMING_FILE).display().to_string()),
            meta: Some(meta),
        });
    }
    Ok(CheckResult {
        hit: false,
        sha256,
        entry_dir: entry_dir.display().to_string(),
        drawing_path: None,
        timing_path: None,
        meta: None,
    })
}

pub fn stats(cache_dir: &Path, folder: Option<&Path>) -> Result<CacheStats> {
    let mut cached_entries = 0usize;
    let mut cache_bytes = 0u64;
    if cache_dir.is_dir() {
        for entry in std::fs::read_dir(cache_dir)?.flatten() {
            let path = entry.path();
            if path.is_dir() {
                let Some(name) = path.file_name().and_then(|s| s.to_str()) else {
                    continue;
                };
                if check_entry(&path, name).is_some() {
                    cached_entries += 1;
                }
                cache_bytes += dir_bytes(&path);
            } else if path.is_file() {
                cache_bytes += entry.metadata().map(|m| m.len()).unwrap_or(0);
            }
        }
    }
    let (folder_exists, folder_images, folder_cached, folder_pending) = match folder {
        Some(dir) if dir.is_dir() => {
            let images = collect_images(dir)?;
            let cached = images
                .iter()
                .filter(|img| check(cache_dir, img).is_ok_and(|c| c.hit))
                .count();
            let pending = images.len().saturating_sub(cached);
            (Some(true), Some(images.len()), Some(cached), Some(pending))
        }
        Some(_) => (Some(false), Some(0), Some(0), Some(0)),
        None => (None, None, None, None),
    };
    Ok(CacheStats {
        cache_dir: cache_dir.display().to_string(),
        cached_entries,
        cache_bytes,
        folder_exists,
        folder_images,
        folder_cached,
        folder_pending,
    })
}

pub fn clear(cache_dir: &Path) -> Result<ClearResult> {
    let mut removed_entries = 0usize;
    let mut freed_bytes = 0u64;
    if cache_dir.is_dir() {
        for entry in std::fs::read_dir(cache_dir)? {
            let entry = entry?;
            let path = entry.path();
            if path.is_dir() {
                freed_bytes += dir_bytes(&path);
                std::fs::remove_dir_all(&path)?;
                removed_entries += 1;
            } else {
                freed_bytes += entry.metadata().map(|m| m.len()).unwrap_or(0);
                std::fs::remove_file(&path)?;
                removed_entries += 1;
            }
        }
    }
    Ok(ClearResult {
        cache_dir: cache_dir.display().to_string(),
        removed_entries,
        freed_bytes,
    })
}

fn dir_bytes(dir: &Path) -> u64 {
    let mut total = 0u64;
    let mut stack = vec![dir.to_path_buf()];
    while let Some(current) = stack.pop() {
        let Ok(entries) = std::fs::read_dir(&current) else {
            continue;
        };
        for entry in entries.flatten() {
            let Ok(kind) = entry.file_type() else {
                continue;
            };
            if kind.is_dir() {
                stack.push(entry.path());
            } else if let Ok(meta) = entry.metadata() {
                total += meta.len();
            }
        }
    }
    total
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::bake::{bake_timing, write_artifacts};

    #[test]
    fn check_detects_miss_and_hit() {
        let dir = tempfile::tempdir().unwrap();
        let cache_dir = dir.path().join("cache");
        let img_path = dir.path().join("wall.png");
        std::fs::write(&img_path, b"fake-png-bytes").unwrap();

        let miss = check(&cache_dir, &img_path).unwrap();
        assert!(!miss.hit);

        let entry_dir = PathBuf::from(&miss.entry_dir);
        let timing = bake_timing(&[], &[], [4, 4]);
        let meta = Meta {
            version: META_VERSION,
            source_sha256: miss.sha256.clone(),
            width: 4,
            height: 4,
            timing_width: 4,
            timing_height: 4,
            focus: [0.5, 0.5],
            stroke_count: 0,
            profile: None,
            choreography: None,
            pens: None,
            detail: None,
        };
        write_artifacts(&entry_dir, &[0u8; 16], [4, 4], &timing, &meta).unwrap();

        let hit = check(&cache_dir, &img_path).unwrap();
        assert!(hit.hit);
        assert_eq!(hit.meta, Some(meta));
    }

    #[test]
    fn clear_removes_entries_without_deleting_cache_root() {
        let dir = tempfile::tempdir().unwrap();
        let cache_dir = dir.path().join("cache");
        let entry = cache_dir.join("abcd");
        std::fs::create_dir_all(&entry).unwrap();
        std::fs::write(entry.join("data.bin"), vec![1u8; 128]).unwrap();

        let res = clear(&cache_dir).unwrap();
        assert!(cache_dir.is_dir());
        assert_eq!(res.removed_entries, 1);
        assert_eq!(res.freed_bytes, 128);
    }
}

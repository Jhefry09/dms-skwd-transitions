// Adapted from skwd-deck (skwd-wall-core / wall-proto) by liixini (MIT License)

use std::collections::BTreeSet;
use std::num::NonZeroU32;
use std::path::{Path, PathBuf};

use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};

pub const VERSION: u32 = 3;
const RECORD_LIMIT: u64 = 64 * 1024;
const SYSTEM_PACK_PATH: &str = "/usr/share/skwd-deck/models/drawing/pack.json";

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(try_from = "String", rename_all = "lowercase")]
pub enum Device {
    Cpu,
    Cuda,
    Webgpu,
    #[default]
    Auto,
}

const DEVICE_NAMES: [(Device, &str); 4] = [
    (Device::Cpu, "cpu"),
    (Device::Cuda, "cuda"),
    (Device::Webgpu, "webgpu"),
    (Device::Auto, "auto"),
];

impl Device {
    pub const fn label(self) -> &'static str {
        DEVICE_NAMES[self as usize].1
    }

    pub fn parse(label: &str) -> Option<Self> {
        DEVICE_NAMES.iter().find(|(_, name)| *name == label).map(|(device, _)| *device)
    }
}

impl TryFrom<String> for Device {
    type Error = String;

    fn try_from(label: String) -> Result<Self, String> {
        Self::parse(&label).ok_or_else(|| format!("unknown device {label}"))
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Profile {
    #[default]
    Full,
    Lite,
}

impl Profile {
    pub const fn label(self) -> &'static str {
        match self {
            Self::Full => "full",
            Self::Lite => "lite",
        }
    }

    pub fn parse(label: &str) -> Option<Self> {
        match label {
            "full" => Some(Self::Full),
            "lite" => Some(Self::Lite),
            _ => None,
        }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Deserialize)]
pub enum DepthModel {
    #[default]
    #[serde(rename = "depth-anything-v2")]
    AnythingV2,
    #[serde(rename = "depth-anything-3")]
    Anything3,
}

#[derive(Deserialize)]
struct Header {
    version: u32,
}

#[derive(Debug, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Pack {
    pub version: u32,
    pub runtime: PathBuf,
    pub device: Device,
    #[serde(default)]
    pub webgpu: Option<PathBuf>,
    pub lineart: PathBuf,
    #[serde(default)]
    pub lineart_cpu_nodes: Vec<String>,
    pub depth: PathBuf,
    #[serde(default)]
    pub depth_model: DepthModel,
    #[serde(default)]
    pub depth_side: Option<NonZeroU32>,
    pub subject: PathBuf,
    pub character: PathBuf,
    pub salient: PathBuf,
    pub faces: PathBuf,
    pub heads: PathBuf,
    pub subject_classes: BTreeSet<usize>,
    pub subject_confidence: f32,
}

#[derive(Debug, Serialize)]
pub struct PackStatus {
    pub ready: bool,
    pub source: &'static str,
    pub pack_path: Option<String>,
    pub missing: Vec<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

impl Pack {
    #[allow(dead_code)]
    pub fn read(path: &Path) -> Result<Self> {
        Self::read_for_profile(path, Profile::Full)
    }

    pub fn read_for_profile(path: &Path, profile: Profile) -> Result<Self> {
        let path = path.canonicalize().context("drawing pack is unavailable")?;
        ensure!(
            std::fs::metadata(&path)?.len() <= RECORD_LIMIT,
            "drawing pack manifest is too large"
        );
        let bytes = std::fs::read(&path)?;
        let header: Header = serde_json::from_slice(&bytes)?;
        ensure!(header.version == VERSION, "unsupported drawing pack version");
        let mut pack: Self = serde_json::from_slice(&bytes)?;
        ensure!(!pack.subject_classes.is_empty(), "drawing pack names no subject classes");
        ensure!(
            (0.0..=1.0).contains(&pack.subject_confidence),
            "drawing pack subject confidence is out of range"
        );
        ensure!(
            pack.device != Device::Webgpu || pack.webgpu.is_some(),
            "drawing pack device webgpu needs a webgpu plugin"
        );
        let root = path.parent().context("drawing pack has no directory")?;
        let mut required: Vec<&mut PathBuf> = vec![&mut pack.runtime, &mut pack.lineart];
        if let Some(webgpu) = pack.webgpu.as_mut() {
            required.push(webgpu);
        }
        for file in required {
            *file = root.join(&*file);
            ensure!(file.is_file(), "drawing pack file {} is missing", file.display());
        }
        for file in [
            &mut pack.depth,
            &mut pack.subject,
            &mut pack.character,
            &mut pack.salient,
            &mut pack.faces,
            &mut pack.heads,
        ] {
            *file = root.join(&*file);
            if profile == Profile::Full {
                ensure!(file.is_file(), "drawing pack file {} is missing", file.display());
            }
        }
        Ok(pack)
    }
}

pub fn local_models_dir() -> PathBuf {
    if let Some(xdg) = std::env::var_os("XDG_DATA_HOME").filter(|value| !value.is_empty()) {
        return PathBuf::from(xdg).join("dms-skwd-transitions/models");
    }
    if let Some(home) = std::env::var_os("HOME").filter(|value| !value.is_empty()) {
        return PathBuf::from(home).join(".local/share/dms-skwd-transitions/models");
    }
    PathBuf::from(".local/share/dms-skwd-transitions/models")
}

pub fn discover_pack(explicit: Option<&Path>) -> Option<(PathBuf, &'static str)> {
    if let Some(path) = explicit {
        return Some((path.to_path_buf(), "custom"));
    }
    let local = local_models_dir().join("pack.json");
    if local.is_file() {
        return Some((local, "local"));
    }
    let system = PathBuf::from(SYSTEM_PACK_PATH);
    if system.is_file() {
        return Some((system, "system"));
    }
    None
}

pub fn inspect_pack(explicit: Option<&Path>) -> PackStatus {
    let Some((path, source)) = discover_pack(explicit) else {
        return PackStatus {
            ready: false,
            source: "none",
            pack_path: None,
            missing: vec![
                local_models_dir().join("pack.json").display().to_string(),
                SYSTEM_PACK_PATH.to_owned(),
            ],
            error: Some("no drawing model pack found".to_owned()),
        };
    };

    let display_path = path.display().to_string();
    let Ok(canonical) = path.canonicalize() else {
        return PackStatus {
            ready: false,
            source,
            pack_path: Some(display_path.clone()),
            missing: vec![display_path],
            error: Some("pack manifest is missing or unreadable".to_owned()),
        };
    };

    let Ok(bytes) = std::fs::read(&canonical) else {
        return PackStatus {
            ready: false,
            source,
            pack_path: Some(canonical.display().to_string()),
            missing: vec![canonical.display().to_string()],
            error: Some("cannot read pack manifest".to_owned()),
        };
    };

    let parsed: Result<Pack, _> = serde_json::from_slice(&bytes);
    match parsed {
        Ok(pack) => {
            if pack.version != VERSION {
                return PackStatus {
                    ready: false,
                    source,
                    pack_path: Some(canonical.display().to_string()),
                    missing: Vec::new(),
                    error: Some(format!("unsupported pack version {}", pack.version)),
                };
            }
            let root = canonical.parent().unwrap_or_else(|| Path::new("."));
            let mut missing = Vec::new();
            for file in [
                &pack.runtime,
                &pack.lineart,
                &pack.depth,
                &pack.subject,
                &pack.character,
                &pack.salient,
                &pack.faces,
                &pack.heads,
            ]
            .into_iter()
            .chain(pack.webgpu.iter())
            {
                let resolved = root.join(file);
                if !resolved.is_file() {
                    missing.push(resolved.display().to_string());
                }
            }
            PackStatus {
                ready: missing.is_empty(),
                source,
                pack_path: Some(canonical.display().to_string()),
                missing,
                error: None,
            }
        }
        Err(err) => PackStatus {
            ready: false,
            source,
            pack_path: Some(canonical.display().to_string()),
            missing: Vec::new(),
            error: Some(err.to_string()),
        },
    }
}

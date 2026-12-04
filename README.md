# Skwd Transitions for DankMaterialShell (DMS)

Autonomous GPU wallpaper transition plugin for **DankMaterialShell (DMS >= 2.0.0)** with **37 precompiled Qt/Quickshell shaders** (`.frag.qsb`) and an optional Rust/ONNX preprocessor (`dms-draw-prep`) for progressive AI stroke-by-stroke drawing reveals. Runs completely inside DMS with no background daemon dependencies.

---

## Quick Start

### 1. Install the plugin

Clone the repository directly into your DMS plugins directory (or symlink your local checkout):

```bash
git clone https://github.com/Jhefry09/dms-skwd-transitions.git \
  ~/.config/DankMaterialShell/plugins/dms-skwd-transitions
```

Enable **Skwd Transitions** in **DMS Settings → Plugins**. All **37 transitions** work immediately out of the box—every `.frag.qsb` shader is precompiled, and `drawing` falls back to real-time GPU edge detection when no AI cache exists.

### 2. Enable AI Progressive Drawing (optional)

Requirements: Rust toolchain (`cargo`) and `curl`.

```bash
cd ~/.config/DankMaterialShell/plugins/dms-skwd-transitions
cargo build --release --manifest-path tools/dms-draw-prep/Cargo.toml
```

Then download and SHA-256 verify the model pack (~565 MB) either by clicking **Download Models** in the plugin settings UI or via CLI:

```bash
./tools/dms-draw-prep/target/release/dms-draw-prep fetch-models
```

`fetch-models` pulls the 9 entries defined in [`models.lock.json`](models.lock.json) into `$XDG_DATA_HOME/dms-skwd-transitions/models` (default `~/.local/share/dms-skwd-transitions/models`):
- **6 ONNX models** from upstream Hugging Face / GitHub (`character`, `depth`, `faces`, `heads`, `salient`, `subject`).
- **3 self-hosted assets** from the [`models-v1`](https://github.com/Jhefry09/dms-skwd-transitions/releases/tag/models-v1) GitHub release (`lineart.onnx`, ONNX Runtime 1.27.0 `libonnxruntime.so`, and optional `libonnxruntime_providers_webgpu.so`).
- If the optional WebGPU provider download fails, `fetch-models` falls back to CUDA/CPU. If the runtime download fails, it falls back only to a compatible system ONNX Runtime (API 27+) and never reuses corrupt local binaries.

---

## Transition Catalog (37 Effects)

| Category | Count | Effects | Notes |
| :--- | :---: | :--- | :--- |
| **Studio 3D** | 5 | `photo-cutout`, `slat-turn`, `crop-relay`, `sunlit-arcade`, `paper-heart` | Physical 3D shading with PMREM studio lighting (`shaders/assets/studio_environment.png`); supports `original`, `theme` (Material 3), and `custom` palettes |
| **AI Drawing** | 1 | `drawing` | Multi-pen progressive stroke reveal with subject-aware choreography; falls back to GPU edge detection when uncached |
| **Signature** | 2 | `cosmic-vortex`, `glitch` | Customizable gravitational twist, scanline rows, chromatic aberration, and glow colors |
| **Standard** | 29 | `chromatic-bloom`, `circle-crop`, `colour-distance`, `crossfade`, `crosshatch`, `crosswarp`, `directional`, `directional-scaled`, `directional-wipe`, `fadecolor`, `glitch-displace`, `heat-melt`, `ink-splash`, `inkwell-drop`, `iris`, `morph`, `mosaic-tumble`, `parametric-glitch`, `perlin`, `pixelate`, `pixelfade-wave`, `plasma-flow`, `polka-dots-curtain`, `puzzle-right`, `randomsquares`, `smoke`, `soft-warp-fade`, `voronoi-shatter`, `zoom-blur-pull` | Classic, geometric, ink, distortion, and fade transitions with configurable tint modes |

---

## Settings & Capabilities

Configured directly from **DMS Settings → Plugins → Skwd Transitions** ([`SkwdTransitionsSettings.qml`](SkwdTransitionsSettings.qml)):

- **Multi-monitor aware:** Manages independent transition windows across every screen via `Quickshell.screens`.
- **Material 3 theme integration:** Studio 3D, `cosmic-vortex`, and standard tints can adapt dynamically to your active DMS palette (`theme`), keep original studio colors (`original`), or use custom pickers (`custom`).
- **Performance & layering:**
  - `renderLayer` (`background` / `overlay`) keeps desktop widgets visible above wallpaper transitions.
  - `shaderQuality` (`balanced` fast IBL vs `high` full PMREM studio environment) and `renderScale`.
  - `blurOnOverview` integrates with Niri overview blur settings.
- **AI Engine tuning (when `drawing` is active):**
  - **Model Profile:** `full` (all 7 ONNX models for depth/subject/face/character choreography) or `lite` (`lineart.onnx` only, ~4x faster).
  - **Compute Device:** `auto` (`CUDA -> WebGPU -> CPU`), `cuda`, `webgpu`, or `cpu`.
  - **Drawing Style:** Stroke choreography (`subject-first`, `background-first`, `simultaneous`), simultaneous pens (`1–12`), and detail level (`full`, `balanced`, `minimal`).

---

## `dms-draw-prep` CLI Reference

Preprocessed stroke and timing maps are cached deterministically by file hash in `$XDG_CACHE_HOME/dms-transitions` (default `~/.cache/dms-transitions`).

| Command | Purpose |
| :--- | :--- |
| `dms-draw-prep fetch-models` | Download/verify `models.lock.json` assets and generate `pack.json` |
| `dms-draw-prep status [--folder <dir>]` | Inspect model pack readiness and cache statistics (JSON output) |
| `dms-draw-prep prep --input <image>` | Generate drawing and timing maps for one wallpaper (`--profile`, `--device`, `--choreography`, `--pens`, `--detail`, `--force`) |
| `dms-draw-prep batch --folder <dir>` | Pre-generate cache entries for all wallpapers in a folder |
| `dms-draw-prep check --input <image>` | Check whether a wallpaper already has a valid cache hit |
| `dms-draw-prep clear-cache` | Remove cached stroke/timing artifacts |

---

## Development & Repository Layout

```text
dms-skwd-transitions/
├── plugin.json                    # DMS plugin manifest (id: dmsSkwdTransitions)
├── SkwdTransitions.qml            # Main daemon & per-screen ShaderEffect coordinator
├── SkwdTransitionsSettings.qml    # Material 3 settings UI & model/cache controls
├── models.lock.json               # Locked SHA-256 manifest for ONNX models & runtime
├── shaders/
│   ├── frag/                      # 37 GLSL fragment shaders
│   ├── qsb/                       # 37 compiled Qt Shader Baker (.frag.qsb) binaries
│   └── assets/                    # Studio PMREM lighting environment texture
└── tools/dms-draw-prep/           # Rust ONNX preprocessing & stroke-baking CLI
```

Run the Rust unit test suite:

```bash
cargo test --manifest-path tools/dms-draw-prep/Cargo.toml
```

---

## License & Third-Party Notices

- Licensed under the [MIT License](LICENSE).
- Third-party shader, algorithm, and ONNX model attributions are documented in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

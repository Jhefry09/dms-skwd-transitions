# Skwd Transitions for DankMaterialShell (DMS)

Autonomous GPU wallpaper transition plugin for **DankMaterialShell (DMS >= 2.0.0)** with **46 precompiled Qt/Quickshell shaders** (`.frag.qsb`), an optional Rust/ONNX preprocessor (`dms-draw-prep`) for progressive AI stroke-by-stroke drawing reveals, an integrated **6-source Wallpaper Downloader**, and optional **Wallpaper Engine / Steam Workshop** support. Runs inside DMS with no mandatory background daemon dependencies.

---

## Quick Start

### 1. Install the plugin

Clone the repository directly into your DMS plugins directory (or symlink your local checkout):

```bash
git clone https://github.com/Jhefry09/dms-skwd-transitions.git \
  ~/.config/DankMaterialShell/plugins/dms-skwd-transitions
```

Enable **Skwd Transitions** in **DMS Settings → Plugins**. All **46 transitions** work immediately out of the box—every `.frag.qsb` shader is precompiled, and `drawing` falls back to real-time GPU edge detection when no AI cache exists.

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
- If the optional WebGPU provider download fails, `fetch-models` falls back to CUDA/CPU. If the runtime download fails, it probes compatible system ONNX Runtime (API 27+) paths across standard Linux and Debian/Ubuntu multiarch locations (`/usr/lib64`, `/usr/lib`, `/usr/lib/x86_64-linux-gnu`, `/usr/lib/aarch64-linux-gnu`, `/usr/local/lib`), skipping unreadable candidates and never reusing corrupt local binaries.

---

## Transition Catalog (46 Effects)

| Category | Count | Effects | Notes |
| :--- | :---: | :--- | :--- |
| **Studio 3D** | 5 | `photo-cutout`, `slat-turn`, `crop-relay`, `sunlit-arcade`, `paper-heart` | Physical 3D shading with PMREM studio lighting (`shaders/assets/studio_environment.png`); supports `original`, `theme` (Material 3), and `custom` palettes |
| **Sand 3D** | 9 | `sand-bloom`, `sand-donut`, `sand-galaxy`, `sand-globe`, `sand-helix`, `sand-maelstrom`, `sand-mobius`, `sand-murmuration`, `sand-tornado` | GPU 3D particle transitions synchronized with per-style base dissolves |
| **AI Drawing** | 1 | `drawing` | Multi-pen progressive stroke reveal with subject-aware choreography; falls back to GPU edge detection when uncached |
| **Signature** | 2 | `cosmic-vortex`, `glitch` | Customizable gravitational twist, scanline rows, chromatic aberration, and glow colors |
| **Standard** | 29 | `chromatic-bloom`, `circle-crop`, `colour-distance`, `crossfade`, `crosshatch`, `crosswarp`, `directional`, `directional-scaled`, `directional-wipe`, `fadecolor`, `glitch-displace`, `heat-melt`, `ink-splash`, `inkwell-drop`, `iris`, `morph`, `mosaic-tumble`, `parametric-glitch`, `perlin`, `pixelate`, `pixelfade-wave`, `plasma-flow`, `polka-dots-curtain`, `puzzle-right`, `randomsquares`, `smoke`, `soft-warp-fade`, `voronoi-shatter`, `zoom-blur-pull` | Classic, geometric, ink, distortion, and fade transitions with configurable tint modes |

---

## Wallpaper Downloader

Open the movable, resizable **Wallpaper Downloader** floating window from **DMS Settings → Plugins → Skwd Transitions**, via IPC (`dms ipc call skwdDownloader open` or `dms ipc call skwdDownloader toggle`), or directly from the **DankDash / Dank Island Wallpapers** footer button and **`Ctrl+D`** shortcut (hooked non-invasively at runtime without editing DMS system files, active when both transitions and `downloaderDashHook` are enabled). The same footer also provides a quick-access **Skwd Transitions Settings** button and **`Ctrl+S`** shortcut. Inside the downloader window, press **`Esc`** or **`Ctrl+D`** to close.

### Built-in Sources & API Keys

| Source | API Key | Where to Get a Free Key |
| :--- | :--- | :--- |
| **Wallhaven** | Optional (NSFW & private collections) | [wallhaven.cc/settings/account](https://wallhaven.cc/settings/account) (`wallhavenApiKey`; optional `wallhavenUsername` for user collections) |
| **Bing Daily** | None | Region configurable via `bingMarket` (default `"en-US"`) |
| **Unsplash** | Required | [unsplash.com/developers](https://unsplash.com/developers) (`unsplashApiKey`) |
| **Pexels** & **Pexels Videos (MP4)** | Required (shared key) | [pexels.com/api](https://www.pexels.com/api/) (`pexelsApiKey`) |
| **Pixabay Videos (MP4)** | Required | [pixabay.com/api/docs](https://pixabay.com/api/docs/) (`pixabayApiKey`) |

- **Download folder & settings:** Defaults for native controls are `downloaderDashHook` (`true`), `downloadFolder` (`""`), and `bingMarket` (`"en-US"`). When `downloadFolder` is empty, destination resolution falls back through `wallpapersFolder` → `SessionData.wallpaperCyclingFolderPath` → active `SessionData.wallpaperPath` directory (ignoring `/.cache/dms/`) → `~/Pictures/Wallpapers`.
- **Video previews & UX:** Infinite progressive scroll, persisted filter state (saved in plugin state so your active source and filters stay selected on reopen), and muted looping previews via `WallpaperVideoPreview.qml` (optional `QtMultimedia`, falling back automatically to the thumbnail if unavailable).
- **Requirements & permissions:** Requires `python3` and the `"process"` / `"network"` permissions declared in [`plugin.json`](plugin.json).
- **Hardened Python 3 stdlib backend** ([`scripts/wallpaper_downloader.py`](scripts/wallpaper_downloader.py)): reads single-line JSON over stdin (keeps API keys out of process arguments), enforces HTTPS-only public IP + per-source host allowlists across redirects, strips `file://` URIs cleanly, validates image/video magic bytes, enforces size caps, and performs atomic writes.

---

## Wallpaper Engine & Steam Workshop (Optional)

Enable **Wallpaper Engine (Optional)** under **DMS Settings → Plugins → Skwd Transitions** to add a **Steam Workshop** tab (`appid=431960`) without replacing DMS's native wallpaper player.

### Hybrid Per-Monitor Playback
- **Workshop Videos (`"type": "video"`):** Linked or copied using sanitized real titles from `project.json` as `<Title>.<ext>` (disambiguated as `<Title> (<id>).<ext>` on collision or if the title resembles a scene bridge tag, falling back to `steam-<id>.<ext>` only when empty), tracked in `$XDG_DATA_HOME/dms-skwd-transitions/we-index.json` with automatic migration of legacy `steam-<id>.<ext>` files, and played **natively by DMS** by default (`VideoWallpaperLayer.qml`, no external engine required) — or optionally via `skwd-paper-v2` when `videoPlaybackBackend` is set to `"skwd-paper"` (see [Performance, Scene Optimization & Power Profiles](#performance-scene-optimization--power-profiles)).
- **Workshop Scenes (`"type": "scene"`):** Captures a PNG preview bridge (`<Title> [we-<id>].png`, falling back to `<Title> [we-<id>].<ext>` or `we-<id>.<ext>` when untitled; tracked in `we-index.json` with legacy `we-<id>.png` migration) via `skwd-paper-v2 capture-scenes` (or the Workshop preview image if unavailable) so DMS keeps **Matugen** color theming and widescreen shader transitions intact. On Niri with the rule below, `skwd-paper` runs inside the backdrop (`namespace: "skwd-paper"`) while the transition window uses `dms:wallpaper-transition-stage` above the backdrop and below desktop widgets, allowing Scenes to preload right after frame 0 of the transition. Live overview blur on active Scenes uses Unix-socket `paper.surface.set` RPC (`blur: 24` / `0`) on Niri when `wePaperLayer` is `"background"` and both `blurOnOverview` and `SettingsData.blurWallpaperOnOverview` are enabled. Switching that monitor back to any image, video, or color—or disabling/unloading the plugin—automatically stops `skwd-paper` (0% external CPU/GPU when idle).
  ```kdl
  layer-rule {
      match namespace="^skwd-paper.*"
      place-within-backdrop true
  }
  ```
- **Scene Properties (`Customize`), Optimization (`Optimize`), Safe Delete & Assets Auto-Discovery:** Edit Workshop scene user properties directly in the downloader's **Customize** drawer (persisted in `$XDG_DATA_HOME/dms-skwd-transitions/we-properties.json` and reapplied live without modifying Workshop files) and per-scene optimization overrides via **Optimize** (`$XDG_DATA_HOME/dms-skwd-transitions/we-scene-opt.json`). **Delete** stops active outputs and removes only plugin-managed bridges, copies, index entries, overrides, and SteamCMD downloads—native desktop Steam Workshop folders are never deleted (a reminder to unsubscribe in Steam is shown instead). Wallpaper Engine's shared `assets/shaders` directory is discovered automatically via `libraryfolders.vdf`, standard Steam roots, and `steamWorkshopDir`.
- **Settings & defaults:** `weEnabled` (`false`, also gated by main `enabled`), `wePaperLayer` (`"background"` / `"bottom"`), `weMute` (`true`), `steamDownloadMode` (`"auto"` / `"steam-client"` / `"steamcmd"`), `steamApiKey`, `steamUsername`, and `steamWorkshopDir`.

### Download Modes
1. **Auto (Smart — Default):** Checks live whether the desktop Steam client is running. While Steam is open, it uses **Open in Steam** so Valve never sends `Session Replaced` to disconnect your client; when Steam is closed, it downloads directly in 1 click via **SteamCMD** (only when both SteamCMD is installed and `steamUsername` is configured—otherwise it stays on **Open in Steam**).
2. **Open in Steam (No Extra Login):** Opens `steam://url/CommunityFilePage/<id>` in your native Steam client so clicking **Subscribe** lets Steam download directly into your Workshop directory, which the plugin detects automatically via **Installed (Local)** / **Rescan Local**.
3. **SteamCMD (1-Click In-Plugin Download):** Always uses **Valve's official SteamCMD CLI** (note: Valve permits only one active Steam session per account, so running `steamcmd` logs out an open desktop Steam client).

> **Security & Transparency Notice — Official Valve SteamCMD:**
> This plugin uses **Valve's official SteamCMD tool** ([developer.valvesoftware.com/wiki/SteamCMD](https://developer.valvesoftware.com/wiki/SteamCMD)), downloaded directly from Valve's official CDN (`https://client-update.steamstatic.com/installer/steamcmd_linux.tar.gz`) with strict tar-slip, symlink, and size verification (or reusing your system `steamcmd` binary).
> SteamCMD runs inside an isolated home directory (`$XDG_DATA_HOME/dms-skwd-transitions/steamcmd_home`) so it never modifies your desktop Steam client's `libraryfolders.vdf` or session tokens.
> **This plugin never asks for, reads, transmits, or stores your Steam password.** The optional one-time login (`Sign in with SteamCMD`) opens your own terminal running Valve's `steamcmd +login <username> +quit` binary directly so authentication and Steam Guard stay completely in Valve's hands (matching `skwd-wall`'s security policy).

### Steam Web API Key (optional)
- **Direct Workshop URLs/IDs** (e.g. `https://steamcommunity.com/sharedfiles/filedetails/?id=3852512843`) and **Installed (Local)** work with **no API key**.
- Full catalog search and tag filtering use a free **Steam Web API key** from [steamcommunity.com/dev/apikey](https://steamcommunity.com/dev/apikey) — enter `localhost` in the **Domain Name** field.

### Installing Optional `skwd-paper` (for Scene Wallpapers)
- **Fedora / Nobara (COPR):**
  ```bash
  sudo dnf copr enable piixini/skwd-wall-v2
  sudo dnf install skwd-paper
  ```
- **Arch Linux / derivatives (AUR):**
  ```bash
  yay -S skwd-paper-bin
  ```

---

## Video Optimization (Optional)

Configured from **DMS Settings → Plugins → Skwd Transitions → Video Optimization** (opt-in, disabled by default). It uses `ffmpeg` / `ffprobe` to transcode oversized video wallpapers into H.264 `yuv420p` MP4 files (`-bf 2 -refs 4 -movflags +faststart`) so DMS plays them with significantly lower CPU, RAM, and VRAM load:

- **Configurable caps:** `videoOptimizeEnabled` (`false`), `videoMaxResolution` (`"720p"`, `"1080p"`, `"1440p"`, `"original"` with orientation-aware scaling and bitrate ceilings: `720p: 8 Mbps`, `1080p: 15 Mbps`, `1440p/original: 25 Mbps`), `videoMaxFps` (`"24"`, `"30"`, `"60"`, `"0"` stored as strings for DMS `SelectionSetting` compatibility), `videoEncoderMode` (`"auto"`, `"nvenc"`, `"vaapi"`, `"cpu"`), and `videoStripAudio` (`true`).
- **Hardware acceleration with safe fallback:** `"auto"` probes `h264_nvenc`, then `h264_vaapi` (discovering render nodes dynamically and setting Intel `LIBVA_DRIVER_NAME=iHD` or AMD `radeonsi` when needed on hybrid laptops), and finally CPU `libx264`.
- **Steam Workshop & existing-library safety:** Transcodes always write to an exclusive temporary file in the destination folder and swap atomically via `os.replace()`. Original Steam Workshop files under `workshop/content/431960/` are never modified, and **Optimize Existing Videos** scans only top-level entries in the download folder without clobbering conflicting `.mp4` files.
- **Requirement:** Install `ffmpeg` (includes `ffprobe`), e.g. `sudo dnf install ffmpeg` on Fedora/Nobara, `sudo pacman -S ffmpeg` on Arch Linux, or `sudo apt install ffmpeg` on Debian/Ubuntu. If `ffmpeg` is missing or errors during a download, the download still completes with the unoptimized video and shows a warning banner.

---

## Performance, Scene Optimization & Power Profiles

### Idle VRAM, Overlay Unmap & Downloader Unload
- **Lazy transition FBOs:** Offscreen transition textures and `ShaderEffectSource` FBOs are instantiated only while preparing/transitioning (`coverImage` stays synchronous for zero-flash transitions), and unused auxiliary FBOs (`srcDrawing`/`srcTiming`/`srcStudioEnv`) cap to `1x1`.
- **Idle overlay unmapping:** `idleOverlayMode` (default `"unmap-on-animated"`; options `"mapped"`, `"unmap-on-animated"`, `"always-unmap"`) avoids compositing an extra full-screen RGBA layer over active videos or scenes.
- **Downloader idle unload:** Under **Wallpaper Downloader**, `downloaderIdleUnloadMin` (default `5` min; options `0`/`1`/`3`/`5`/`10`/`15`/`30`/`-1`) unloads the modal UI and cached thumbnails after closing while preserving `searchQuery`, active source, and filters. Unloading is deferred while downloads, deletes, or scene saves are running.

### Scene Optimization (Global + Per-Scene)
Configured under **DMS Settings → Plugins → Skwd Transitions → Scene Optimization** and per-scene via **Optimize** in the downloader modal (overrides saved in `$XDG_DATA_HOME/dms-skwd-transitions/we-scene-opt.json`):
- **Defaults:** `weSceneMaxDimension` (`1920`), `weSceneMaxFps` (`30`), `weSceneEffectLimit` (`"unlimited"`, with `"balanced"` and `"low"` presets), `weSceneDisableParticles` (`false`), `weIdlePauseSeconds` (`60`), `weLowVramMode` (`true` → `SKWD_PAPER_SCENE_MSAA=0`, `SKWD_PAPER_TEX_MIPS=0`), and `weGpuPreference` (`"auto-igpu"`).
- **Multi-vendor GPU & multi-monitor rules:** Automatic sysfs GPU, Vulkan ICD, and VAAPI discovery isolates the detected Intel or AMD iGPU on hybrid laptops so dGPUs stay asleep, and uses the available GPU on single-GPU desktops. Per-monitor FPS and `project.json` properties stay independent; shared `policy.scene` limits merge conservatively across simultaneous scenes.

### Optional `skwd-paper-v2` Video Playback Backend
Under **Video Optimization**, switch `videoPlaybackBackend` (default `"dms"`) to `"skwd-paper"` to play `.mp4`/`.webm` wallpapers via Vulkan Video / VAAPI hardware decoding through static JPG bridges (`video-bridges/`, `video-bridge-index.json`) without DMS QtMultimedia double-rendering:
- **Settings:** `videoPlaybackBackend` (`"dms"` / `"skwd-paper"`), `videoMaxFps` (`"30"`), `videoOverviewLiveBlur` (`false`), and `videoInterceptExternal` (`true`, automatically bridges raw videos chosen outside the downloader).
- **Picker sync & safe fallback:** Syncs active bridged video selection in the **DankDash** wallpaper picker (`Ctrl+Super+S`) via [`DankDashWallpaperHook.qml`](DankDashWallpaperHook.qml), and falls back cleanly to native DMS playback if `skwd-paper-v2` is unavailable. DankDash lookups are read-only and scoped to the picker's monitor; they do not publish aliases or change the cycling folder. While a video is active, a temporary `<video filename> [vid-<id>].jpg` alias beside the source video keeps DMS's wallpaper/cycling folder and current index anchored to the real library. Existing user files are never replaced, and cleanup conservatively leaves registered aliases in place rather than risk deleting one; only plugin-owned temporary directories are removed. If the source folder is not writable (or is a Steam Workshop content folder), the plugin falls back to the internal cache path.

### Reactive Power & Performance Profiles
Driven reactively by `BatteryService` and `PowerProfileWatcher` (zero polling). Settings: `powerProfilesEnabled` (`true`), `powerProfileOverride` (`""`), and `powerRestoreWallpaperOnAC` (`true`). Profiles can be created, duplicated, reordered, edited, deleted, and reset in Settings.

| Default Profile | Trigger | Video Policy | Scene Policy | Extras |
| :--- | :--- | :--- | :--- | :--- |
| **Power Saver (Battery)** | `battery` + `power-saver` | `skip` | `skip` | Lightweight `drawing-fallback` crossfade (`wp_crossfade.frag`), `autoProcessAI` paused, idle overlay unmapped |
| **On Battery** | `battery` + `any` | `static-poster` | `optimize` (`1280px`, `24 fps`, no particles, `30s` idle) | `autoProcessAI` paused, `performance` shader quality (`0.5` scale) |
| **Plugged In (Normal)** | `ac` + `any` | `allow` | `allow` | Inherits normal quality, scale, and transitions |

- **Supported policies:** `allow`, `optimize` (scenes), `static-bridge` (scenes), `static-poster` (videos), and `skip` (switches to static wallpapers with anti-loop protection and optional automatic restore when AC reconnects).

---

## Settings & Capabilities

Configured directly from **DMS Settings → Plugins → Skwd Transitions** ([`SkwdTransitionsSettings.qml`](SkwdTransitionsSettings.qml)):

- **Sectioned settings:** General, Effects, Drawing & AI, Downloads & Video, Wallpaper Engine, and Power pages keep everyday controls separate from advanced tuning. The rail collapses to icons at narrow widths. Use **Ctrl+F** or **/** to search all sections; **Enter** opens the first matching page and **Esc** clears the search.

- **Multi-monitor aware:** Manages independent transition windows across every screen via `Quickshell.screens`.
- **Material 3 theme integration:** Studio 3D, `cosmic-vortex`, and standard tints can adapt dynamically to your active DMS palette (`theme`), keep original studio colors (`original`), or use custom pickers (`custom`).
- **Performance & layering:**
  - `renderLayer` (`background` / `bottom` / `overlay`) keeps desktop widgets visible above wallpaper transitions.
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
├── SkwdTransitions.qml            # Main daemon, shader coordinator & hybrid WE orchestrator
├── SkwdTransitionsSettings.qml    # Settings shell, shared state & section navigation
├── components/settings/          # Category rail, search, reusable sections & six settings pages
├── DankDashWallpaperHook.qml      # Runtime DankDash / Dank Island buttons, Ctrl+D / Ctrl+S hook & video picker sync
├── WallpaperDownloaderModal.qml   # Movable floating browser for 6 sources + Steam Workshop
├── WallpaperVideoPreview.qml      # Lazy QtMultimedia muted preview with thumbnail fallback
├── models.lock.json               # Locked SHA-256 manifest for ONNX models & runtime
├── scripts/
│   ├── wallpaper_downloader.py    # Hardened stdlib downloader, Steam Workshop & WE backend
│   ├── test_wallpaper_downloader.py # Offline unit & security tests
│   └── test_video_bridge_qml.js   # Node regression harness for QML lifecycle functions
├── shaders/
│   ├── frag/                      # 46 GLSL fragment shaders
│   ├── qsb/                       # 46 compiled Qt Shader Baker (.frag.qsb) binaries
│   └── assets/                    # Studio PMREM lighting environment texture
└── tools/dms-draw-prep/           # Rust ONNX preprocessing & stroke-baking CLI
```

Run the unit test suites:

```bash
python3 -m unittest discover -s scripts -p 'test_*.py' -v
node scripts/test_video_bridge_qml.js
cargo test --manifest-path tools/dms-draw-prep/Cargo.toml
```

---

## Credits & Third-Party Integrations

- **Skwd Suite (`liixini`):** [`skwd-wall` / `skwd-paper` / `skwd-deck`](https://github.com/liixini/skwd-wall) (MIT) — 45 transition shaders (Studio 3D, Sand 3D, AI Drawing, Standard), `dms-draw-prep` stroke-baking algorithms, optional external `skwd-paper` Wallpaper Engine Scene renderer, and Steam Workshop integration patterns.
- **DankMaterialShell (DMS) & Quickshell:** [`AvengeMedia/DankMaterialShell`](https://github.com/AvengeMedia/DankMaterialShell) (MIT) and [`quickshell.org`](https://quickshell.org) — host shell, Material 3 UI components, native `VideoWallpaperLayer`, and DankDash / Dank Island surfaces.
- **Wallpaper API Providers:** [Wallhaven](https://wallhaven.cc), [Microsoft Bing Daily](https://www.bing.com), [Unsplash](https://unsplash.com), [Pexels](https://www.pexels.com), and [Pixabay](https://pixabay.com).
- **Optional External Tools & Ecosystems:** **Valve** ([Steam Web API](https://steamcommunity.com/dev/apikey) and official [SteamCMD](https://developer.valvesoftware.com/wiki/SteamCMD)), **Wallpaper Engine** ([`wallpaperengine.io`](https://www.wallpaperengine.io/)), **FFmpeg / FFprobe** ([`ffmpeg.org`](https://ffmpeg.org/)), **ONNX Runtime** ([`microsoft/onnxruntime`](https://github.com/microsoft/onnxruntime)), and upstream ONNX vision models.

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for full license texts and detailed attributions.

---

## License

Licensed under the [MIT License](LICENSE).

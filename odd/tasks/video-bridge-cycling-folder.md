# Video Bridge Cycling Folder Fix

Branch: `fix/video-bridge-cycling-folder` | Base: `3b9523b` | Risk: item 3 (shared video-bridge/DMS cycling behavior)

## Specs

- **S1 — Keep DMS on the real video folder**: “yo tengo los wallpapers en la ruta de "/home/jhefry/wallpapers/" pero no entiendo por que hay veces que se cambia de la nada a esta ruta "Ihome/jhefry/.local/share/dms-skwd-transitions/video-bridges" en la imagen lo puedes ver, pero eso es en la parte de la misma configuracion del gestor de dms y no del pluguin asi que no se si el pluguin puede estar interfiriendo, verificalo”. The plugin must not make DMS display or cycle the internal `video-bridges` directory as the wallpaper folder when a video is played through `skwd-paper`.
- **S2 — Present the bridge through the source folder**: Keep the master bridge cache in plugin data, but expose the active bridge to DMS through a hidden path inside the source video's folder so DMS's path-derived folder and cycling behavior remain anchored to the real folder. Do not overwrite an existing user path and fall back safely when the source folder is not writable.
- **S3 — Repair existing sessions**: A bridge path persisted by an older version must be migrated to the source-folder path when the plugin can resolve the original video, without re-preparing the video or changing the user's chosen cycling folder semantics.
- **S4 — Verification**: Add regression tests for session-path creation, cache reuse, fallback, and no-overwrite behavior. Verify QML syntax, the full Python suite, and live DMS state after reload.

## Tasks

- [x] **T1** (S1-S2, S4) | Route: inline | Add failing Python tests for the source-folder bridge alias and fallback, then implement it. | Commit: pending
- [x] **T2** (S1-S3, S4) | Route: inline | Use the session path in QML, set the correct cycling folder, and migrate existing bridge paths after resolution. | Commit: pending
- [ ] **T3** (S4) | Route: inline + native review | Run tests and live DMS verification, review the candidate, and record evidence. | Commit: pending

## Log

- **L1** (2026-12-27): User report: “yo tengo los wallpapers en la ruta de "/home/jhefry/wallpapers/" pero no entiendo por que hay veces que se cambia de la nada a esta ruta "Ihome/jhefry/.local/share/dms-skwd-transitions/video-bridges" en la imagen lo puedes ver, pero eso es en la parte de la misma configuracion del gestor de dms y no del pluguin asi que no se si el pluguin puede estar interfiriendo, verificalo”.
- **L3** (2026-12-27): Implemented and verified the fix. Python creates a hidden `.dms-skwd-video-bridges` symlink in the source video's folder (unless the path is a Steam Workshop content folder or an existing user path), returns `session_path` with `video_bridge_prepare`/`video_bridge_resolve`, and keeps the master cache in plugin data. QML applies `session_path`, sets per-monitor/global cycling folder from the original video, and migrates existing master bridge paths after resolution. Live DMS verification on eDP-1: applying `/home/jhefry/wallpapers/breathe.mp4` produced `/home/jhefry/wallpapers/.dms-skwd-video-bridges/breathe [vid-0615cd0d7b25].jpg` with `folderPath=/home/jhefry/wallpapers`; cycling from that state selected `/home/jhefry/wallpapers/0452.jpg` (not a bridge); original wallpaper restored. DMS recursive listing of `/home/jhefry/wallpapers` returned 290 real wallpapers and 0 alias entries. Python: 86/87 tests pass, with the same pre-existing `test_we_scene_opt_crud_and_cascade` environmental failure (29 local Workshop scenes vs 1). Rust: 14/14. `py_compile` and `git diff --check` pass. Host `qmllint` cannot parse the pre-existing optional chaining at `SkwdTransitions.qml:2386` (baseline fails identically); DMS loads the changed file successfully.
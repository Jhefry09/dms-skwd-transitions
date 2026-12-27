# Settings UI Redesign

Branch: `feat/settings-ui-redesign-slices` | Delivery: `ask-on-risk` | QML structural checks + DMS settings validation
Base commit: `b617a81` | Reference: installed Orbit Bluetooth settings UI (category rail, one page at a time, Advanced folds)
Risk: item 6 (visual/layout regressions are not fully covered by an automated UI suite)

## Specs

- **S1 — Section navigation**: “revisa como es la interfaz de ajustes de el pluguin, la siento demasiada saturada, estaba pensando en que seria mejor si lo organizamos como otro de los pluguins que tengo instalado el orbitbluetho, ese tambien tiene varias cosas pero esta organizado por secciones, revisalo y genera un plan para el rediseño”. Reorganize settings into clear sections with a category rail and one visible page at a time; compact navigation remains usable at narrow widths.
- **S2 — Approved information architecture**: “me parece correcto el plan, ejecuta”. Provide General, Effects, Drawing & AI, Downloads & Video, Wallpaper Engine, and Power pages. Use DMS's own plugin enable/disable control; do not duplicate an on/off switch inside the plugin settings.
- **S3 — Progressive disclosure**: Show effect-specific controls only for the selected effect/family. Put credentials, maintenance, encoding and advanced tuning behind clearly labelled Advanced folds. Keep explanatory text short and contextual.
- **S4 — Search after navigation**: Add cross-section search after the navigation/reorganization delivery: Ctrl+F focuses, Esc clears, results identify their section, and matches inside Advanced open that fold.
- **S5 — Preserve behavior and persistence**: Keep every existing setting key, default, conditional visibility, process action and persisted value. Preserve state while changing pages. Separate QML pages may use DMS setting widgets because `QmlUtils.findSettings` resolves PluginSettings through the parent chain.
- **S6 — Verification**: Check wide and narrow layouts, Niri and non-Niri states, Studio and non-Studio selections, battery and no-battery states, missing optional dependencies, and ongoing operations. Confirm no settings are lost and no unrelated daemon/backend behavior changes.

## Tasks

- [x] **T1** (S1, S5) | Route: inline (worker unavailable: routed to unavailable Opus 5.5) | Build the category navigation shell and reusable page/section components; verify PluginSettings persistence through the parent chain. | Commit: `526304a`
- [x] **T2** (S1-S3, S5) | Route: inline | Migrate General and Effects, including contextual effect-family controls. | Commit: `549c802`
- [x] **T3** (S1-S3, S5) | Route: inline (worker unavailable) | Migrate Drawing & AI and Downloads & Video into independent pages. | Commit: `9ff257b`, `2a5f29f`
- [x] **T4** (S1-S3, S5) | Route: inline (worker unavailable) | Migrate Wallpaper Engine and Power into independent pages. | Commit: `168b5d8`, `c753433`
- [x] **T5** (S4) | Route: inline | Add the cross-section search index, keyboard shortcuts and Advanced-fold integration after T1-T4. | Commit: `526304a` plus page integrations through `c753433`
- [x] **T6** (S6) | Route: inline + native review slices (independent verifier unavailable) | Run structural/behavioral checks, review the complete diff and document results. | Commit: `526304a..c753433` (final docs follow-up)

## Log

- **L1** (2026-12-27): User request: “revisa como es la interfaz de ajustes de el pluguin, la siento demasiada saturada, estaba pensando en que seria mejor si lo organizamos como otro de los pluguins que tengo instalado el orbitbluetho, ese tambien tiene varias cosas pero esta organizado por secciones, revisalo y genera un plan para el rediseño”.
- **L2** (2026-12-27): User approved the proposed plan with “me parece correcto el plan, ejecuta” and asked which subagents were configured because `gentle-ai-explore` could not access `us.anthropic.claude-opus-5-5`. Work proceeds with the available Amazon Bedrock Ergo 1.0 model and explicit fallbacks; unavailable subagent routing must not block the authorized work.
- **L3** (2026-12-27): Created `feat/settings-ui-redesign` from updated `main` at `b617a81`. The first delivery is navigation/reorganization; search follows as a separate work unit.
- **L4** (2026-12-27): Implemented the six-page settings shell and migrated all sections. The 94 pre-existing `settingKey` values and their label/default/min/max metadata are equivalent after normalization; every rendered setting is inside a matching SearchGate. `qmllint` passes on the root and all 14 components. A `qmltestrunner` check of SettingsView passes 3 tests/19 assertions (search, category counts, openFirst, clear, pick). Live DMS `plugin-scan reload` and `settings openWith plugin:dmsSkwdTransitions` succeed with no new QML errors. Python: 84/85 tests pass; `test_we_scene_opt_crud_and_cascade` fails because this workstation's local Workshop scan returns 29 scenes instead of the test's isolated 1, reproduced unchanged from `main` (environmental baseline failure, not a regression). Rust: 14/14 tests pass.
- **L5** (2026-12-27): Split the oversized implementation into reviewable commits on `feat/settings-ui-redesign-slices`: `526304a` (navigation components), `549c802` (General/Effects), `9ff257b` (Drawing/AI), `2a5f29f` (Downloads/Video), `168b5d8` (Wallpaper Engine), `c753433` (Power/docs). Every slice passes `qmllint`; the final tree is identical to the implementation checkout. The original `feat/settings-ui-redesign` branch remains as a backup.
- **L6** (2026-12-27): Independent verification is unavailable: `gentle-ai-verify` fails with the same `us.anthropic.claude-opus-5-5` AccessDenied error as the explorer/worker. Native review created lineage `review-28cfffabb47fa71a` for the first slice but could not launch reviewers because `review-risk`, `review-readability`, and `review-reliability` have no model routing configured. The user chose to configure available models in `/gentle:profiles`; review resumes after that configuration.
- **L7** (2026-12-27): Native review approved all six slices with risk, readability and reliability lenses; all six authorities are burned. Lineages: `526304a` → `review-28cfffabb47fa71a`; `549c802` → `review-1d38b6626414ac8f`; `9ff257b` → `review-b3cdb97b8e28643c`; `2a5f29f` → `review-591a4ad96512e9f3`; `168b5d8` → `review-b697c8d1315d4091`; `c753433` → `review-f2f7b351138031ff`. The final slice's readability reviewer initially produced two invalid payloads with `amazon.nova-lite-v1:0`; after routing `review-readability` to `global.amazon.ergo-1.0`, the remaining readability and reliability slots passed and the slice closed approved.
- **L8** (2026-12-27): User UI correction: “hay secciones que estan dedicadas a una cosa pero esa cosa esta comprimida en un desplegable y eso no tiene sentido ya que tengo que hacer un click en su seccion y luego otro para abrir el desplegable y son las secciones de "drawing & AI" y "power" y otra cosa mas el pluguin ya se puede apagar desde la misma configuracion de dms asi que no tiene sentido agregarle otro mas dentro del plugin, quita ese boton de apagado que agregaste”. Removed the redundant plugin-level enable toggle. After a follow-up clarification, removed the Drawing & AI and Power collapsible wrappers entirely (not merely expanded), leaving flat content like General. Rendered settings keys are 93 (the `enabled` key remains owned by DMS).
- **L9** (2026-12-27): Follow-up commit `d0b8d80` approved by native review lineage `review-5dc7f121a1623c35` (risk/readability/reliability). No blocking findings; the reviewer claims are informational and match the requested UI cleanup.
- **L10** (2026-12-27): User clarified the collapsibles should be removed entirely, not left expanded. Removed the `SettingsSection` wrappers from Drawing & AI and Power in `92bcc61`; content is now flat like General. `qmllint` passes, DMS reload/open succeeds, and native review lineage `review-a26e7223e9916a7e` approved the change.
- **L11** (2026-12-27): Verified the CodeRabbit question about the removed `enabled` toggle. DMS `PluginService.enablePlugin()` / `disablePlugin()` call `SettingsData.setPluginSetting(pluginId, "enabled", true|false)` (`PluginService.qml:914-921`, `:1020-1022`), and `PluginComponent.loadPluginData()` reads the same store through `SettingsData.getPluginSettingsForPlugin(pluginId)` (`PluginComponent.qml:129-134`). Live check: `plugins disable dmsSkwdTransitions` persisted `enabled: false`; `plugins enable dmsSkwdTransitions` persisted `enabled: true`; `plugin-scan status` returned `loaded daemon`. The DMS control is sufficient; no plugin-side toggle is needed.

## Non-blocking review findings

The provider approved every slice and states that none of these findings opened a correction or reopens a review. The claims below are reviewer text, not verified defects; several are context false positives.

- `526304a` (`review-28cfffabb47fa71a`):
  - **R2-1** (`components/settings/SearchGate.qml:67`, readability, WARNING): “The function 'expandMatchedSection' is called twice unnecessarily”
  - **R2-2** (`components/settings/SearchGate.qml:67`, readability, WARNING): “The function 'expandMatchedSection' is not necessary and can be inlined”
  - **R2-3** (`components/settings/SettingsSection.qml:113`, readability, WARNING): “The 'header' item's 'Accessible.onPressAction' can be simplified to toggle 'expanded'”
- `549c802` (`review-1d38b6626414ac8f`):
  - **R2-EffectsSettingsPage-A-Readability** (`components/settings/EffectsSettingsPage.qml:461`, readability, WARNING): “The variable settings is used multiple times in the file but is not defined within the file.”
  - **R2-GeneralSettingsPage-A-Readability** (`components/settings/GeneralSettingsPage.qml:31`, readability, WARNING): “The variable settings is used multiple times in the file but is not defined within the file.”
  - **R2-SkwdTransitionsSettings-M-Readability** (`SkwdTransitionsSettings.qml:56`, readability, WARNING): “The variable videoOptSectionExpanded is introduced but never used.”
- `9ff257b` (`review-b3cdb97b8e28643c`):
  - **R2-1** (`SkwdTransitionsSettings.qml:1701`, readability, SUGGESTION): “The new category 'Drawing & AI' in PluginSettings should be moved to DrawingSettingsPage for better organization.”
  - **R2-2** (`components/settings/DrawingSettingsPage.qml:11`, readability, SUGGESTION): “The DrawingSettingsPage should have a subtitle to clarify its purpose.”
- `2a5f29f` (`review-591a4ad96512e9f3`):
  - **R2-SkwdTransitionsSettings-Category-Duplication** (`SkwdTransitionsSettings.qml:1694`, readability, WARNING): “Category 'downloads' is duplicated in SkwdTransitionsSettings.qml and DownloadsSettingsPage.qml”
- `168b5d8` (`review-b697c8d1315d4091`):
  - **R2-001** (`SkwdTransitionsSettings.qml:1695`, readability, WARNING): “Added a new settings page for Wallpaper Engine without documenting its purpose.”
  - **R2-002** (`components/settings/WallpaperEngineSettingsPage.qml:1`, readability, SUGGESTION): “The new WallpaperEngineSettingsPage.qml file is a duplicate of settings from SkwdTransitionsSettings.qml.”
- `c753433` (`review-f2f7b351138031ff`):
  - **R2-001** (`components/settings/PowerSettingsPage.qml:11-95`, readability, WARNING): “The outer SearchGate repeats the same three setting keys declared by the inner SearchGates, creating two sources of truth for search membership. Adding or renaming a power setting in only the inner gates would let the outer section gate suppress a control that the inner gate considers a match. Derive the section-level keys from the child gates or use a single gating level.”
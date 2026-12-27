# Settings UI Redesign

Branch: `feat/settings-ui-redesign` | Delivery: `ask-on-risk` | QML structural checks + DMS settings validation
Base commit: `b617a81` | Reference: installed Orbit Bluetooth settings UI (category rail, one page at a time, Advanced folds)

## Specs

- **S1 — Section navigation**: “revisa como es la interfaz de ajustes de el pluguin, la siento demasiada saturada, estaba pensando en que seria mejor si lo organizamos como otro de los pluguins que tengo instalado el orbitbluetho, ese tambien tiene varias cosas pero esta organizado por secciones, revisalo y genera un plan para el rediseño”. Reorganize settings into clear sections with a category rail and one visible page at a time; compact navigation remains usable at narrow widths.
- **S2 — Approved information architecture**: “me parece correcto el plan, ejecuta”. Provide General, Effects, Drawing & AI, Downloads & Video, Wallpaper Engine, and Power pages. Keep the global enable control outside page navigation.
- **S3 — Progressive disclosure**: Show effect-specific controls only for the selected effect/family. Put credentials, maintenance, encoding and advanced tuning behind clearly labelled Advanced folds. Keep explanatory text short and contextual.
- **S4 — Search after navigation**: Add cross-section search after the navigation/reorganization delivery: Ctrl+F focuses, Esc clears, results identify their section, and matches inside Advanced open that fold.
- **S5 — Preserve behavior and persistence**: Keep every existing setting key, default, conditional visibility, process action and persisted value. Preserve state while changing pages. Separate QML pages may use DMS setting widgets because `QmlUtils.findSettings` resolves PluginSettings through the parent chain.
- **S6 — Verification**: Check wide and narrow layouts, Niri and non-Niri states, Studio and non-Studio selections, battery and no-battery states, missing optional dependencies, and ongoing operations. Confirm no settings are lost and no unrelated daemon/backend behavior changes.

## Tasks

- [x] **T1** (S1, S5) | Route: inline (worker unavailable: routed to unavailable Opus 5.5) | Build the category navigation shell and reusable page/section components; verify PluginSettings persistence through the parent chain. | Commit: pending
- [x] **T2** (S1-S3, S5) | Route: inline | Migrate General and Effects, including contextual effect-family controls. | Commit: pending
- [x] **T3** (S1-S3, S5) | Route: inline (worker unavailable) | Migrate Drawing & AI and Downloads & Video into independent pages. | Commit: pending
- [x] **T4** (S1-S3, S5) | Route: inline (worker unavailable) | Migrate Wallpaper Engine and Power into independent pages. | Commit: pending
- [x] **T5** (S4) | Route: inline | Add the cross-section search index, keyboard shortcuts and Advanced-fold integration after T1-T4. | Commit: pending
- [ ] **T6** (S6) | Route: inline + independent verifier attempt | Run structural/behavioral checks, review the complete diff and document results. | Commit: pending

## Log

- **L1** (2026-12-27): User request: “revisa como es la interfaz de ajustes de el pluguin, la siento demasiada saturada, estaba pensando en que seria mejor si lo organizamos como otro de los pluguins que tengo instalado el orbitbluetho, ese tambien tiene varias cosas pero esta organizado por secciones, revisalo y genera un plan para el rediseño”.
- **L2** (2026-12-27): User approved the proposed plan with “me parece correcto el plan, ejecuta” and asked which subagents were configured because `gentle-ai-explore` could not access `us.anthropic.claude-opus-5-5`. Work proceeds with the available Amazon Bedrock Ergo 1.0 model and explicit fallbacks; unavailable subagent routing must not block the authorized work.
- **L4** (2026-12-27): Implemented the six-page settings shell and migrated all sections. The 94 pre-existing `settingKey` values and their label/default/min/max metadata are byte-equivalent after normalization; every rendered setting is inside a matching SearchGate. `qmllint` passes on the root and all 14 components. A `qmltestrunner` check of SettingsView passes 3 tests/19 assertions (search, category counts, openFirst, clear, pick). Live DMS `plugin-scan reload` and `settings openWith plugin:dmsSkwdTransitions` succeed with no new QML errors. Python: 84/85 tests pass; `test_we_scene_opt_crud_and_cascade` fails because this workstation's local Workshop scan returns 29 scenes instead of the test's isolated 1, reproduced unchanged from `main` (environmental baseline failure, not a regression). Rust: 14/14 tests pass.
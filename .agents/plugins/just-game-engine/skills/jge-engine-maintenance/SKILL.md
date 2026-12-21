---
name: jge-engine-maintenance
description: >-
  Use when developing, refactoring, debugging, or reviewing the core
  `just_game_engine`, `just_editor_core`, `just_game_engine_editor`,
  `just_game_engine_cli`, or plugin repositories inside
  `just_game_engine_workspace`. Covers layer graphs, barrel exports,
  unpublished dependency overrides, guard tests, and commit conventions.
---

# Maintaining Just Game Engine, Core, Editor & Plugins

Workspace layout: `just_game_engine_workspace` (or standalone sibling checkouts):
- `packages/` — 32 pub.dev-published package repos (each is its own git repo).
- `plugins/` — 15 GitHub-only Asset Store plugin/kit repos + `release_plugin.dart`.
- Workspace `pubspec_overrides.yaml` links them into the workspace game.

## 1. Local Overrides for Unpublished Changes
Never commit `path:` dependencies in `pubspec.yaml`. Put local overrides in git-ignored `pubspec_overrides.yaml` (or use `just dev link <folder>`):
```yaml
dependency_overrides:
  just_editor_core:
    path: ../just_editor_core
  just_game_engine:
    path: ../just_game_engine
```
Delete entries and re-run `flutter pub get` to verify against published versions.

## 2. Package Layer & Barrel Rules

### `just_game_engine`
- Public libraries: `lib/just_game_engine.dart` (2D/core), `lib/just_game_engine_3d.dart` (3D opt-in), `lib/widgets.dart` (optional screen UI).
- One barrel per top-level folder under `lib/src/` (`src/<feature>/<feature>.dart`); no subfolder barrels; non-exported declarations must be `@internal`.
- Layer order (top → bottom; never import upward, no cross-feature loops):
  1. `core` (`Engine`, `BuiltInComponents`, `registerDefaultSystems` — nothing imports it)
  2. `level_map`
  3. `graphics` (`graphics_2d`, `graphics_3d`)
  4. `timeline`, `animation` (`animation` imports `timeline`)
  5. `gameplay`
  6. `sprites`, `particles`, `parallax`, `effects`, `physics`
  7. `rendering`, `services` (`services` imports `rendering`)
  8. `reactive`, `localization`, `subtitle`, `narrative`, `audio`, `input`, `navigation`, `scenes`, `camera`
  9. `ecs` (imports no feature; `VelocityComponent` lives here)
  10. `foundation`, `interfaces`, `assets`, `storage` (leaves)
- Guard tests: `test/library_layout_test.dart`, `test/no_process_state_test.dart`, `test/camera/output_camera_imports_test.dart`.

### `just_editor_core`
- Public libraries: `just_editor_core.dart`, `host.dart` (host-only APIs), `kit.dart` (engine-free UI kit), `io.dart` (`dart:io` seam).
- Layers (bottom → top):
  1. `io`, `input`, `view`, `settings`, `log`
  2. `look`
  3. `scope` (kernel — imports no feature)
  4. `assets`
  5. `scene`, `project` (`project` may read `scene`, not vice versa)
  6. `history`
  7. `designer`, `inspector`, `scene_tree`
  8. `modules` (composition root)
- Guard tests: `test/library_layout_test.dart`, `test/no_static_final_styles_test.dart`, `test/look/editor_dropdown_test.dart`, `test/scene/scene_starters_parity_test.dart`, `test/example_test.dart`, `test/look/kit_test.dart`, `test/input/editor_keys_test.dart`.

### `just_game_engine_editor`
- Public libraries: `just_game_engine_editor.dart`, `asset_store.dart`, `decals.dart`, `graphics.dart`, `materials.dart`, `particles.dart` (exporting barrels with explicit `show` lists).
- Layers (bottom → top):
  1. `asset_store`, `audio`, `camera`, `docks`, `materials`, `play`, `project`, `tileset`, `viewport`
  2. `entities`, `problems`
  3. `decals`, `graphics`, `level_map`, `particles`, `prefabs`
  4. `physics`, `scene_tree`, `scenes`, `tags`
  5. `assets`, `timeline`
  6. `inspector`, `level_designer`
  7. `plugin` (`JustGameEditorPlugin`, `BuiltInEditorModule`, `BuiltInDocks`, `commands`, `ViewportInput`)
  8. `chrome` (`JustGameEngineEditor`, `EditorOverlay`, settings, toolbars, start card)
- Module features (`materials/`, `asset_store/`, `graphics/graphics_3d/`) must import no other editor feature and only `just_editor_core.dart`, `io.dart`, `kit.dart` (never `host.dart`).
- Guard tests: `test/library_layout_test.dart`, `test/plugin/reassemble_test.dart`, `test/plugin/readme_snippets_test.dart`, `test/inspector/inspector_look_test.dart`, `test/problems/unknown_components_test.dart`, `test/play/play_snapshot_test.dart`, `test/inspector/component_round_trip_test.dart`, `test/chrome/mac_keys_test.dart`.

## 3. Cross-Repo Impact Checklist
Before merging a change, check downstream consumers:
- **`just_game_engine_formats`** change → update `just_game_engine`, `just_editor_core` (`scene_starters_parity_test.dart`), `just_game_engine_cli`.
- **Component saved form** change → update `SceneStarters` in `just_game_engine_formats` (if needed) and keep `ComponentDefinition` backwards-compatible or add migration.
- **`EditorModule` / `just_editor_core`** change → run `flutter analyze` and `flutter test` in `just_game_engine_editor` and affected plugins (`just_ui_editor`, `just_sprite_editor`, `just_input_editor`, `just_animator_editor`, `just_rig_editor`, `just_platformer_kit`, `just_third_person_kit`, `just_world_builder_kit`, etc.).
- **Rename of `JustGameEditorPlugin`, `EditorScope`, `LevelDesignerSession`, `"Runtime editor initialized."`, or `"Just Runtime Editor"`** → update `ReleaseRules` in `just_game_engine_cli`.
- **Heartbeat change** (`.dart_tool/just_core_cli/editor.lock`) → edit `EditorHeartbeat` in `just_game_engine_formats` (shared by `EditorPresence` and `just_game_engine_cli`).

## 4. Commit Conventions
Use Conventional Commits: `<type>(<scope>): <short summary>`.
- Types: `feat`, `fix`, `docs`, `refactor`, `perf`, `test`, `chore`.
- Mark breaking API or saved-format changes with `!` and a `BREAKING CHANGE:` footer.
- Keep `CHANGELOG.md`, `README.md`, `API.md` (engine), and `ARCHITECTURE.md` updated with user-visible or structural changes.
- Bug fixes must include a regression test that fails without the fix.

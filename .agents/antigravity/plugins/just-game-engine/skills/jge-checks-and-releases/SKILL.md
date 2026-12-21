---
name: jge-checks-and-releases
description: >-
  Use when running test suites (unit, widget, GPU, perf), verifying release
  safety and release builds, validating `just_store.json` manifests, preparing
  pub.dev releases in dependency order, or releasing GitHub store plugins with
  `plugins/release_plugin.dart`.
---

# Checks, Verification & Releases

Workspace layout: `just_game_engine_workspace` (with `packages/` and `plugins/` checkouts) or standalone package repositories.

## 1. Per-Package Verification
Run from the target package root:
```bash
dart format --output=none --set-exit-if-changed lib example   # or only changed files
flutter analyze                                                # must be 0 issues
flutter test
```
On Windows PowerShell, chain with `;` and check `$LASTEXITCODE`.

### Special Test Tags & Scripts
- **`just_game_engine`**:
  - 2D only: `flutter test -x physics3d -x graphics3d`
  - GPU tests (must pass, none skipped): `flutter test --enable-impeller --enable-flutter-gpu --tags gpu`
  - Perf benchmarks (before & after on same machine): `flutter test --tags perf --run-skipped`
  - Process state guard: `flutter test test/no_process_state_test.dart`
  - Web/IO check: ensure `dart:io` / `dart:html` only appear in conditional native halves (today `lib/src/storage/engine_storage_io.dart`).
- **`just_game_engine_editor`**:
  - GPU tests (1 file at a time): `dart run tool/test_gpu.dart` (runs `--enable-impeller --enable-flutter-gpu --tags gpu --concurrency=1`)
  - Note: `test/level_map/tiled_import_test.dart` expects sibling `../just_tiled/test/fixtures`.
- **`just_editor_core`**:
  - No GPU needed; verify `flutter test` covers `library_layout_test.dart`, `no_static_final_styles_test.dart`, `editor_dropdown_test.dart`, `scene_starters_parity_test.dart`, and `example_test.dart`.

## 2. Game Release-Safety Verification
From a game project root (or workspace root):
```bash
just check                                              # release imports + saved formats
just doctor                                             # editor isolation, SDK pin, store links
just game build windows                                 # release build + post-build verification
just game check release-build --platform web            # verify built JS/Wasm output
```
Manual equivalent right after building:
```bash
flutter build windows --release
dart run tool/check_release_build.dart --platform windows
```
Confirm:
- `test/release_imports_test.dart` and `test/main_editor_release_gate_test.dart` pass.
- `just.json` pins the expected Flutter version (`3.47.9`).
- `pubspec.yaml` has no `path:` dependencies.

## 3. Releasing Store Plugins (`plugins/<name>`)
Always rehearse first with `--check` from the workspace root:
```bash
dart plugins/release_plugin.dart <plugin> --check
```
What `release_plugin.dart` validates:
1. `just_store.json` exists; `id` & `version` match `pubspec.yaml`.
2. `version` matches `stage` (alpha / beta / stable rules).
3. `requires` entries are valid.
4. `CHANGELOG.md` has a `## <version>` section.
5. `.github/workflows/release.yml` exists and its `STORE_VERSION` is published on pub.dev.
6. Git working tree is clean, on a branch (not detached HEAD), `v<version>` tag not already on GitHub, `main` can fast-forward (unless `--no-main`).
7. Rehearses packing with the published `just_asset_store` tool (unless `--no-rehearse`).

To actually release (only when the user explicitly confirms): run from the user's terminal with SSH access:
```bash
dart plugins/release_plugin.dart <plugin> [more plugins...]
```
Flags: `--check`, `--yes`, `--no-main`, `--no-rehearse`, `--no-watch`, `--claim=CODE`.

## 4. Ecosystem Publish Order (pub.dev)
Publish strictly bottom-up so every resolver finds what it needs:
1. Leaf & native packages (`just_game_engine_formats`, `just_dart`, `just_signals`, `just_di`, `just_memory`, `just_deflate`, `just_zstd`, `just_storage`, `just_database`, `just_colours`, `just_tiled`, `just_gamepads`, `just_inputs`, `just_audio_engine`, `just_box_2d`, `just_jolt`, `just_recast`, `just_meshopt`, `just_occlusion`, `just_physics_engine`, `just_graphics_engine`, `just_debugger`, `just_asset_store`)
2. `just_game_engine`
3. `just_editor_core`
4. `just_game_engine_editor`
5. `just_core_cli`
6. `just_game_engine_cli` **last** (carries `GameSet` versions + `just: flutter:` pin; `just_core_cli`'s `ToolSet` points to it)
7. GitHub store plugins (`plugins/release_plugin.dart`)

Run `dart pub publish --dry-run` before publishing any pub.dev package. Never run live `dart pub publish` or push release tags without explicit user confirmation.

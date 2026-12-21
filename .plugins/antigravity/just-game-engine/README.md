# Just Game Engine Plugin

An Antigravity plugin for working across **Just Game Engine**, **Just Game Engine Editor**, **`just_editor_core`**, and their kits and Asset Store plugins (in a `just_game_engine_workspace` checkout or standalone repos).

## What's Included

### Rules (`rules/AGENTS.md`)
Always-on guardrails scoped to Just Game Engine projects and repositories: Flutter version pinning, release-safety gating (`kDebugMode`), `dart:io` web/wasm safety, `just_signals` state rules, hot-reload getter rules, safe file writes, macOS key handling, and `just_store.json` / `pubspec.yaml` integrity.

### Skills (`skills/`)
- **`jge-game-development`** — Building 2D/3D games with `just_game_engine`, ECS, `ComponentDefinition`, scenes, cameras, physics, level maps, streaming, floating origin, kits, and the `just` CLI (`just game run|build|scene|check|doctor|mcp`).
- **`jge-editor-and-modules`** — Authoring `EditorModule` plugins, gameplay kits, docks, workspaces, tools, overlays, inspector field editors, and checks on `just_editor_core`, plus host integration with `EditorWiring`.
- **`jge-engine-maintenance`** — Maintaining the engine, core, editor, and plugin repos: layer graphs, barrels, `EngineContext` vs `EditorScope`, guard tests, `pubspec_overrides.yaml`, cross-repo API impact, and commit conventions.
- **`jge-checks-and-releases`** — Running unit/widget/GPU/perf test suites, release-import and release-build verification, `just_store.json` validation, and releasing GitHub store plugins with `plugins/release_plugin.dart`.

### Agents (`agents/`)
- **`jge-architecture-reviewer`** — Read-only reviewer that checks diffs or modules against layer boundaries, barrel rules, process-state bans, web safety, hot-reload getter rules, undo semantics, and `ReleaseRules` sentinels.
- **`jge-release-verifier`** — Verification specialist for running and auditing format, analyze, test, release-safety, `just_store.json`, and `release_plugin.dart --check` gates without pushing or publishing.

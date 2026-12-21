# Just Game Engine Conventions

Apply these rules whenever working on a Just Game Engine game, `just_game_engine`, `just_editor_core`, `just_game_engine_editor`, or any kit/plugin inside a `just_game_engine_workspace` checkout (or standalone checkouts of those repos).

## Release Safety & Entry Points
- Keep `lib/main.dart` completely free of editor/dev-only packages (`just_game_engine_editor`, `just_editor_core`, `just_sprite_editor`, `just_input_editor`, `just_animator_editor`, `just_rig_editor`, and kit `editor.dart` libraries).
- Keep `lib/main_editor.dart` gated by a single compile-time constant `if (kDebugMode) { await _runEditor(); } else { runApp(...); }` branch — never an early `if (!kDebugMode) { ...; return; }`, which leaves editor code reachable to the compiler.
- Editor-only packages belong in `dev_dependencies`. Kits that ship a runtime half belong in `dependencies`, with their game code importing only the runtime library and `lib/main_editor.dart` / `lib/editor/` importing `editor.dart`.
- Never hand-edit generated Asset Store files (`lib/editor/store_modules.g.dart`, `lib/game/store_extensions.g.dart`); run `just store generate` or use the Asset Store instead.
- Do not change `pubspec.yaml` dependencies to `path:` dependencies. Use local, git-ignored `pubspec_overrides.yaml` (or `just dev link`) for unreleased checkouts.

## Flutter & Format Pins
- Match the project's pinned Flutter version in `just.json` (currently `3.47.9`, range `>=3.47.1 <3.48.0`) because 3D rendering uses Flutter GPU.
- Saved formats (`SceneFormat.current` = 11, timeline format = 3, animator graph format = 3) and migrations belong in `just_game_engine_formats`. Never break existing saved data: unknown components must round-trip through `UnknownTypesComponent`, and older files migrate in memory until saved.

## Cross-Platform & File Safety
- Every package must compile for Android, iOS, Windows, macOS, Linux, Web (JS and Wasm). Never import `dart:io` or `dart:html` directly in `lib/`:
  - In `just_game_engine`, use conditional imports (e.g. `*_web.dart` / `*_io.dart`).
  - In `just_editor_core`, `just_game_engine_editor`, and editor modules, import `package:just_editor_core/io.dart` (and use its `fileImage` instead of `Image.file`).
- Write project files through `ProjectFiles` (`writeString`, `writeBytes`, safe `rename`). Reject untrusted paths escaping the project with `ProjectFiles.isContained` / `PackageAssetPaths.isWritable`. Compare paths with `ProjectFiles.samePath`, never `==`.

## Architecture, State & Hot Reload
- **No process-wide mutable state**: keep engine state in `EngineContext` (`context.slot(...)` or registries) or `World`; keep editor state in `EditorScope` (`EditorScope.service(...)`).
- **Signals, not `ChangeNotifier`**: editor state uses `just_signals` (`Signal`, `Computed`, `batch`, `SignalBuilder` / `SignalConsumer`).
- **Getters for hot reload**: component definitions, prefabs, workspaces, docks, markers, `SettingPref`s, `TextStyle`s, `Vector2`/`Vector3` constants, and anything reading `EditorTheme` must be getters (or `const`), never `static final` or top-level `final`.
- **One undo stack**: route scene edits through `scope.history` (`EditorCommand`, `ComponentFieldCommand`, `ComponentEdit.begin`…`commit`, or `CompositeCommand`). Register authored-state guards for live previews so previews never leak into saves or play-tests.
- **Never hold `LevelMapComponent` / `LevelMapData` references** across frames, Stop, or undo; look maps up by `LevelMapRef` (`scope.mapDocs`) and layers by id.
- **Preserve saved IDs**: never rename existing `EditorModule.id`, dock IDs (`editor.docks`), or command IDs (`editor.keys.shortcuts`). Every new `EditorModule` member must have a default implementation.
- **Keys & UI**: bind shortcuts via `DesignerCommand` + `KeyBinding` and read modifiers via `EditorKeys` / `ModifierKeys` (Cmd on macOS, Backspace deletes; settings store `Ctrl+`). Wrap self-key-handling panels in `EditorKeyClaim`. Build editor UI from `package:just_editor_core/kit.dart` (use `EditorDropdown`, never Material `DropdownButton`). Use British spelling (`colour`) in editor user-facing text.
- **State disposal**: never query `EditorScope` inside `State.dispose`.
- **Layer & barrel discipline**: keep one folder per feature with a `<feature>/<feature>.dart` barrel; import only same-or-lower layers with no cross-feature cycles; mark non-exported helpers `@internal`.

## Manifest & Naming Contracts
- In `just_game_engine_editor` and `just_editor_core`, `just_game_engine_cli`'s `ReleaseRules` checks for package paths, `JustGameEditorPlugin`, `EditorScope`, `LevelDesignerSession`, `"Runtime editor initialized."`, and `"Just Runtime Editor"`. Update `just_game_engine_cli` alongside any rename.
- For store plugins (`plugins/*`), `just_store.json`'s `id` and `version` must match `pubspec.yaml`'s `name` and `version`, and `editor.editorOnlyLibraries` must list every editor-only library (`["*"]` for editor-only plugins).

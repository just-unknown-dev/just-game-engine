---
name: jge-editor-and-modules
description: >-
  Use when authoring or modifying an EditorModule, gameplay kit editor half,
  Level Designer tool/overlay, inspector field editor, dock, workspace,
  contribution to another workspace, or SceneValidator on top of
  `just_editor_core` and `just_game_engine_editor`.
---

# Authoring Editor Modules & Kits (`just_editor_core`)

## 1. Which Package to Depend On
- **Module/kit packages**: depend on `just_editor_core` (`package:just_editor_core/just_editor_core.dart`), NOT `just_game_engine_editor`.
- **UI-only tools (no engine)**: import `package:just_editor_core/kit.dart`.
- **File / platform access**: import `package:just_editor_core/io.dart` instead of `dart:io` (provides throwing web stand-ins so games still compile for Web/Wasm). Use its `fileImage(path, version:)` instead of `Image.file`.
- **Tests needing the host / Level Designer**: add `just_game_engine_editor` to `dev_dependencies` and construct `EditorScope(world: ..., builtIns: const [BuiltInEditorModule.new], modules: [...])`.

## 2. `EditorModule` Contract
Extend `EditorModule` and override only what you need (every member has a default). Write dynamic definitions as **getters**, not `static final`, so hot reload refreshes them:
- **Lifecycle**: `id` (permanent — keys `editor.modules.<id>` in scenes), `name`, `icon`; `onRegister(EditorModuleContext)` (once), `onReassemble` (every hot reload), `onSceneOpened`, `onSceneSaving`, `onUpdate`, `onAssetChanged(path)`, `onPlayStateChanged(playing)`, `dispose`.
- **Level Designer**: `prefabs` (active designer only), `sharedPrefabs` (all designers), `prefabCategories`, `createTools` + `toolGroups`, `overlays` (`InteractiveOverlay` receives pointer input before tools), `createSnapProviders`, `createSessionState` (`ToolContext.stateOf<T>()`), `saveEditorData` / `restoreEditorData`, `statusControls`, `designerPanels`, `layers`, `gridTopology` (`SquareGrid` or `HexGrid` via `HexGridModule`), `tiledObjectMappers`, `providesLevelDesigner`, `designerModes`.
- **Commands & Keys**: `commands` (`DesignerCommand` with scope `always` / `editor` / `designer`, optional `Dimensions`) and `keyBindings` (`KeyBinding` where `control` maps to Cmd on macOS and stores `Ctrl+` in settings).
- **Chrome & Docks**: `docks` (`DockDefinition`, order `200+`; built-ins use `0–99`), `workspaces` (`WorkspaceDefinition`), `workspaceContributions` (inject `WorkspaceTool`, `WorkspaceSection`, or `WorkspaceOverlay` into `WorkspaceIds.material3D`, `WorkspaceIds.material2D`, etc.), `settingsSections`, `toolbarButtons`, `gettingStartedTips`, `themePresets`.
- **Inspector**: `fieldEditors`, `fieldAccessories`, `componentExtras`, `componentGroups`, `inspectorSections`, `inheritedColors`.
- **Assets**: `assetKinds` (icon, filter, preview, `drop`), `assetActions`, `dataFileSuffixes` (prevents `.ui.json`, etc. from being treated as sprite atlases).
- **Scene tree & 3D**: `sceneTreeActions`, `rowDecorations`, `entityIcons`, `protectionRule`, `viewFactories`, `markers`, `pickTests` (`EntityRayTest`), `viewportOverlays`, `viewportHandles` (`HandleDragSession`), `prefabVariants`.
- **Project & Validation**: `tags`, `validators` (`SceneValidator` returning `SceneProblem` with optional `ProblemFix` pushed to undo).

## 3. Essential Implementation Rules
- **State**: store per-editor module state on `EditorScope` using `EditorScope.service(...)` or `createSessionState`, backed by `just_signals` (`Signal`, `Computed`, `batch`). Never keep process-wide registries or `ChangeNotifier`s.
- **Undo**:
  - Single field edit: `ComponentFieldCommand` (include exact field name so similarly labelled fields never merge).
  - Whole-component edit: `ComponentEdit.begin(scope, component)` … `commit(label)`.
  - Multi-step edit: `CompositeCommand`.
  - Document-based workspaces keep their own undo stack and integrate dirty tracking via `EditorHistory.dirty` / `markSaved` / `breakMerge`.
- **Workspaces**: build with `WorkspaceHeader`, `WorkspaceFullScreenButton`, `WorkspaceKeyScope`, and `mayLeaveUnsaved` from `kit.dart`. Register close guards with `WorkspaceContext.setCloseGuard`. Call `reloadAssets(path)` after saving so the live game refreshes.
- **UI & Input**:
  - Use kit widgets (`EditorIconButton`, `EditorButton`, `EditorSearchField`, `CommitTextField`, `EditorToggle`, `EditorSegmented`, `EditorSlider`, `EditorChip`, `EditorBadge`, `EditorToolbar`, `EditorSectionHeader`, `EditorCard`, `EditorEmptyState`, `EditorAlert`, `EditorDialogFrame`, `EditorDropdown`, `ScrubbableNumberField`). Never use Material `DropdownButton`.
  - Take colours from `EditorTheme`, sizes from `EditorMetrics` (targets >= 24 px), write font sizes at 100% scale. Use British spelling (`colour`).
  - Wrap widgets handling their own keys in `EditorKeyClaim(claims: ...)`. Read modifiers via `EditorKeys` / `ModifierKeys`, never `isControlPressed`.
- **File I/O**: write through `ProjectFiles` (`writeString` / `writeBytes` atomic replace, safe `rename`), check `ProjectFiles.isContained` / `PackageAssetPaths.isWritable`, compare with `ProjectFiles.samePath`.
- **Disposal**: never read `EditorScope` inside `State.dispose`.
- **Preview safety**: if previewing edits on live entities, register an authored-state guard on `EditorScope.authoredStateGuards`.
- **Maps**: never cache `LevelMapComponent` or `LevelMapData`; look up via `LevelMapRef` (`scope.mapDocs`).

## 4. Packaging as a Store Plugin (`plugins/<name>`)
1. Expose runtime code from `lib/<name>.dart` (if kit) and editor module from `lib/editor.dart` (or `lib/<name>.dart` for editor-only plugins).
2. Add `just_store.json` with:
   - `id` == `pubspec.yaml` `name`, `version` == `pubspec.yaml` `version`, `stage` (`alpha`, `beta`, `stable`).
   - `kind`: `"editor-extension"` (editor-only) or `"kit"` (ships runtime).
   - `editor.editorOnlyLibraries`: `["*"]` for editor-only, or `["package:<name>/editor.dart"]` for kits.
   - `editor.modules`: `[{"class": "<MyModule>", "library": "package:<name>/editor.dart", "order": ...}]`.
   - `requires`: compatible `flutter`, `just_game_engine`, `just_game_engine_editor` ranges.
3. Add `.github/workflows/release.yml`, `LICENSE`, `CHANGELOG.md`, and `store/card.png`.

## 5. Testing a Module
Test without launching the editor using a bare `EditorScope`:
```dart
final world = World()..initialize();
final scope = EditorScope(
  world: world,
  modules: [MyModule()],
  settingsStore: MemorySettingsStore(),
);
addTearDown(scope.dispose);
```
Use `Directory.systemTemp.createTempSync` for file tests (never fixed paths) and `waitUntil` / `deleteWhenFree` for real async I/O.

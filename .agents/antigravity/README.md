# Antigravity Plugins

This directory groups [Antigravity](https://antigravity.google/) plugins for the Just Game Engine ecosystem. It is excluded from pub.dev releases via `.pubignore`.

## Layout

```text
.agents/antigravity/
├── README.md
└── plugins/
    └── just-game-engine/
        ├── plugin.json
        ├── README.md
        ├── assets/
        ├── rules/
        ├── agents/
        └── skills/
```

## Available Plugins

| Plugin | Path | Description |
| --- | --- | --- |
| **Just Game Engine** (`just-game-engine`) | `plugins/just-game-engine/` | Rules, skills, and subagents for building games with `just_game_engine`, authoring `EditorModule` plugins on `just_editor_core`, maintaining the engine/editor/plugin repos, reviewing architecture, and verifying releases. |

## Installing a Plugin

Copy a plugin directory into your global Antigravity plugins folder (or register it via `plugins.json`):

- **macOS / Linux:** `~/.gemini/config/plugins/<plugin-name>/`
- **Windows:** `%USERPROFILE%\.gemini\config\plugins\<plugin-name>\`

For automatic workspace discovery when opening a project directly, place or symlink the plugin under `.agents/plugins/<plugin-name>/` in that workspace.

## Adding Another Plugin

1. Create `.agents/antigravity/plugins/<plugin-name>/` with a `plugin.json` manifest (lowercase kebab-case `name`, unique across plugins).
2. Add only the subdirectories it uses: `rules/AGENTS.md`, `skills/<skill>/SKILL.md`, `agents/<agent>.md`, `assets/`, `mcp_config.json`, or `hooks.json`.
3. Keep files free of machine-specific local paths.
4. Add a row to the **Available Plugins** table above.

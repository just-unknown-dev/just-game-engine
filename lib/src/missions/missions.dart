/// Missions
///
/// What the player has to do, from a `*.mission.json` file: objectives one
/// after another or together, what makes it fail, what comes of it, and a
/// way back to the last checkpoint. [MissionSystem] plays them
/// (`world.missions`); `context.missions` has the kinds of objectives and
/// effects, where the game adds its own.
library;

export 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show
        MissionEffectData,
        MissionFile,
        MissionMarkerData,
        MissionObjectiveData;
export 'mission.dart';
export 'mission_definitions.dart';
export 'mission_effects.dart';
export 'mission_events.dart';
export 'mission_goals.dart';
export 'mission_library.dart';
export 'mission_params.dart';
export 'mission_system.dart';
export 'mission_trigger_component.dart';

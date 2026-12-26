/// Ready-made Flutter widgets for a game's screen UI. Optional: a game runs
/// without them, so the main library leaves them out.
///
/// ```dart
/// import 'package:just_game_engine/just_game_engine.dart';
/// import 'package:just_game_engine/widgets.dart';
/// ```
///
/// - Dialogue: `DialogueBox` and `DialogueChoices`, UI for a
///   `DialogueRunner`.
/// - Subtitles: `SubtitleOverlay`, which shows a `SubtitleController`'s
///   cues.
/// - Localization: `LocalizationBuilder`, `LocalizedText`, `LocaleSelector`
///   and `context.t()` / `context.tr()` (`BuildContextLocalization`). They read the
///   `LocalizationScope` that `GameWidget` puts around the game when
///   `engine.context.localization` is set.
/// - Maps: `MiniMap` and `WorldMapView` (moved by a `WorldMapController`),
///   and `MarkerLayer`, which shows a world's markers over the game.
/// - Missions: `MissionTracker`, what there is to do.
/// - Camera: `GameCameraControls` — wheel and pinch zoom, drag to pan, and
///   on-screen zoom buttons.
/// - Input, from `just_inputs`: `OnScreenControls` (touch sticks and
///   buttons, with `OnScreenVisibility`, `OnScreenButtonFace` and
///   `OnScreenStickPainter`) and the rebinding UI — `RebindList`,
///   `RebindButton`, `RebindRow`, `rebindRows` and `BindingLabel`.
library;

export 'package:just_inputs/just_inputs.dart'
    show
        BindingLabel,
        OnScreenButtonFace,
        OnScreenControls,
        OnScreenStickPainter,
        OnScreenVisibility,
        RebindButton,
        RebindList,
        RebindRow,
        rebindRows;

export 'src/camera/camera_controls.dart' show GameCameraControls;
export 'src/localization/localization_widget.dart'
    show
        BuildContextLocalization,
        LocaleSelector,
        LocalizationBuilder,
        LocalizedText;
export 'src/missions/mission_tracker.dart';
export 'src/narrative/widgets/dialogue_box.dart';
export 'src/narrative/widgets/dialogue_choices.dart';
export 'src/subtitle/subtitle_overlay.dart';
export 'src/world_map/marker_layer.dart';
export 'src/world_map/mini_map.dart';
export 'src/world_map/world_map_view.dart';

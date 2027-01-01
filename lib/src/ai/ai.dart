/// AI
///
/// What makes a character act by itself: a behaviour tree
/// ([BehaviorTreeComponent], `*.bt.json`) that decides, senses that notice
/// ([SensesComponent]), squads that take turns ([SquadComponent],
/// `AiSquads`), and movers that take it there ([AiMover]). What they share
/// is on `context.ai`, where the game adds its own nodes.
library;

export 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show BehaviorTreeFile, BehaviorNodeData, BehaviorPartData, BehaviorValue;
export 'ai_context.dart';
export 'ai_definitions.dart';
export 'ai_events.dart';
export 'ai_library.dart';
export 'ai_mover.dart';
export 'behavior_node.dart';
export 'behavior_node_types.dart';
export 'behavior_nodes.dart';
export 'behavior_tree_component.dart';
export 'behavior_tree_system.dart';
export 'blackboard.dart';
export 'senses.dart';
export 'squads.dart';
export 'utility.dart';

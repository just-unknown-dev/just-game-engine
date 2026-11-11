/// Animation
///
/// The animator graph: the state machine that picks which clip an entity's
/// sprite or 3-D model plays — layers, sub-machines, blend trees — and its
/// runtime (`AnimatorRuntime`), world-free so an editor can step it too.
/// Clips play through the ECS (`SpriteAnimationComponent`), and any field
/// animates with a timeline.
library;

export 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show
        AnimatorParameterType,
        AnimatorParameter,
        AnimatorOp,
        AnimatorCondition,
        AnimatorState,
        AnimatorTransition,
        AnimatorGraph,
        AnimatorBlendType,
        AnimatorBlendMode,
        AnimatorStateBehaviour,
        AnimatorAction,
        AnimatorActionSection,
        AnimatorRootMotion,
        AnimatorRootMotionMode,
        AnimatorBlendMotion,
        AnimatorBlendLeaf,
        AnimatorBlendTree,
        AnimatorEntryTransition,
        AnimatorDurationMode,
        AnimatorCurve,
        AnimatorInterruption,
        AnimatorEvent,
        AnimatorWindow,
        AnimatorDriver,
        AnimatorDriverOp,
        AnimatorDriverWhen,
        AnimatorNodeKind,
        AnimatorConduit,
        AnimatorAlias,
        AnimatorComment,
        AnimatorPath,
        AnimatorMachine,
        AnimatorLayer,
        AnimatorLayerBlending,
        AnimatorMask,
        AnimatorOverrideSet,
        BoneMaskEntry,
        BoneMaskFile,
        BoneMaskSpace,
        ClipRef,
        HumanoidAutoMap,
        HumanoidAutoMapResult,
        HumanoidBodyPart,
        HumanoidBone,
        HumanoidSide,
        MirrorNames,
        RigAxis,
        RigChain,
        RigCollider,
        RigExpression,
        RigFile,
        RigSpring;
export 'animator_component.dart';
export 'animation_targets.dart';
export 'animator_behaviours.dart';
export 'animator_bindings.dart';
export 'animator_runtime.dart';
export 'animator_system.dart';
export 'sprite_animation_target.dart';
export 'animation_context.dart'
    show ContextAnimation, AnimatorGraphLoader, AnimatorOverrideSetLoader;
export 'animation_definitions.dart';

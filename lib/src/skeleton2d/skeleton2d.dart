/// 2-D skeletal characters: parts on bones from a `.skeleton2d.json`,
/// posed by clips, drawn in one pass; sockets on their bones.
library;

export 'package:just_game_engine_formats/just_game_engine_formats.dart'
    show
        Attachment2D,
        Attachment2DKind,
        Bone2D,
        Clip2D,
        Ik2DConstraint,
        Key2D,
        Key2DCurve,
        Skeleton2DFile,
        Skin2D,
        Slot2D,
        Slot2DBlend,
        VertexWeight2D,
        boneChannels2D;

export 'bone_player_2d.dart';
export 'ik_2d.dart';
export 'ik_2d_components.dart';
export 'mesh_2d.dart';
export 'pose_modifiers_2d.dart';
export 'ragdoll_2d_component.dart';
export 'ragdolls_2d.dart';
export 'skeleton_2d_animation_target.dart';
export 'skeleton_2d_boxes.dart';
export 'skeleton_2d_component.dart';
export 'skeleton_2d_data.dart';
export 'skeleton_2d_definitions.dart';
export 'skeleton_2d_render_item.dart';
export 'skeleton_2d_system.dart';
export 'skeletons_2d.dart';
export 'socket_2d_component.dart';
export 'spring_bones_2d_component.dart';

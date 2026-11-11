/// A 2-D skeletal character on an entity.
library;

import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:meta/meta.dart' show internal;

import '../ecs/ecs.dart';
import '../sprites/atlas/atlas.dart';
import 'bone_player_2d.dart';
import 'skeleton_2d_data.dart';

/// Draws and plays a 2-D skeleton (`.skeleton2d.json`): parts from an
/// atlas on bones, posed by its clips — Spine-like — the bones data, not
/// entities. The entity's transform places the skeleton's origin.
///
/// With no animator it plays [clip]; an animator plays the skeleton's
/// clips through its states and layers instead.
class Skeleton2DComponent extends Component {
  /// A skeleton from [skeleton].
  Skeleton2DComponent({
    this.skeleton = '',
    this.skin = '',
    this.clip = '',
    this.speed = 1,
    this.playing = true,
    this.flipX = false,
    this.tint,
    this.scale = 1,
    this.layer = 0,
    this.zOrder = 0,
    this.pixelArt = false,
    this.castsShadows = false,
  });

  /// The `.skeleton2d.json` drawn.
  String skeleton;

  /// The skin worn; several separated by commas, a later one's parts over
  /// an earlier's (`goblin, red hat`); empty for the default.
  String skin;

  /// The clip played with no animator; empty for the setup pose.
  String clip;

  /// How fast [clip] plays.
  double speed;

  /// Whether [clip] moves on.
  bool playing;

  /// Whether it faces the other way (mirrored about its origin).
  bool flipX;

  /// A tint over every part; null for none.
  Color? tint;

  /// Pixels of the skeleton per unit of the world.
  double scale;

  /// The draw layer, and order within it, of the whole skeleton.
  int layer, zOrder;

  /// Whether its parts are drawn with hard pixel edges.
  bool pixelArt;

  /// Whether it casts 2-D shadows.
  bool castsShadows;

  /// Whether it faces left now: [flipX], or what an animator facing its
  /// velocity says (runtime, not saved).
  bool get facesLeft => facingOverride ?? flipX;

  /// What an animator turned it to face; null leaves [flipX].
  @internal
  bool? facingOverride;

  /// The skeleton as loaded and posed: runtime, never saved. Its system
  /// sets it; an editor's preview may set its own.
  Skeleton2DInstance? instance;
}

/// A [Skeleton2DComponent]'s skeleton, loaded and posed: its data, its
/// atlas, its pose now, every bone's world transform at the last fixed
/// step and now (for drawing between).
final class Skeleton2DInstance {
  /// [data] loaded from [path], drawn from [atlas].
  Skeleton2DInstance(this.path, this.data, this.atlas)
    : pose = Pose2D(data),
      world = Float64List(data.boneCount * 6),
      previousWorld = Float64List(data.boneCount * 6) {
    worldOf2D(pose, world);
    previousWorld.setAll(0, world);
  }

  /// The file.
  final String path;

  /// Its bones, slots and clips.
  final Skeleton2DData data;

  /// Where its parts' images are; null when it has none.
  final SpriteAtlas? atlas;

  /// The pose now.
  final Pose2D pose;

  /// Each bone's world transform now and at the last step (six floats a
  /// bone, skeleton space: see [worldOf2D]).
  final Float64List world, previousWorld;

  /// Seconds into the clip played with no animator.
  double time = 0;

  /// Whether an animator poses it (and [time] is not used).
  bool animated = false;

  /// Seconds it has run: what its flip-book parts turn by.
  double elapsed = 0;

  final Map<int, String> _shown = {};

  /// The parts set by [setAttachment], by slot index.
  Map<int, String> get attachmentOverrides => Map.unmodifiable(_shown);

  /// Shows the part called [name] in [slot] whatever the clips say (a
  /// sword drawn, a hat lost; empty for nothing), until set back with
  /// null. False when the skeleton has no such slot.
  bool setAttachment(String slot, String? name) {
    final s = data.slotIndex(slot);
    if (s < 0) return false;
    if (name == null) {
      _shown.remove(s);
    } else {
      _shown[s] = name;
    }
    return true;
  }

  /// Puts the [setAttachment] parts in the pose.
  void applyAttachmentOverrides() {
    for (final MapEntry(key: slot, value: name) in _shown.entries) {
      pose.attachments[slot] = name;
    }
  }

  /// What the animator plays on it; null without one.
  BonePlayer2D? player;

  /// Starts a step: the pose now becomes the last step's.
  void beginStep() => previousWorld.setAll(0, world);

  /// Ends a step: the world transforms of the pose now.
  void endStep() => worldOf2D(pose, world);

  /// Every bone's world transform [alpha] of the way from the last step
  /// to now, into [out] (six floats a bone).
  void worldAt(double alpha, Float64List out) {
    for (var i = 0; i < world.length; i++) {
      out[i] = previousWorld[i] + (world[i] - previousWorld[i]) * alpha;
    }
  }

  /// Bone [bone]'s world transform [alpha] of the way from the last step
  /// to now, into [out] (six floats).
  void boneAt(int bone, double alpha, Float64List out) {
    final o = bone * 6;
    for (var k = 0; k < 6; k++) {
      out[k] =
          previousWorld[o + k] + (world[o + k] - previousWorld[o + k]) * alpha;
    }
  }
}

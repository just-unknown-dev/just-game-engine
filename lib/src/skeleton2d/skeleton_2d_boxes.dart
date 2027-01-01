/// A 2-D skeleton's hitboxes: the outlines its box parts show, in the
/// world.
library;

import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:just_dart/just_dart.dart' show Matrix4;
import 'package:just_game_engine_formats/just_game_engine_formats.dart';

import '../ecs/ecs.dart';
import 'skeleton_2d_component.dart';

/// The hitboxes [entity]'s skeleton shows now — each slot showing a box
/// part (`Attachment2DKind.box`), by slot name — as outlines in the world:
/// where its bones are [alpha] of the way from the last fixed step (1 for
/// now), mirrored when it faces left. Empty before it has loaded.
Map<String, List<Offset>> skeletonBoxes2D(Entity entity, {double alpha = 1}) {
  final c = entity.getComponent<Skeleton2DComponent>();
  final transform = entity.getComponent<TransformComponent>();
  final instance = c?.instance;
  if (c == null || transform == null || instance == null) return const {};
  final data = instance.data;
  final owner = Matrix4.identity();
  transform.interpolatedToWorldInto(owner, alpha);
  final m = owner.storage;
  final flip = c.facesLeft ? -1.0 : 1.0;
  final scale = c.scale == 0 ? 1.0 : 1 / c.scale;
  final bone = Float64List(6);
  final out = <String, List<Offset>>{};
  for (var s = 0; s < data.slotCount; s++) {
    final part = data.attachment(s, instance.pose.attachments[s], skin: c.skin);
    if (part == null || part.kind != Attachment2DKind.box) continue;
    instance.boneAt(data.slotBones[s], alpha, bone);
    final v = part.vertices;
    out[data.file.slots[s].name] = [
      for (var i = 0; i + 1 < v.length; i += 2)
        () {
          final x =
              (bone[0] * v[i] + bone[1] * v[i + 1] + bone[4]) * flip * scale;
          final y = (bone[2] * v[i] + bone[3] * v[i + 1] + bone[5]) * scale;
          return Offset(
            m[0] * x + m[4] * y + m[12],
            m[1] * x + m[5] * y + m[13],
          );
        }(),
    ];
  }
  return out;
}

/// Whether [point] is inside [outline] (a closed loop).
bool boxContains2D(List<Offset> outline, Offset point) {
  var inside = false;
  for (var i = 0, j = outline.length - 1; i < outline.length; j = i++) {
    final a = outline[i], b = outline[j];
    if ((a.dy > point.dy) != (b.dy > point.dy) &&
        point.dx < (b.dx - a.dx) * (point.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}

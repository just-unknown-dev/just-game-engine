/// A model's morph targets set by name, fed each fixed step and drawn
/// between steps.
library;

import 'package:just_graphics_engine/assets.dart';

import 'ik_3d_modifiers.dart';
import 'morph_targets_3d_component.dart';
import 'pose_modifier_3d.dart';

/// Sets a model's morph target weights by name ([MorphTargets3DComponent]'s):
/// [take] gives each step's values; [apply] writes them over the pose's,
/// drawn [PoseModifier3DContext.alpha] of the way from the last step's —
/// a target named on several meshes (a face, its teeth) set on each.
final class MorphTargets3DModifier extends IKModifier3D {
  Map<String, List<int>> _indices = const {};
  Map<int, double> _before = {}, _now = {};

  @override
  int get rank => 5;

  @override
  bool get isReady => _now.isNotEmpty;

  /// Finds [model]'s targets by name.
  void configure(ModelData model) {
    final names = model.morphs.names;
    final indices = <String, List<int>>{};
    for (var i = 0; i < names.length; i++) {
      (indices[names[i]] ??= []).add(i);
    }
    _indices = indices;
    _before = {};
    _now = {};
  }

  /// Takes [values] (target name to weight) as this step's; what was
  /// before becomes the last step's.
  void take(Map<String, double> values) {
    final now = <int, double>{};
    for (final MapEntry(key: name, value: v) in values.entries) {
      for (final i in _indices[name] ?? const <int>[]) {
        now[i] = v;
      }
    }
    _before = {for (final e in now.entries) e.key: _now[e.key] ?? e.value};
    _now = now;
  }

  /// Weight [index]'s value this step, for tests; null when not set.
  double? valueOf(int index) => _now[index];

  @override
  void apply(PoseModifier3DContext c) {
    final weights = c.pose.weights;
    for (final MapEntry(key: i, value: v) in _now.entries) {
      if (i >= weights.length) continue;
      final from = _before[i] ?? v;
      final value = from + (v - from) * c.alpha;
      weights[i] += (value - weights[i]) * weight;
    }
  }
}

/// Face shapes on a 3-D model: its morph targets set by name.
library;

import '../../../ecs/ecs.dart';

/// Sets a model's morph targets — face shapes, a muscle's bulge — by name,
/// over what its clips play: an expression from its rig (`RigFile
/// .expressions`: `happy`, `blink`), weights of its own, weights read from
/// the animator's parameters, and, above all, weights game code sets each
/// step ([weightsNow]: lip sync, a blink).
///
/// Goes on the model's entity. A target none of these name plays as its
/// clips have it.
class MorphTargets3DComponent extends Component {
  /// Morph targets set by name.
  MorphTargets3DComponent({
    Map<String, double>? weights,
    Map<String, String>? params,
    this.expression = '',
    this.expressionWeight = 1,
    this.expressionParam = '',
  }) : weights = weights ?? {},
       params = params ?? {};

  /// Targets' weights, by target name.
  Map<String, double> weights;

  /// Targets whose weight an animator parameter gives: target name to
  /// parameter name.
  Map<String, String> params;

  /// The rig expression shown; empty for none.
  String expression;

  /// How much of [expression] shows, 0–1.
  double expressionWeight;

  /// An animator parameter (0–1) to read [expressionWeight] from; empty
  /// for [expressionWeight].
  String expressionParam;

  /// Weights game code sets, by target name, over everything else: not
  /// saved.
  final Map<String, double> weightsNow = {};
}

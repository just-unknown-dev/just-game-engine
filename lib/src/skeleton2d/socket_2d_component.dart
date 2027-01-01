/// An entity held by a 2-D skeleton's bone.
library;

import '../ecs/ecs.dart';

/// Keeps its entity on a bone of its parent's 2-D skeleton
/// (`Skeleton2DComponent`): a sword in a hand, a hitbox on a club. Its
/// entity's place and turn follow the bone each fixed step, drawn between
/// steps as the skeleton is. The twin of 3-D's `Socket3DComponent`.
class Socket2DComponent extends Component {
  /// On the bone called [bone].
  Socket2DComponent({this.bone = ''});

  /// The bone it follows, by name.
  String bone;
}

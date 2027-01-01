/// The AI library of an engine's context.
library;

import '../ecs/engine_context.dart';
import 'ai_library.dart';

/// The AI side of an [EngineContext].
extension ContextAi on EngineContext {
  /// What this engine's AI characters share.
  AiLibrary get ai => slot(AiLibrary, () => AiLibrary(this));
}

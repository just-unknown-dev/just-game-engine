import 'package:just_graphics_engine/renderer.dart'
    show GpuCostReport, RenderTrace;
import 'package:meta/meta.dart';

import '../../profiling/profiling.dart';

/// The renderer's pieces of a frame, in the engine's profiler.
@internal
final class ProfiledRendering implements RenderTrace {
  /// Told to [profiler].
  ProfiledRendering(this.profiler);

  /// Who records them.
  final FrameProfiler profiler;

  @override
  void begin(String name) => profiler.begin(name);

  @override
  void end() => profiler.end();
}

/// [cost] as a profiler is answered.
@internal
Map<String, Object?> gpuCostJson(GpuCostReport? cost) => cost == null
    ? const {'error': 'No 3-D picture is being drawn'}
    : {
        'width': cost.width,
        'height': cost.height,
        'gpuMs': cost.gpuMs,
        'recordMs': cost.recordMs,
        'submitMs': cost.submitMs,
        'noiseMs': cost.noiseMs,
        'halfPixelsMs': ?cost.halfPixelsMs,
        'parts': [
          for (final part in cost.parts) [part.name, part.ms],
        ],
      };

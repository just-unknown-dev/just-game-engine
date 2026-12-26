import 'dart:math' as math;
import 'dart:typed_data';

import 'profile_frame.dart';

/// A recording of frames: saved, opened again, and compared with another.
final class ProfileCapture {
  /// [frames], recorded as [name].
  ProfileCapture({
    required this.name,
    required this.frames,
    this.about = const {},
  });

  /// Reads what [toJson] made. Throws a [FormatException] for anything
  /// else.
  factory ProfileCapture.fromJson(Map<String, Object?> json) {
    if (json['profile'] != 1) {
      throw const FormatException(
        'Not a recording of the profiler, or one from a newer version',
      );
    }
    try {
      return ProfileCapture(
        name: json['name']! as String,
        about: (json['about'] as Map? ?? const {}).cast<String, String>(),
        frames: framesFromJson(json),
      );
    } on TypeError catch (error) {
      throw FormatException('A damaged recording: $error');
    }
  }

  /// What it was recorded as.
  final String name;

  /// Where and what: `Device`, `Build`, `Graphics`, `Scene`.
  final Map<String, String> about;

  /// The frames, the oldest first.
  final List<ProfileFrame> frames;

  /// This under another [name], or with more [about] it.
  ProfileCapture copyWith({String? name, Map<String, String>? about}) =>
      ProfileCapture(
        name: name ?? this.name,
        frames: frames,
        about: about ?? this.about,
      );

  /// As a file keeps it.
  Map<String, Object?> toJson() => {
    'profile': 1,
    'name': name,
    if (about.isNotEmpty) 'about': about,
    ...framesToJson(frames),
  };

  /// [frames] with the names in them.
  static Map<String, Object?> framesToJson(Iterable<ProfileFrame> frames) {
    final ids = <String, int>{};
    return {
      'frames': [
        for (final f in frames)
          {
            'n': f.number,
            't': f.startUs,
            'ui': ?f.uiMs,
            'raster': ?f.rasterMs,
            if (f.counters.isNotEmpty) 'count': f.counters,
            'spans': [
              for (final (i, s) in f.spans.indexed) ...[
                ids.putIfAbsent(s.name, () => ids.length),
                ...f.packed.sublist(
                  i * ProfileFrame.stride + 1,
                  (i + 1) * ProfileFrame.stride,
                ),
              ],
            ],
          },
      ],
      'names': ids.keys.toList(),
    };
  }

  /// What [framesToJson] made.
  static List<ProfileFrame> framesFromJson(Map<String, Object?> json) {
    final names = (json['names']! as List).cast<String>();
    return [
      for (final f in (json['frames']! as List).cast<Map>())
        ProfileFrame.packed(
          number: f['n'] as int,
          startUs: f['t'] as int,
          names: names,
          packed: Int32List.fromList((f['spans'] as List).cast<int>()),
          uiMs: (f['ui'] as num?)?.toDouble(),
          rasterMs: (f['raster'] as num?)?.toDouble(),
          counters: (f['count'] as Map? ?? const {}).cast<String, int>(),
        ),
    ];
  }

  /// The numbers of [of] over the frames that have one, or null when none
  /// has.
  ProfileStat? stat(double? Function(ProfileFrame frame) of) =>
      ProfileStat.of([for (final f in frames) ?of(f)]);

  /// Milliseconds a frame each piece takes, by name: every span's own
  /// name, the time inside it included, averaged over all frames.
  late final Map<String, double> averages = () {
    final total = <String, double>{};
    for (final frame in frames) {
      // Of one inside another of its name, only the outer counts.
      final open = <ProfileSpan>[];
      for (final span in frame.spans) {
        open.removeWhere((o) => o.depth >= span.depth);
        if (!open.any((o) => o.name == span.name)) {
          total[span.name] = (total[span.name] ?? 0) + span.ms;
        }
        open.add(span);
      }
    }
    return {
      for (final MapEntry(:key, :value) in total.entries)
        key: value / math.max(frames.length, 1),
    };
  }();

  /// How [after] differs from [before], piece by piece: what grew or
  /// shrank most first.
  static List<ProfileDifference> compare(
    ProfileCapture before,
    ProfileCapture after,
  ) => [
    for (final name in {...before.averages.keys, ...after.averages.keys})
      ProfileDifference(
        name,
        before: before.averages[name],
        after: after.averages[name],
      ),
  ]..sort((a, b) => b.ms.abs().compareTo(a.ms.abs()));
}

/// How one number was spread over a recording's frames.
final class ProfileStat {
  const ProfileStat._(this.average, this.median, this.p95, this.worst);

  /// The spread of [values], or null when there are none.
  static ProfileStat? of(List<double> values) {
    if (values.isEmpty) return null;
    final sorted = List.of(values)..sort();
    double at(double share) => sorted[((sorted.length - 1) * share).round()];
    return ProfileStat._(
      values.fold(0.0, (a, b) => a + b) / values.length,
      at(0.5),
      at(0.95),
      sorted.last,
    );
  }

  /// All of them together over how many there are.
  final double average;

  /// Half are less.
  final double median;

  /// Nineteen in twenty are less: what a player feels.
  final double p95;

  /// The greatest.
  final double worst;
}

/// One piece of the work in two recordings ([ProfileCapture.compare]).
final class ProfileDifference {
  /// [name]'s average milliseconds a frame [before] and [after]; null in
  /// the one it did not run in.
  const ProfileDifference(this.name, {this.before, this.after});

  /// The piece.
  final String name;

  /// Milliseconds a frame in each recording.
  final double? before, after;

  /// How much more it takes now; less than nothing for less.
  double get ms => (after ?? 0) - (before ?? 0);

  /// [ms] as a share of [before], or null when it was nothing.
  double? get share => before == null || before! <= 0 ? null : ms / before!;
}

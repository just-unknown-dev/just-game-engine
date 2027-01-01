/// Shows the player what there is to do.
library;

import 'package:flutter/material.dart';

import '../ecs/ecs.dart';
import 'mission.dart';
import 'mission_system.dart';

/// The mission the player is on (`MissionSystem.tracked`): its name, what
/// to do now with how much of it is done, and the time left. Nothing when
/// there is no mission.
///
/// Put it over the game:
///
/// ```dart
/// Positioned(
///   left: 16, top: 16, width: 280,
///   child: MissionTracker(world: engine.world),
/// )
/// ```
class MissionTracker extends StatelessWidget {
  /// Shows [world]'s mission.
  const MissionTracker({
    super.key,
    required this.world,
    this.builder,
    this.translate,
    this.doneText = 'Done',
    this.failedText = 'Failed',
  });

  /// The game's world.
  final World world;

  /// Draws it your way instead.
  final Widget Function(BuildContext context, Mission mission)? builder;

  /// Puts a text of the mission's file into the player's language.
  final String Function(String text)? translate;

  /// What it says when the mission is done.
  final String doneText;

  /// What it says when the mission failed, before why.
  final String failedText;

  @override
  Widget build(BuildContext context) {
    final missions = world.missions;
    if (missions == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: missions.changes,
      builder: (context, _, _) => switch (missions.tracked) {
        null => const SizedBox.shrink(),
        final mission => builder?.call(context, mission) ?? _panel(mission),
      },
    );
  }

  String _say(String text) => translate?.call(text) ?? text;

  Widget _panel(Mission mission) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xB3121820),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: DefaultTextStyle(
        style: const TextStyle(
          color: Color(0xFFE8ECF1),
          fontSize: 14,
          height: 1.35,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (mission.file.title.isNotEmpty)
              Text(
                _say(mission.file.title),
                style: const TextStyle(
                  color: Color(0xFFFFC94A),
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ...switch (mission.status) {
              MissionStatus.active => [
                for (final step in mission.current) _row(step),
              ],
              MissionStatus.done => [Text(doneText)],
              MissionStatus.failed => [
                Text(
                  mission.failedText.isEmpty
                      ? failedText
                      : '$failedText: ${_say(mission.failedText)}',
                  style: const TextStyle(color: Color(0xFFFF7A6B)),
                ),
              ],
            },
          ],
        ),
      ),
    ),
  );

  Widget _row(MissionStep step) {
    final left = step.secondsLeft ?? step.goal?.secondsLeft;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(_say(step.data.text))),
          if (step.needed > 0) ...[
            const SizedBox(width: 10),
            Text('${step.progress}/${step.needed}'),
          ],
          if (left != null) ...[
            const SizedBox(width: 10),
            Text(
              _clock(left.ceil()),
              style: TextStyle(
                color: left < 10 ? const Color(0xFFFF7A6B) : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _clock(int seconds) =>
      '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
}

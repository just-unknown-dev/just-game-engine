import 'dart:math' as math;

/// How often a `GameWidget` runs and draws the game: on every refresh of
/// the display, or evenly on every few ([vsyncs]), chosen by hand or, with
/// [auto], by how the frames keep time.
///
/// A frame that takes a little longer than a refresh is shown for one
/// refresh or for two, as it happens to fall: at 180 Hz, for 5.6 ms and
/// 11.1 ms by turns. Each frame shows the game as it is at that frame's
/// time, yet the eye sees the motion jerk, worst while the view turns.
/// Run on every second refresh, the same machine shows a steady 90 frames
/// a second, each for the same time. Consoles lock to 30 or 60 for this.
///
/// The refreshes in between are skipped whole: the game neither runs nor
/// draws in them, and the view keeps the frame it drew last. Time is told
/// by the frames' own vsync stamps, so the game runs at the same speed
/// either way.
class FramePacing {
  /// Frames every [vsyncs] refreshes (1, the default: every one), or as
  /// many as [auto] finds the frames need, never fewer than
  /// [minFrameRate] a second.
  FramePacing({int vsyncs = 1, this.auto = false, double minFrameRate = 50})
    : _vsyncs = math.max(1, vsyncs),
      _minFrameRate = _positive(minFrameRate, 50);

  /// The refreshes each frame lasts, 1 or more. [auto] sets it.
  int get vsyncs => _vsyncs;
  set vsyncs(int value) => _vsyncs = math.max(1, value);
  int _vsyncs;

  /// Whether [vsyncs] follows how the frames keep time, looked at [window]
  /// frames at a time.
  ///
  /// A frame that runs later than its beat ([shouldRun]) is a frame that
  /// overran: whatever held it up — the game, the drawing, the rest of the
  /// app — it shows. When more than one frame in five has overrun for
  /// [strainWindows] windows in a row, frames get a refresh more; a
  /// moment's load (a level loading) moves nothing. Once frames have kept
  /// the beat for a while and nine in ten took a refresh fewer with
  /// [headroom] to spare ([recordCost]), a refresh fewer is tried for
  /// [trialWindows] windows, and kept unless frames overrun it. A failed
  /// try makes the next wait twice as long, so it never flickers between
  /// two.
  bool auto;

  /// The fewest frames a second [auto] spaces frames to: it never makes a
  /// frame last more refreshes than keep to this, however late the frames.
  /// 50 by default: 60 frames a second at 60, 120 or 180 Hz, 72 at 144 Hz.
  double get minFrameRate => _minFrameRate;
  set minFrameRate(double value) =>
      _minFrameRate = _positive(value, _minFrameRate);
  double _minFrameRate;

  /// Frames [auto] looks at together.
  static const int window = 30;

  /// Late frames in a window that [auto] lets go: more, and the window
  /// strained. One in five: a frame now and then a refresh late shows
  /// less than every frame a refresh longer.
  static const int lateAllowed = window ~/ 5;

  /// Windows in a row that strained before [auto] adds a refresh.
  static const int strainWindows = 2;

  /// Windows in a row that kept the beat before [auto] first tries a
  /// refresh fewer; doubled after each try that fails, up to
  /// [longestWait].
  static const int calmWindows = 2;

  /// The most windows [auto] waits between tries of a refresh fewer.
  static const int longestWait = 64;

  /// Windows a refresh fewer is tried for.
  static const int trialWindows = 2;

  /// How much longer than nine frames in ten took one refresh fewer must
  /// be before [auto] tries it: no try where the frames plainly wouldn't
  /// fit.
  static const double headroom = 1.1;

  /// The refresh period assumed when a display gives none, in microseconds.
  static const double fallbackRefreshMicros = 1e6 / 60;

  int? _lastRun;
  int? _lastCosted;
  final List<int> _costs = [];
  final List<int> _rasters = [];
  int _late = 0;
  int _strain = 0;
  int _calm = 0;
  int _wait = calmWindows;
  // While a refresh fewer is tried: the windows it has kept time so far.
  int? _trial;

  /// Whether the frame stamped [stamp] runs, on a display refreshing every
  /// [refreshMicros] microseconds: when [vsyncs] refreshes have passed
  /// since the last frame that ran. A second view of the engine asking
  /// about the same frame gets the same answer.
  bool shouldRun(Duration stamp, double refreshMicros) {
    final now = stamp.inMicroseconds;
    final last = _lastRun;
    if (now == last) return true;
    if (last != null && now > last) {
      final gap = now - last;
      final refresh = _refresh(refreshMicros);
      // Half a refresh early is on time: stamps come rounded, and a frame
      // that ran late moves the beat with it rather than being made up for.
      if (_vsyncs > 1 && gap < (_vsyncs - 0.5) * refresh) return false;
      // A refresh or more after its beat: the frame before overran.
      if (auto && gap >= (_vsyncs + 0.5) * refresh) _late++;
    }
    _lastRun = now;
    return true;
  }

  /// That the frame stamped [stamp], which ran, took [micros] of the UI
  /// thread's time, on a display refreshing every [refreshMicros]
  /// microseconds; [auto] decides once a [window] of them has come. Only
  /// the first word on a frame counts, whichever of the engine's views
  /// gives it.
  void recordCost(Duration stamp, int micros, double refreshMicros) {
    if (!auto) return;
    if (stamp.inMicroseconds == _lastCosted) return;
    _lastCosted = stamp.inMicroseconds;
    _costs.add(micros);
    if (_costs.length < window) return;
    final refresh = _refresh(refreshMicros);
    final most = math.max(1, (1e6 / _minFrameRate / refresh).floor());
    var cost = _ninthOfTen(_costs);
    if (_rasters.isNotEmpty) cost = math.max(cost, _ninthOfTen(_rasters));
    final late = _late;
    _costs.clear();
    _late = 0;
    if (_vsyncs > most) return _set(most);
    final strained = late > lateAllowed;

    final trial = _trial;
    if (trial != null) {
      if (strained) {
        // It doesn't keep time: back, and a longer wait before the next try.
        _trial = null;
        _wait = math.min(_wait * 2, longestWait);
        return _set(_vsyncs + 1);
      }
      if (trial + 1 < trialWindows) {
        _trial = trial + 1;
      } else {
        _trial = null;
        _wait = calmWindows;
      }
      return;
    }

    if (strained) {
      _calm = 0;
      if (++_strain >= strainWindows && _vsyncs < most) _set(_vsyncs + 1);
      return;
    }
    _strain = 0;
    if (late <= 1 &&
        _vsyncs > 1 &&
        cost * headroom <= (_vsyncs - 1) * refresh) {
      if (++_calm >= _wait) {
        _set(_vsyncs - 1);
        _trial = 0;
      }
    } else {
      _calm = 0;
    }
  }

  /// That a frame took [micros] on the raster thread: [auto] tries a
  /// refresh fewer only where the drawing would fit it too.
  void recordRaster(int micros) {
    if (!auto) return;
    _rasters.add(micros);
    if (_rasters.length > window) _rasters.removeAt(0);
  }

  /// Forgets the frames seen: the next frame runs, and [auto] starts its
  /// count again from [vsyncs] as it is.
  void reset() {
    _lastRun = null;
    _lastCosted = null;
    _costs.clear();
    _rasters.clear();
    _late = 0;
    _strain = 0;
    _calm = 0;
    _wait = calmWindows;
    _trial = null;
  }

  /// [vsyncs] changed by [auto]: the counts start again.
  void _set(int vsyncs) {
    _vsyncs = vsyncs;
    _strain = 0;
    _calm = 0;
  }

  static double _refresh(double micros) =>
      micros.isFinite && micros > 0 ? micros : fallbackRefreshMicros;

  static double _positive(double value, double fallback) =>
      value.isFinite && value > 0 ? value : fallback;

  /// What nine values in ten of [values] are no more than.
  static int _ninthOfTen(List<int> values) {
    final sorted = [...values]..sort();
    return sorted[((sorted.length - 1) * 0.9).round()];
  }
}

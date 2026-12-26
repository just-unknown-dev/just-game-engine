/// Game Widget
///
/// Flutter widget that integrates the game engine with Flutter's rendering pipeline.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui show ImageByteFormat;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kPrimaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyRepeatEvent, KeyUpEvent, LogicalKeyboardKey;
import 'package:just_signals/just_signals.dart';
import '../physics/physics_2d/collider_2d_debugger_system.dart';
import 'engine.dart';
import '../localization/localization_widget.dart';
import '../rendering/frame_pacing.dart';
import 'game_layers.dart';
import 'game_terminal.dart';
import '../localization/localization_context.dart';

/// Main game widget that renders the game
///
/// This widget integrates the game engine with Flutter's widget tree
/// and handles the rendering pipeline.
class GameWidget extends StatefulWidget {
  /// The game engine instance. It may be given before
  /// [Engine.initialize] has finished: the widget starts drawing and
  /// ticking it once it is ready ([Engine.stateListenable]), with no
  /// rebuild needed.
  final Engine engine;

  /// Whether to show FPS counter
  final bool showFPS;

  /// Whether to show the main ECS debugger overlay.
  final bool showDebug;

  /// Whether to show the in-game developer terminal.
  ///
  /// When `true`, pressing the backquote/tilde key (`` ` ``) toggles a text
  /// command console over the game canvas.  While the terminal is open all
  /// keyboard input is routed to it and not forwarded to the game: keys
  /// held as it opens are let go, and only key-ups reach the game.
  ///
  /// Register commands via [Engine.terminal] before calling [GameWidget].
  final bool showTerminal;

  /// Logical keys that [GameWidget] should treat as "not mine" for the
  /// purposes of Flutter key propagation.
  ///
  /// [GameWidget] still unconditionally forwards every key event to
  /// [Engine.input] (so polling-based ECS systems, e.g.
  /// `input.keyboard.isDown`, keep seeing the key) — forwarding for gameplay
  /// and the value returned to Flutter's key system are independent
  /// concerns. For any key in this set, the internal `Focus.onKeyEvent`
  /// returns [KeyEventResult.ignored] instead of [KeyEventResult.handled],
  /// which is the correct signal per Flutter's `Focus` API for "an
  /// ancestor may want this."
  ///
  /// In practice, whether an ancestor `Shortcuts`/`CallbackShortcuts`
  /// widget actually *receives* that bubbled event depends on the
  /// `FocusScope` structure above [GameWidget] — in testing, a
  /// `MaterialApp` → `Navigator` → route → `Scaffold` chain (i.e. the
  /// typical top-level app shape) did not reliably deliver an ignored key
  /// event to an ancestor outside that chain. For a binding that must
  /// fire reliably regardless of the surrounding widget tree (e.g. an
  /// app-level Escape-to-pause shortcut), register a
  /// `HardwareKeyboard.instance.addHandler` callback instead — it runs
  /// independently of the `Focus` tree entirely. This parameter is still
  /// useful for composing with narrower/simpler `Focus` ancestors, and for
  /// correctly not swallowing keys the app has claimed elsewhere.
  ///
  /// While [showTerminal] is `true` and the developer terminal is visible,
  /// terminal capture always takes priority over passthrough, matching the
  /// existing terminal-open key semantics.
  ///
  /// Defaults to `null` (treated as empty) — every key is `handled` as
  /// before, so this is fully backward compatible.
  final Set<LogicalKeyboardKey>? passthroughKeys;

  /// Optional app-level content composed on top of the game canvas.
  ///
  /// Stacked above the canvas and below the FPS counter / developer
  /// terminal, so the engine's own dev tools always stay visible and
  /// interactive regardless of what the host app renders here. Intended
  /// for HUD/menu/pause UI that would otherwise require the host app to
  /// wrap [GameWidget] in its own external `Stack`.
  ///
  /// Pointer handling (tap/drag forwarding to [Engine.input]) is scoped to
  /// the game canvas only, so taps on [overlay] content are not also
  /// forwarded to the game world as pointer events.
  ///
  /// [overlay] content can never hold *keyboard* focus, by design (see
  /// `descendantsAreFocusable` on the internal `Focus` node) — this keeps
  /// [Engine.input]'s polled key state reliable no matter what the host app
  /// taps in `overlay`. A consequence: any focus-driven widget placed here
  /// (a `TextField`, a `Slider` meant to be keyboard-adjustable via Tab +
  /// arrow keys, etc.) will render and remain mouse/touch-interactive, but
  /// will never become focused. Widgets that only need pointer interaction
  /// (buttons, sliders driven by drag) are unaffected.
  ///
  /// Defaults to `null` — nothing is added to the internal `Stack`, no
  /// behavior change.
  final Widget? overlay;

  /// Whether the layers packages registered on [Engine.layers] are drawn
  /// — the in-game interface among them. See [GameLayer].
  ///
  /// Unlike [overlay], layers sit *outside* the internal `Focus` node, so a
  /// text field in one can be typed into and a menu walked with the arrow
  /// keys. While a layer holds focus the game does not see key presses,
  /// which is what typing into a field should do.
  final bool showLayers;

  /// Create a game widget
  const GameWidget({
    super.key,
    required this.engine,
    this.showFPS = true,
    this.showDebug = false,
    this.showTerminal = false,
    this.passthroughKeys,
    this.overlay,
    this.showLayers = true,
  });

  @override
  State<GameWidget> createState() => _GameWidgetState();
}

class _GameWidgetState extends State<GameWidget>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late Ticker _ticker;

  /// Notifier used to trigger CustomPainter repaints without calling setState.
  final _repaintNotifier = _FrameNotifier();

  /// The frame stamp the view was last asked to draw at.
  Duration _drawnAt = Duration.zero;

  /// Times a frame that runs, for the engine's pacing ([FramePacing.auto]).
  final Stopwatch _frameClock = Stopwatch();

  /// Whether the raster thread's timings are read, for the pacing.
  bool _timingsOn = false;

  /// Signal for the HUD overlay (FPS / debug), updated at ~1 Hz cadence.
  /// Reads from [GameLoop.currentFPS] so there is a single source of truth.
  final Signal<int> _fpsSignal = Signal<int>(0);

  /// The ticker time of the last FPS update.
  Duration _lastFpsUpdate = Duration.zero;

  /// The game's own picture, without the layers over it.
  final GlobalKey _picture = GlobalKey();

  final FocusNode _focusNode = FocusNode();
  Collider2DDebuggerSystem? _collider2DDebugger;

  /// This view's half of each registered layer — with the layer it was made
  /// for — by layer id.
  final Map<String, _LayerView> _controllers = {};

  /// The system is short of memory: what nothing uses goes.
  @override
  void didHaveMemoryPressure() {
    if (widget.engine.isInitialized) widget.engine.memory.relieve();
  }

  /// Whether the app going to the background paused the engine — and so
  /// its coming back may resume it. A game the player paused stays paused.
  bool _pausedByLifecycle = false;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    // Create ticker for rendering — only signals the painter, no setState.
    _ticker = createTicker(_onTick);
    _ticker.start();

    // Draw the world (and the debug overlay, if asked) now if the engine is
    // ready, else as soon as it is.
    widget.engine.stateListenable.addListener(_onEngineState);
    _wire();

    // Request focus for keyboard input
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });

    // Layers can be registered after this widget is on screen.
    widget.engine.layers.addListener(_onLayersChanged);
    _syncControllers();

    // Keys and mouse buttons held when the game loses the keyboard would
    // never see their ups: let them go.
    _focusNode.addListener(() {
      if (!_focusNode.hasFocus && !_layerHasFocus) _releaseHeld();
    });
  }

  /// The engine's input lets go of every key and mouse button — while it
  /// has one.
  void _releaseHeld() {
    final engine = widget.engine;
    if (engine.isInitialized) engine.input.releaseHeld();
  }

  /// Hands a pointer event to the engine's input, while it has one.
  void _pointer(PointerEvent event) {
    final engine = widget.engine;
    if (engine.isInitialized) engine.input.handlePointerEvent(event);
  }

  /// Whether this view has wired its engine — the world's drawing hooked
  /// into rendering, the debug overlay applied. Done once the engine is
  /// initialized, which may be after this widget is built.
  bool _wired = false;

  void _onEngineState() {
    if (mounted) _wire();
  }

  /// Wires the engine, once, when it is ready.
  void _wire() {
    final engine = widget.engine;
    if (_wired || !engine.isInitialized) return;
    _wired = true;
    // ECS world rendering runs inside the subsystem pipeline, so both share
    // the same camera transform (unified render pipeline).
    engine.rendering.overlayHooks.addIfAbsent(engine.world.render);
    engine.saves.takePicture = _takePicture;
    _applyDebug();
  }

  void _dropPicture(Engine engine) {
    if (engine.saves.takePicture == _takePicture) {
      engine.saves.takePicture = null;
    }
  }

  /// The next frame, small, as a PNG: what a saved game's slot shows. Null
  /// when none is drawn within a second (the app is in the background).
  Future<Uint8List?> _takePicture() async {
    final drawn = Completer<void>();
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!drawn.isCompleted) drawn.complete();
      })
      ..scheduleFrame();
    final late = Timer(const Duration(seconds: 1), () {
      if (!drawn.isCompleted) drawn.complete();
    });
    await drawn.future;
    late.cancel();
    if (!mounted) return null;
    final box = _picture.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) return null;
    if (kDebugMode && box.debugNeedsPaint) return null;
    final image = await box.toImage(
      pixelRatio: math.min(1, widget.engine.saves.pictureWidth / box.size.width),
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data == null ? null : Uint8List.sublistView(data);
    } finally {
      image.dispose();
    }
  }

  /// Shows the debug overlay on the engine when [GameWidget.showDebug].
  void _applyDebug() {
    if (!widget.engine.isInitialized) return;
    widget.engine.rendering.debugMode = widget.showDebug;
    if (widget.showDebug) {
      _collider2DDebugger = Collider2DDebuggerSystem(
        camera: widget.engine.camera.mainCamera,
      );
      widget.engine.world.addSystem(_collider2DDebugger!);
    }
  }

  /// Takes the debug overlay off [engine] — unless its world is gone with
  /// it.
  void _removeDebug(Engine engine) {
    final debugger = _collider2DDebugger;
    if (debugger == null) return;
    _collider2DDebugger = null;
    if (engine.isInitialized) engine.world.removeSystem(debugger);
  }

  void _disposeControllers() {
    for (final view in _controllers.values) {
      view.controller.dispose();
    }
    _controllers.clear();
  }

  @override
  void didUpdateWidget(GameWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final engineChanged = !identical(oldWidget.engine, widget.engine);
    if (engineChanged) {
      // The listener belongs to the old engine's layers: left there, it
      // would rebuild this view for layers it no longer shows. A disposed
      // engine's layers are gone, and the listener with them.
      if (!oldWidget.engine.isDisposed) {
        oldWidget.engine.layers.removeListener(_onLayersChanged);
        _dropPicture(oldWidget.engine);
      }
      widget.engine.layers.addListener(_onLayersChanged);
      oldWidget.engine.stateListenable.removeListener(_onEngineState);
      widget.engine.stateListenable.addListener(_onEngineState);
      _disposeControllers();
      _syncControllers();
      _pausedByLifecycle = false;
    }
    if (engineChanged || oldWidget.showDebug != widget.showDebug) {
      _removeDebug(oldWidget.engine);
      if (engineChanged &&
          oldWidget.showDebug &&
          oldWidget.engine.isInitialized) {
        oldWidget.engine.rendering.debugMode = false;
      }
      if (engineChanged) {
        _wired = false;
        _wire();
      } else if (_wired) {
        _applyDebug();
      }
    }
  }

  @override
  void dispose() {
    // The engine may have been disposed first — a game closing — and taken
    // its world and layers with it.
    _removeDebug(widget.engine);
    widget.engine.stateListenable.removeListener(_onEngineState);
    if (!widget.engine.isDisposed) {
      _dropPicture(widget.engine);
      widget.engine.layers.removeListener(_onLayersChanged);
    }
    _disposeControllers();
    WidgetsBinding.instance.removeObserver(this);
    if (_timingsOn) SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _ticker.dispose();
    _focusNode.dispose();
    _outerFocus.dispose();
    _repaintNotifier.dispose();
    _fpsSignal.dispose();
    super.dispose();
  }

  // ── App lifecycle: pause the game and its sound when backgrounded ──
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final engine = widget.engine;
    switch (state) {
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        if (engine.isRunning) {
          engine.pause();
          _pausedByLifecycle = true;
        }
        // Music and sounds stop too — also a pause menu's music.
        engine.suspendAudio();
        break;
      case AppLifecycleState.resumed:
        // Only what going to the background paused: resuming whatever was
        // paused un-paused a game the player had paused from its menu.
        if (_pausedByLifecycle) {
          _pausedByLifecycle = false;
          if (engine.isPaused) engine.resume();
        }
        engine.resumeAudio();
        break;
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;
    final engine = widget.engine;
    // Not ready yet, or disposed under this widget: nothing to run or draw.
    if (!engine.isInitialized) return;
    // Drive the game loop from the vsync Ticker, timed by the frame's own
    // timestamp — not this ticker's `elapsed`, which counts from when this
    // view started: every view of the engine passes the same stamp in a
    // frame, and the loop counts the frame once however many tick it.
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    // On every refresh of the display, or evenly on every few
    // (RenderingEngine.pacing): a refresh skipped neither runs nor draws
    // the game, and the view keeps the frame it drew last.
    final pacing = engine.rendering.pacing;
    final refresh = _refreshMicros();
    if (!pacing.shouldRun(now, refresh)) return;
    if (pacing.auto) _timeFrame(pacing, now, refresh);
    // What a system, plugin or layer throws is reported, never let out of
    // here: a ticker whose callback throws schedules no next tick, and the
    // whole view would freeze for good. The view is drawn and the layers
    // ticked whatever the frame's systems threw.
    if (engine.profiler.isRecording) {
      _listenToTimings();
      engine.displayFrame =
          SchedulerBinding.instance.platformDispatcher.frameData.frameNumber;
    }
    _guarded(() => engine.gameLoop.tick(now));
    _guarded(() => _afterTick(engine, now, elapsed));
  }

  /// One refresh of the display the view is on, in microseconds; 60 Hz's
  /// when the display gives no rate.
  double _refreshMicros() {
    final rate = View.maybeOf(context)?.display.refreshRate ?? 0;
    return rate > 0 ? 1e6 / rate : FramePacing.fallbackRefreshMicros;
  }

  /// Tells [pacing] what the frame stamped [now] costs the UI thread, from
  /// here to the end of its drawing, and what frames take to rasterize.
  void _timeFrame(FramePacing pacing, Duration now, double refresh) {
    _listenToTimings();
    _frameClock
      ..reset()
      ..start();
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => pacing.recordCost(now, _frameClock.elapsedMicroseconds, refresh),
      debugLabel: 'GameWidget.pacing',
    );
  }

  void _listenToTimings() {
    if (_timingsOn) return;
    _timingsOn = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void _onTimings(List<FrameTiming> timings) {
    if (!mounted || !widget.engine.isInitialized) return;
    final pacing = widget.engine.rendering.pacing;
    final profiler = widget.engine.profiler;
    for (final timing in timings) {
      pacing.recordRaster(timing.rasterDuration.inMicroseconds);
      if (profiler.isRecording) {
        profiler.timed(
          timing.frameNumber,
          uiMs: timing.buildDuration.inMicroseconds / 1000,
          rasterMs: timing.rasterDuration.inMicroseconds / 1000,
        );
      }
    }
  }

  /// Runs [frameWork], reporting what it throws to the framework.
  static void _guarded(void Function() frameWork) {
    try {
      frameWork();
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'just_game_engine',
          context: ErrorDescription('while running a game frame'),
        ),
      );
    }
  }

  void _afterTick(Engine engine, Duration now, Duration elapsed) {
    // Disposed by a callback of the tick: nothing to draw.
    if (!mounted || !engine.isInitialized) return;
    // Signal the CustomPainter to repaint — no widget rebuild needed — as
    // often as the engine's drawInterval lets it.
    final interval = engine.rendering.drawInterval;
    if (interval == null || now - _drawnAt >= interval || now < _drawnAt) {
      _drawnAt = now;
      _repaintNotifier.notify();
    }
    if (widget.showLayers) {
      final layers = engine.layers;
      for (final entry in _controllers.entries) {
        if (layers.isEnabled(entry.key)) entry.value.controller.onFrame();
      }
    }
    _updateFPS(elapsed);
  }

  /// Makes a controller for each layer that has none, and drops the ones
  /// whose layer is gone — or was replaced by another under the same id,
  /// whose controller would otherwise go on ticking the old one's screens.
  void _syncControllers() {
    final layers = widget.engine.layers.all;
    final live = {for (final layer in layers) layer.id: layer};
    _controllers.removeWhere((id, view) {
      if (identical(live[id], view.layer)) return false;
      view.controller.dispose();
      return true;
    });
    for (final layer in layers) {
      _controllers.putIfAbsent(
        layer.id,
        () => _LayerView(layer, layer.createController(widget.engine)),
      );
    }
  }

  void _onLayersChanged() {
    if (!mounted) return;
    void apply() {
      if (!mounted) return;
      setState(_syncControllers);
    }

    // Registering mid-build (a layer added from a build method) waits for
    // the frame to finish rather than dirtying the tree being built.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => apply());
    } else {
      apply();
    }
  }

  /// Updates the FPS badge about once a second of ticker time.
  void _updateFPS(Duration elapsed) {
    if (elapsed < _lastFpsUpdate) _lastFpsUpdate = elapsed;
    if (elapsed - _lastFpsUpdate >= const Duration(seconds: 1)) {
      _fpsSignal.value = widget.engine.gameLoop.currentFPS;
      _lastFpsUpdate = elapsed;
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (widget.showTerminal) {
      final terminal = widget.engine.terminal;

      // The toggle key is never GameWidget's (or the terminal's own input
      // buffer's) to give away — swallow every event for it (down, repeat,
      // and up) unconditionally, regardless of whether the terminal is
      // currently open or closed. Matching on KeyDownEvent alone would let
      // KeyRepeatEvents from holding the key down spam backticks into the
      // terminal's input right after it opens, and a KeyUpEvent that
      // happens to land while `terminal.isVisible` has just flipped to
      // false (i.e. the press that *closed* it) would otherwise leak
      // through to gameplay's polled key state below.
      if (event.logicalKey == LogicalKeyboardKey.backquote) {
        if (event is KeyDownEvent) {
          terminal.toggle();
          // Keys and buttons held as it opens are the game's no longer: let
          // them go, as when the game loses focus.
          if (terminal.isVisible) _releaseHeld();
        }
        return KeyEventResult.handled;
      }

      // When the terminal is visible, all other key events are consumed
      // by it — terminal capture always takes priority over
      // passthroughKeys. Key-ups still reach the game, so no key it saw
      // go down stays down.
      if (terminal.isVisible) {
        if (event is KeyUpEvent && widget.engine.isInitialized) {
          widget.engine.input.handleKeyEvent(event);
        }
        if (event is KeyDownEvent || event is KeyRepeatEvent) {
          // Try special-key handling first (Enter → submit, Backspace →
          // delete).  Only if the key is not a recognised special key do
          // we fall through to character appending so that Shift/CapsLock
          // are resolved correctly by Flutter's key system.
          final handled = terminal.handleKeyDown(event.logicalKey);
          if (!handled) {
            final char = event.character;
            if (char != null) {
              terminal.appendCharacter(char);
            }
          }
        }
        return KeyEventResult.handled;
      }
    }

    // Normal gameplay path: forward to the engine unconditionally so
    // polling-based systems (`input.keyboard.isDown`) keep seeing every
    // key regardless of what we return to Flutter below.
    if (widget.engine.isInitialized) widget.engine.input.handleKeyEvent(event);

    // Let the host app declare specific keys "not mine" — see
    // passthroughKeys' doc comment for the caveat on when an ancestor
    // actually receives this. Default (null) keeps the pre-existing
    // always-handled behavior exactly.
    if (widget.passthroughKeys?.contains(event.logicalKey) ?? false) {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Whether keyboard focus is somewhere in a layer — a menu button, a text
  /// field.
  bool get _layerHasFocus {
    final focus = FocusManager.instance.primaryFocus;
    return focus != null &&
        !identical(focus, _focusNode) &&
        _outerFocus.hasFocus;
  }

  final FocusNode _outerFocus = FocusNode(
    debugLabel: 'GameWidget.outer',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// Keys that reach here came up from a layer, which did not want them:
  /// the game still hears them, so a player can move while a HUD button has
  /// focus. Keys the game's own node handled never get here. In
  /// a text field only key-ups go through — typing is not playing — so
  /// nothing stays held.
  KeyEventResult _handleBubbledKey(FocusNode node, KeyEvent event) {
    if (_focusNode.hasPrimaryFocus) return KeyEventResult.ignored;
    final typing =
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorStateOfType<EditableTextState>() !=
        null;
    if ((!typing || event is KeyUpEvent) && widget.engine.isInitialized) {
      widget.engine.input.handleKeyEvent(event);
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    // Layers are siblings of the game, not descendants: everything inside
    // the Focus node below is deliberately unfocusable, and a text field
    // that cannot be focused is not a text field. The engine's own dev tools
    // sit above them, so a HUD can never hide them. Keys a layer lets go of
    // bubble to the outer Focus, and on to the game's input.
    // The engine's strings, for the layers and anything else over the game.
    final l10n = widget.engine.context.localization;
    final stack = _stack();
    return Focus(
      focusNode: _outerFocus,
      onKeyEvent: _handleBubbledKey,
      onFocusChange: (focused) {
        if (!focused) _releaseHeld();
      },
      child: l10n == null
          ? stack
          : LocalizationScope(manager: l10n, child: stack),
    );
  }

  Widget _stack() {
    return Stack(
      children: [
        Positioned.fill(child: _game()),
        if (widget.showLayers)
          for (final layer in widget.engine.layers.all)
            if (widget.engine.layers.isEnabled(layer.id))
              if (_controllers[layer.id] case final view?)
                Positioned.fill(
                  key: ValueKey('layer:${layer.id}'),
                  child: Builder(builder: view.controller.build),
                ),
        if (widget.showFPS) _fpsCounter(),
        if (widget.showTerminal) _terminalOverlay(),
      ],
    );
  }

  /// The base the engine's own overlays draw their text on: plain white
  /// monospace, in place of whatever the app has above the GameWidget. With
  /// no `Material` above it (a GameWidget straight under `MaterialApp`),
  /// that is Flutter's fallback, which underlines text twice in yellow.
  static const TextStyle _overlayText = TextStyle(
    color: Colors.white,
    fontSize: 14,
    fontFamily: 'monospace',
    fontWeight: FontWeight.normal,
    fontStyle: FontStyle.normal,
    decoration: TextDecoration.none,
    letterSpacing: 0,
    height: 1.2,
  );

  static Widget _plainText(Widget child) =>
      DefaultTextStyle(style: _overlayText, child: child);

  /// The FPS badge — its own RepaintBoundary, driven by a Signal, so it
  /// rebuilds about once a second and nothing else does.
  Widget _fpsCounter() => Positioned(
    // Clear of a phone's status bar and notch.
    top: 10 + MediaQuery.paddingOf(context).top,
    right: 10 + MediaQuery.paddingOf(context).right,
    child: RepaintBoundary(
      child: SignalBuilder<int>(
        signal: _fpsSignal,
        builder: (_, fps, _) => _plainText(
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              'FPS: $fps',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// The developer terminal. `ListenableBuilder` keeps each keystroke to
  /// this subtree rather than the whole widget.
  Widget _terminalOverlay() => Positioned.fill(
    child: ListenableBuilder(
      listenable: widget.engine.terminal,
      builder: (context, _) {
        if (!widget.engine.terminal.isVisible) return const SizedBox.shrink();
        return _plainText(_TerminalOverlay(terminal: widget.engine.terminal));
      },
    ),
  );

  Widget _game() {
    return Focus(
      focusNode: _focusNode,
      autofocus: true,
      canRequestFocus: true,
      skipTraversal: false,
      // Buttons/interactive widgets placed in `overlay` sit inside this
      // Focus node's subtree (see the overlay slot below). Without this,
      // tapping one would steal keyboard focus from `_focusNode` via
      // Flutter's default tap-to-focus behavior, and nothing hands it
      // back afterwards, leaving `_focusNode` as no longer the primary
      // focus. Descendants stay fully clickable via normal pointer/gesture
      // handling; this only opts them out of taking keyboard focus, so
      // `_focusNode` reliably stays the primary focus for the lifetime of
      // this widget.
      descendantsAreFocusable: false,
      onKeyEvent: _handleKeyEvent,
      child: Stack(
        children: [
          // Main game canvas — pointer/gesture handling is scoped tightly
          // to just this region instead of the whole Stack, so overlay
          // content (below) isn't double-hit by world pointer forwarding.
          Positioned.fill(
            child: GestureDetector(
              onTap: () {
                // Request focus when tapping on the game area
                _focusNode.requestFocus();
              },
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (event) {
                  // Request focus on pointer down as well
                  if (!_focusNode.hasFocus) {
                    _focusNode.requestFocus();
                  }
                  _pointer(event);
                  // A game that looks with the mouse holds it on a click
                  // (`input.lockPointerOnClick`); Escape lets go.
                  if (event.kind == PointerDeviceKind.mouse &&
                      (event.buttons & kPrimaryMouseButton) != 0 &&
                      widget.engine.isInitialized) {
                    widget.engine.input.lockPointerForClick();
                  }
                },
                onPointerUp: _pointer,
                // A touch the system takes away (a notification, a system
                // gesture) ends in a cancel, with no up.
                onPointerCancel: _pointer,
                onPointerMove: _pointer,
                onPointerHover: _pointer,
                onPointerSignal: _pointer,
                child: ValueListenableBuilder<MouseCursor>(
                  valueListenable: widget.engine.cursor,
                  builder: (context, cursor, child) =>
                      MouseRegion(cursor: cursor, child: child),
                  child: RepaintBoundary(
                    key: _picture,
                    child: CustomPaint(
                      painter: _GamePainter(
                        widget.engine,
                        repaint: _repaintNotifier,
                      ),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // App-level overlay slot — sits above the canvas and below the
          // engine's own dev tools (FPS/terminal) so those stay usable
          // regardless of app content.
          if (widget.overlay != null) Positioned.fill(child: widget.overlay!),
        ],
      ),
    );
  }
}

/// A layer's controller in one view, with the layer it was made for.
class _LayerView {
  _LayerView(this.layer, this.controller);
  final GameLayer layer;
  final GameLayerController controller;
}

/// Lightweight [ChangeNotifier] used solely to signal repaints.
class _FrameNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Custom painter that renders the game.
///
/// Accepts a [Listenable] via the `repaint` parameter so
/// Flutter's rendering pipeline triggers `paint()` without
/// the widget tree needing to rebuild.
class _GamePainter extends CustomPainter {
  final Engine engine;

  /// Paints [engine]; the view wires the world's drawing into it.
  _GamePainter(this.engine, {super.repaint});

  @override
  void paint(Canvas canvas, Size size) {
    // Nothing to draw with before the engine is ready, or once it is gone.
    if (!engine.isInitialized) return;
    // Clip to the widget's own pixel bounds so that world-space geometry
    // (e.g. large background rectangles) cannot bleed onto sibling Flutter
    // widgets (headers, panels, overlays) that share the screen canvas.
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, size.height));
    // Single render call — ECS systems are invoked via overlayHooks, in
    // screen space (the world's RenderSystem applies the camera itself).
    engine.rendering.render(canvas, size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GamePainter oldDelegate) {
    // Repaints are driven by the repaint Listenable, not by widget rebuilds.
    return false;
  }
}

// ── Terminal overlay ──────────────────────────────────────────────────────────

/// Renders the in-game developer terminal as a Flutter widget overlay.
///
/// Placed inside the [GameWidget] Stack so it sits above the game canvas
/// and below any Flutter HUD widgets that the host app stacks on top of
/// [GameWidget].
class _TerminalOverlay extends StatelessWidget {
  const _TerminalOverlay({required this.terminal});

  final GameTerminal terminal;

  static const _bg = Color(0xCC000000); // 80 % black
  static const _borderColor = Color(0xFF00FF88); // green tint
  static const _textColor = Color(0xFFCCFFCC);
  static const _promptColor = Color(0xFF00FF88);
  static const _hintColor = Color(0xFF888888);
  static const _textStyle = TextStyle(
    color: _textColor,
    fontSize: 12,
    fontFamily: 'monospace',
    height: 1.5,
  );

  @override
  Widget build(BuildContext context) {
    final history = terminal.history;
    final input = terminal.inputBuffer;

    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        constraints: const BoxConstraints(maxHeight: 300),
        decoration: BoxDecoration(
          color: _bg,
          border: const Border(top: BorderSide(color: _borderColor, width: 1)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Hint bar ───────────────────────────────────────────
            Container(
              color: const Color(0xFF111111),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              child: const Text(
                "DEV TERMINAL  |  Press ` to close  |  'help' lists commands",
                style: TextStyle(
                  color: _hintColor,
                  fontSize: 10,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            // ── Scrollback history ─────────────────────────────────
            Flexible(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                shrinkWrap: true,
                reverse: true,
                itemCount: history.length,
                itemBuilder: (_, i) {
                  // Display in reverse so newest line is at the bottom.
                  final line = history[history.length - 1 - i];
                  return Text(line, style: _textStyle);
                },
              ),
            ),
            // ── Input prompt ───────────────────────────────────────
            Container(
              color: const Color(0xFF0A0A0A),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  const Text(
                    '> ',
                    style: TextStyle(
                      color: _promptColor,
                      fontSize: 12,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '$input█', // block cursor
                      style: _textStyle,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

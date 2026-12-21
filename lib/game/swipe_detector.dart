/// Raw-pointer swipe + tap detection for gameplay input.
///
/// Deliberately independent of Flutter's gesture arena: GameScreen feeds
/// it Listener pointer events directly, so no competing recognizer
/// (Flame canvas, HUD buttons) can eat a swipe. Pure Dart (coordinates
/// and millisecond timestamps in, directions out) so it is unit-testable
/// without a widget tree.
enum SwipeDirection { left, right, up, down }

/// Result of a press ending: nothing, a single tap (jump), or the
/// second tap of a double-tap (activate Boost when the power meter
/// is full). The first tap fires its jump immediately with no delay;
/// the second tap is reported as [doubleTap] instead of a plain tap
/// so the game can spend it on Boost (or jump again if not ready).
enum TapResult { none, tap, doubleTap }

class SwipeDetector {
  SwipeDetector({
    this.threshold = 20,
    this.axisRatio = 1.2,
    this.tapMaxDistance = 12,
    this.tapMaxDurationMs = 300,
    this.doubleTapWindowMs = 350,
    this.doubleTapMaxDistance = 72,
  });

  /// Logical pixels of travel before a swipe fires. Low enough that a
  /// short emulator mouse drag registers, high enough to ignore jitter.
  final double threshold;

  /// The major axis must exceed the minor axis by this factor; ambiguous
  /// diagonals keep waiting instead of guessing a direction.
  final double axisRatio;

  /// A press/release within this distance and [tapMaxDurationMs], with no
  /// swipe fired, counts as a tap (jump fallback).
  final double tapMaxDistance;
  final int tapMaxDurationMs;

  /// Second tap within this time/distance of the first = double-tap.
  final int doubleTapWindowMs;
  final double doubleTapMaxDistance;

  int? _pointerId;
  double _startX = 0;
  double _startY = 0;
  double _downX = 0;
  double _downY = 0;
  int _downMs = 0;
  bool _swipeFired = false;
  int? _lastTapMs;
  double _lastTapX = 0;
  double _lastTapY = 0;

  bool get isTracking => _pointerId != null;

  /// Begin tracking [pointerId]. Returns false if another pointer is
  /// already being tracked (extra fingers/mouse buttons are ignored).
  bool pointerDown(int pointerId, double x, double y, int timeMs) {
    if (_pointerId != null) return false;
    _pointerId = pointerId;
    _startX = _downX = x;
    _startY = _downY = y;
    _downMs = timeMs;
    _swipeFired = false;
    return true;
  }

  /// Feed a move; returns a direction when a swipe fires, else null.
  /// After firing, the start point resets to the current position, so
  /// one long drag can fire several swipes (e.g. left then up).
  SwipeDirection? pointerMove(int pointerId, double x, double y) {
    if (pointerId != _pointerId) return null;
    final dx = x - _startX;
    final dy = y - _startY;
    final adx = dx.abs();
    final ady = dy.abs();
    if (adx < threshold && ady < threshold) return null;
    final SwipeDirection direction;
    if (adx >= ady) {
      if (adx < ady * axisRatio) return null; // ambiguous diagonal
      direction = dx > 0 ? SwipeDirection.right : SwipeDirection.left;
    } else {
      if (ady < adx * axisRatio) return null;
      direction = dy > 0 ? SwipeDirection.down : SwipeDirection.up;
    }
    _swipeFired = true;
    _startX = x;
    _startY = y;
    return direction;
  }

  /// End tracking; returns true if this was a tap (quick, near-still,
  /// and no swipe fired during the press).
  bool pointerUp(int pointerId, double x, double y, int timeMs) =>
      pointerUpResult(pointerId, x, y, timeMs) != TapResult.none;

  /// Like [pointerUp] but distinguishes the second tap of a double-tap.
  TapResult pointerUpResult(int pointerId, double x, double y, int timeMs) {
    if (pointerId != _pointerId) return TapResult.none;
    final dx = x - _downX;
    final dy = y - _downY;
    final isTap =
        !_swipeFired &&
        timeMs - _downMs <= tapMaxDurationMs &&
        dx * dx + dy * dy <= tapMaxDistance * tapMaxDistance;
    _reset();
    if (!isTap) {
      _lastTapMs = null;
      return TapResult.none;
    }
    final lastMs = _lastTapMs;
    if (lastMs != null &&
        timeMs - lastMs <= doubleTapWindowMs &&
        (x - _lastTapX).abs() <= doubleTapMaxDistance &&
        (y - _lastTapY).abs() <= doubleTapMaxDistance) {
      _lastTapMs = null; // consumed: a third tap starts a new pair
      return TapResult.doubleTap;
    }
    _lastTapMs = timeMs;
    _lastTapX = x;
    _lastTapY = y;
    return TapResult.tap;
  }

  void pointerCancel(int pointerId) {
    if (pointerId == _pointerId) _reset();
  }

  void reset() {
    _reset();
    _lastTapMs = null;
  }

  void _reset() {
    _pointerId = null;
    _swipeFired = false;
  }
}

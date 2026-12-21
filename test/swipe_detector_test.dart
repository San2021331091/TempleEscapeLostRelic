import 'package:flutter_test/flutter_test.dart';
import 'package:temple_escape_lost_relic/game/swipe_detector.dart';

void main() {
  group('SwipeDetector', () {
    test('swipe up fires jump direction on a short drag', () {
      final d = SwipeDetector();
      expect(d.pointerDown(1, 200, 400, 0), isTrue);
      expect(d.pointerMove(1, 202, 388), isNull); // below threshold
      expect(d.pointerMove(1, 203, 375), SwipeDirection.up);
    });

    test('swipe down/left/right fire their directions', () {
      final d = SwipeDetector();
      d.pointerDown(1, 200, 200, 0);
      expect(d.pointerMove(1, 200, 228), SwipeDirection.down);
      d.pointerUp(1, 200, 228, 100);

      d.pointerDown(1, 200, 200, 200);
      expect(d.pointerMove(1, 172, 202), SwipeDirection.left);
      d.pointerUp(1, 172, 202, 300);

      d.pointerDown(1, 200, 200, 400);
      expect(d.pointerMove(1, 228, 198), SwipeDirection.right);
    });

    test('ambiguous diagonal waits, then resolves when axis dominates', () {
      final d = SwipeDetector();
      d.pointerDown(1, 200, 400, 0);
      // 24px up, 22px right: past threshold but ratio < 1.2, no guess.
      expect(d.pointerMove(1, 222, 376), isNull);
      // Continuing up makes the vertical axis dominate.
      expect(d.pointerMove(1, 224, 360), SwipeDirection.up);
    });

    test('one long drag fires multiple swipes', () {
      final d = SwipeDetector();
      d.pointerDown(1, 300, 400, 0);
      expect(d.pointerMove(1, 270, 400), SwipeDirection.left);
      // Start point reset after firing: continuing left fires again...
      expect(d.pointerMove(1, 240, 400), SwipeDirection.left);
      // ...and turning upward in the same drag fires jump.
      expect(d.pointerMove(1, 240, 368), SwipeDirection.up);
    });

    test('quick near-still press is a tap; slow or moved press is not', () {
      final d = SwipeDetector();
      d.pointerDown(1, 200, 400, 0);
      expect(d.pointerUp(1, 203, 397, 180), isTrue);

      d.pointerDown(1, 200, 400, 1000);
      expect(d.pointerUp(1, 200, 400, 1600), isFalse); // too slow

      d.pointerDown(1, 200, 400, 2000);
      expect(d.pointerUp(1, 200, 380, 2150), isFalse); // moved too far
    });

    test('no tap after a swipe fired during the same press', () {
      final d = SwipeDetector();
      d.pointerDown(1, 200, 400, 0);
      expect(d.pointerMove(1, 200, 370), SwipeDirection.up);
      expect(d.pointerUp(1, 200, 370, 150), isFalse);
    });

    test('second pointer is ignored while one is tracked', () {
      final d = SwipeDetector();
      expect(d.pointerDown(1, 200, 400, 0), isTrue);
      expect(d.pointerDown(2, 100, 100, 10), isFalse);
      expect(d.pointerMove(2, 100, 60), isNull);
      expect(d.pointerMove(1, 200, 368), SwipeDirection.up);
      expect(d.pointerUp(2, 100, 60, 100), isFalse);
      expect(d.isTracking, isTrue);
    });

    test(
      'double-tap: second quick tap is doubleTap, third starts new pair',
      () {
        final d = SwipeDetector();
        d.pointerDown(1, 200, 400, 0);
        expect(d.pointerUpResult(1, 200, 400, 120), TapResult.tap);
        d.pointerDown(1, 205, 395, 220);
        expect(d.pointerUpResult(1, 205, 395, 330), TapResult.doubleTap);
        // Pair consumed: next tap is a fresh single tap.
        d.pointerDown(1, 200, 400, 450);
        expect(d.pointerUpResult(1, 200, 400, 560), TapResult.tap);
      },
    );

    test('slow second tap is not a double-tap', () {
      final d = SwipeDetector();
      d.pointerDown(1, 200, 400, 0);
      expect(d.pointerUpResult(1, 200, 400, 120), TapResult.tap);
      d.pointerDown(1, 200, 400, 900); // >350ms later
      expect(d.pointerUpResult(1, 200, 400, 1010), TapResult.tap);
    });

    test('cancel clears tracking so the next press starts fresh', () {
      final d = SwipeDetector();
      d.pointerDown(1, 200, 400, 0);
      d.pointerCancel(1);
      expect(d.isTracking, isFalse);
      expect(d.pointerMove(1, 200, 360), isNull);
      d.pointerDown(1, 200, 400, 500);
      expect(d.pointerMove(1, 200, 368), SwipeDirection.up);
    });
  });
}

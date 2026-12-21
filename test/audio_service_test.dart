import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:temple_escape_lost_relic/services/audio_service.dart';

void main() {
  group('MusicGate', () {
    test('plays when enabled and not suspended', () {
      final g = MusicGate();
      expect(g.shouldPlay, isTrue);
      expect(g.needsRestart('playing'), isFalse);
      expect(g.needsRestart('paused'), isTrue);
      expect(g.needsRestart('stopped'), isTrue);
      expect(g.needsRestart('completed'), isTrue);
    });

    test('suspended (pause/lifecycle) never fights the pause', () {
      final g = MusicGate()..suspended = true;
      expect(g.shouldPlay, isFalse);
      expect(g.needsRestart('paused'), isFalse);
      expect(g.needsRestart('stopped'), isFalse);
    });

    test('disabled in settings never restarts', () {
      final g = MusicGate()..enabled = false;
      expect(g.shouldPlay, isFalse);
      expect(g.needsRestart('stopped'), isFalse);
    });

    test('resume only from genuine pause, replay otherwise', () {
      final g = MusicGate();
      expect(g.canResume('paused'), isTrue);
      expect(g.canResume('stopped'), isFalse);
      expect(g.canResume('completed'), isFalse);
      expect(g.canResume('playing'), isFalse);
    });
  });

  test('music asset exists and is a real loop-length track', () {
    final f = File('assets/audio/music.wav');
    expect(f.existsSync(), isTrue);
    // 16 s mono 22050 Hz 16-bit WAV ~= 705 KB; guard against a stub file.
    expect(f.lengthSync(), greaterThan(300000));
    for (final sfx in [
      'jump.wav', 'slide.wav', 'coin.wav', 'gem.wav', 'collision.wav',
      'game_over.wav', 'powerup.wav', 'button.wav', 'turn.wav',
    ]) {
      expect(File('assets/audio/$sfx').existsSync(), isTrue, reason: sfx);
    }
  });
}

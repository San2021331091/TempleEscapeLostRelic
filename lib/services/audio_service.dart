import 'dart:async';

import 'package:flame_audio/flame_audio.dart';

import 'storage_service.dart';

/// Pure decision logic for background music, kept separate so it can be
/// unit-tested without a real audio player.
///
/// Music should be audible whenever it is enabled in settings and not
/// temporarily suspended (game paused / app in background). If the player
/// reports anything other than "playing" in that situation, it must be
/// (re)started — this is what stops the music silently dying mid-run.
class MusicGate {
  bool enabled = true;
  bool suspended = false;

  bool get shouldPlay => enabled && !suspended;

  /// [playerState] is the audioplayers state name: playing/paused/
  /// stopped/completed/disposed.
  bool needsRestart(String playerState) =>
      shouldPlay && playerState != 'playing';

  /// Resume is enough only from a genuine pause; a stopped/completed
  /// player needs a full play() or it stays silent forever.
  bool canResume(String playerState) => playerState == 'paused';
}

/// Music + SFX using procedurally generated WAV tones in assets/audio/
/// (no audio assets were provided with the image pack). Respects the
/// sound/music settings and never stacks two music tracks.
///
/// Robustness notes (music used to stop suddenly during play):
/// * [FlameAudio.bgm.initialize] is called in [init] so the music player
///   uses a mix-with-others audio context. Without it, every SFX player
///   requested audio focus and Android paused the music.
/// * SFX also play with a mix-with-others context and are throttled, so
///   coin spam cannot flood Android with players or steal focus.
/// * A watchdog checks the real player state every 2 s and restarts the
///   music if it stopped/completed/was paused by the system while it
///   should be playing. No stale "is playing" flag is trusted.
/// * Pause/lifecycle only suspend; resume always re-ensures playback
///   (resume from pause, full replay from stopped/completed).
class AudioService {
  AudioService(this._storage);
  final StorageService _storage;
  final MusicGate _gate = MusicGate();
  bool _initialized = false;
  bool _starting = false;
  Timer? _watchdog;
  StreamSubscription<PlayerState>? _stateSub;
  final Map<String, int> _lastSfxMs = {};

  static const _musicFile = 'music.wav';
  static const _musicVolume = 0.5;
  static const _sfx = [
    'jump.wav',
    'slide.wav',
    'coin.wav',
    'gem.wav',
    'collision.wav',
    'game_over.wav',
    'powerup.wav',
    'button.wav',
    'turn.wav',
  ];

  static final _mixContext = AudioContextConfig(
    focus: AudioContextConfigFocus.mixWithOthers,
  ).build();

  AudioPlayer get _player => FlameAudio.bgm.audioPlayer;
  String get _playerState => _player.state.name;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    _gate.enabled = _storage.data.musicOn;
    try {
      // Registers lifecycle handling + mix-with-others audio context so
      // SFX cannot steal audio focus and pause the music.
      await FlameAudio.bgm.initialize(audioContext: _mixContext);
      await FlameAudio.audioCache.loadAll([..._sfx, _musicFile]);
    } catch (_) {
      // Audio is best-effort; the game must run silently rather than crash
      // on devices/browsers that block audio. The watchdog still retries.
    }
    _stateSub ??= _player.onPlayerStateChanged.listen((state) {
      if (_gate.needsRestart(state.name) &&
          (state == PlayerState.completed ||
              state == PlayerState.stopped)) {
        _ensurePlaying();
      }
    });
    _watchdog ??= Timer.periodic(const Duration(seconds: 2), (_) {
      if (_gate.needsRestart(_playerState)) _ensurePlaying();
    });
  }

  /// Start (or re-ensure) looping music. Idempotent: safe to call from
  /// menu, game start, restart, revive, resume — it checks the real
  /// player state instead of trusting a flag.
  Future<void> startMusic() async {
    _gate.enabled = _storage.data.musicOn;
    _gate.suspended = false;
    await init();
    await _ensurePlaying();
  }

  Future<void> _ensurePlaying() async {
    if (!_gate.shouldPlay || _starting) return;
    if (_playerState == 'playing') return;
    _starting = true;
    try {
      if (_gate.canResume(_playerState)) {
        await FlameAudio.bgm.resume();
        // If resume did not actually start playback (player was really
        // stopped), fall through to a full replay below.
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (_playerState == 'playing') return;
      }
      // Full (re)play: sets ReleaseMode.loop, volume, source, resume.
      await FlameAudio.bgm.play(_musicFile, volume: _musicVolume);
    } catch (_) {
      // Watchdog retries in 2 s.
    } finally {
      _starting = false;
    }
  }

  /// Stop music because the user turned it off in settings.
  Future<void> stopMusic() async {
    _gate.enabled = false;
    try {
      await FlameAudio.bgm.stop();
    } catch (_) {}
  }

  /// Temporarily suspend (game paused / app backgrounded). Music resumes
  /// via [resumeMusic]; the watchdog will not fight the suspension.
  Future<void> pauseMusic() async {
    _gate.suspended = true;
    try {
      await FlameAudio.bgm.pause();
    } catch (_) {}
  }

  /// Resume after pause/lifecycle/restart/revive. Always re-ensures real
  /// playback instead of blindly calling resume() on a dead player.
  Future<void> resumeMusic() async {
    _gate.enabled = _storage.data.musicOn;
    _gate.suspended = false;
    await init();
    await _ensurePlaying();
  }

  /// Called when the music toggle changes; works live.
  Future<void> applyMusicSetting() async {
    if (_storage.data.musicOn) {
      await startMusic();
    } else {
      await stopMusic();
    }
  }

  void _play(String file, {double volume = 0.8}) {
    if (!_storage.data.soundOn) return;
    // Throttle repeats (coin lines fire many times a second) so Android
    // is not flooded with simultaneous players.
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _lastSfxMs[file] ?? 0;
    if (now - last < 70) return;
    _lastSfxMs[file] = now;
    try {
      FlameAudio.play(file, volume: volume, audioContext: _mixContext).then(
        (player) {
          // Free the player when done instead of leaking it.
          player.onPlayerComplete.first.then((_) {
            player.dispose();
          }).catchError((_) {});
        },
      ).catchError((_) => null);
    } catch (_) {}
  }

  void jump() => _play('jump.wav', volume: 0.6);
  void slide() => _play('slide.wav', volume: 0.5);
  void coin() => _play('coin.wav', volume: 0.55);
  void gem() => _play('gem.wav', volume: 0.7);
  void collision() => _play('collision.wav', volume: 0.9);
  void gameOver() => _play('game_over.wav', volume: 0.9);
  void powerUp() => _play('powerup.wav', volume: 0.8);
  void button() => _play('button.wav', volume: 0.5);
  void turn() => _play('turn.wav', volume: 0.7);
}

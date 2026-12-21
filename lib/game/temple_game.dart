import 'dart:math';
import 'dart:ui' as ui;

import 'package:flame/game.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../services/audio_service.dart';
import '../services/dynamic_content_service.dart';
import '../services/storage_service.dart';
import 'asset_paths.dart';
import 'models.dart';
import 'systems.dart';

enum RunState { running, paused, dying, gameOver }

/// Snapshot pushed to the Flutter HUD overlay.
class HudState {
  const HudState({
    required this.score,
    required this.distance,
    required this.coins,
    required this.gems,
    required this.environmentName,
    required this.activePowerUps,
    required this.monkeyDistance,
    required this.message,
    required this.turnDirection,
    this.turnIsFork = false,
    this.chaseClose = false,
    this.guardianTelegraph = false,
    this.bonusMeter = 0,
    this.multiplier = 1,
    this.powerMeter = 0,
    this.boostReady = false,
    this.boostActive = false,
    this.sectionName = '',
  });

  final int score;
  final int distance;
  final int coins;
  final int gems;
  final String environmentName;

  /// label -> seconds remaining (0 = until consumed)
  final Map<String, double> activePowerUps;
  final double monkeyDistance;
  final String message;

  /// -1 left, 1 right, 0 none (corner approaching)
  final int turnDirection;

  /// Corner is a fork: either swipe direction turns safely.
  final bool turnIsFork;

  /// Guardian is close behind you; his attack is coming.
  final bool chaseClose;

  /// Guardian is telegraphing his sudden attack: DODGE now.
  final bool guardianTelegraph;

  /// Bonus meter 0..100 and current score multiplier.
  final double bonusMeter;
  final int multiplier;

  /// Power meter 0..100; full = double-tap Boost ready.
  final double powerMeter;
  final bool boostReady;
  final bool boostActive;

  /// Active special section label ('Zipline!', 'Water Slide!',
  /// 'Mine Cart!') or empty.
  final String sectionName;
}

class RunResult {
  const RunResult({
    required this.score,
    required this.distance,
    required this.coins,
    required this.gems,
    required this.obstaclesDodged,
    this.character = 'boy',
    this.environmentReached = 'Jungle Temple',
    this.multiplierMax = 1,
    this.durationSec = 0,
    this.deathReason = 'guardian_attack',
  });
  final int score;
  final int distance;
  final int coins;
  final int gems;
  final int obstaclesDodged;
  final String character;
  final String environmentReached;
  final int multiplierMax;
  final int durationSec;
  final String deathReason;
}

enum _EntityKind { obstacle, collectible, powerUp, hazard }

/// Special-section hazards: water-slide rocks (dodge by lane),
/// mine-cart beams (duck/slide), mine-cart fork (lean L/R).
enum _HazardKind { rock, beam, fork }

class _Entity {
  _Entity.obstacle(this.obstacleType, this.lane, this.z)
    : kind = _EntityKind.obstacle;
  _Entity.collectible(this.collectibleType, this.lane, this.z)
    : kind = _EntityKind.collectible;
  _Entity.powerUp(this.powerUpType, this.lane, this.z)
    : kind = _EntityKind.powerUp;
  _Entity.hazard(this.hazardKind, this.lane, this.z, {this.forkDirection = 0})
    : kind = _EntityKind.hazard;

  final _EntityKind kind;
  ObstacleType? obstacleType;
  CollectibleType? collectibleType;
  PowerUpType? powerUpType;
  _HazardKind? hazardKind;

  /// For fork hazards: required lean direction (-1/1).
  int forkDirection = 0;

  /// Collectible floats at zipline height (rendered raised).
  bool airborne = false;
  double lane;
  double z;
  bool resolved = false;
}

class _Particle {
  _Particle(
    this.x,
    this.y,
    this.vx,
    this.vy,
    this.life,
    this.color,
    this.radius, {
    this.grow = 0,
  });
  double x, y, vx, vy, life;
  final Color color;
  double radius;
  final double grow;
}

/// Decorative trackside prop (pillar / torch / tree) that streams past
/// the camera to sell forward speed. Never collides.
class _Scenery {
  _Scenery(this.side, this.z, this.kind);
  final double side; // -1 left, 1 right
  double z;
  final int kind; // 0 pillar, 1 torch, 2 tree
}

/// Oncoming enemy: front-view stone guardian running toward the player,
/// with the same movement vocabulary (lane switches, jump, attack lunge).
class _Enemy {
  _Enemy(this.brain);
  final EnemyBrain brain;
  bool hasAttacked = false;
  double dustTimer = 0;
}

/// Temple Run 2 style special sections.
enum _Section { none, zipline, waterSlide, mineCart }

/// Pseudo-3D third-person endless runner. Entities live in "track space"
/// (lane -1..1, z metres ahead) and are projected with perspective
/// scaling onto a converging track over a parallax photo backdrop.
/// Subjects use transparent PNG cut-outs of the provided JPGs; forward
/// motion is sold by streaming scenery, track dashes, dust and a
/// procedural run cycle on the player/monkey sprites.
class TempleGame extends FlameGame {
  TempleGame({
    required this.storage,
    required this.audio,
    required this.onGameOver,
  });

  final StorageService storage;
  final AudioService audio;
  final void Function(RunResult result) onGameOver;

  final ValueNotifier<HudState> hud = ValueNotifier(
    const HudState(
      score: 0,
      distance: 0,
      coins: 0,
      gems: 0,
      environmentName: 'Jungle Temple',
      activePowerUps: {},
      monkeyDistance: 3,
      message: '',
      turnDirection: 0,
    ),
  );

  final LaneSystem _lanes = LaneSystem();
  final JumpSlideSystem _jumpSlide = JumpSlideSystem();
  final ScoreSystem _score = ScoreSystem();
  final ChaseSystem _chase = ChaseSystem();
  final ObstacleSpawner _spawner = ObstacleSpawner();
  final Random _random = Random();

  final List<_Entity> _entities = [];
  final List<_Enemy> _enemies = [];
  final List<_Scenery> _scenery = [];
  final List<_Particle> _particles = [];
  final Map<String, ui.Image> _images = {};

  RunState state = RunState.running;
  CharacterDef _character = kCharacters.first;

  /// AI/created character sprites (Workers AI, white-keyed on load),
  /// keyed by action. Cached across runs for the same character batch;
  /// when an AI character is selected these (or a silhouette) are the
  /// ONLY player images rendered — never a local character.
  final Map<String, ui.Image> _aiSprites = {};
  String? _aiSpriteBatchId;
  bool _aiSpritesLoading = false;
  bool get _usingAiCharacter =>
      storage.data.selectedCharacter == 'ai' ||
      storage.data.selectedCharacter.startsWith('ai:');

  AiCharacter? get _selectedAiCharacter {
    final sel = storage.data.selectedCharacter;
    if (sel.startsWith('ai:')) {
      final batch = sel.substring(3);
      for (final c in AiCharacter.decodeList(
        storage.data.createdAiCharactersJson,
      )) {
        if (c.batchId == batch) return c;
      }
      final legacy = AiCharacter.decode(storage.data.aiCharacterJson);
      return legacy?.batchId == batch ? legacy : null;
    }
    return AiCharacter.decode(storage.data.aiCharacterJson);
  }
  double _time = 0;
  double _nextSpawnAt = kFirstSpawnMetres;
  double _stumbleTimer = 0;
  double _fallDipTimer = 0; // fall-to-lower-ledge dip (never death)
  double _fallDipSide = 0;
  double _deathTimer = 0; // counts down the visible death fall

  /// Dust timer for the chasing guardian's feet while he is visible
  /// running on the track behind the player.
  double _guardianDustTimer = 0;
  double _shakeTimer = 0;
  double _flashTimer = 0;
  double _messageTimer = 0;
  String _message = '';
  int _obstaclesDodged = 0;
  double _runElapsed = 0;
  int _multiplierMax = 1;
  bool _revived = false;
  int _extraLives = 0;
  bool _shield = false;
  final Map<PowerUpType, double> _powerTimers = {};

  int _environmentIndex = 0;
  int _speedTier = 0;

  // Real 90-degree corners: next corner distance, its direction
  // (-1/1), fork flag, and the camera-swing visual after turning.
  double _nextCornerAt = kFirstCornerMetres;
  int _cornerDirection = 1;
  bool _cornerIsFork = false;
  double _turnShift = 0;
  double _cornerSwingTimer = 0;
  int _cornerSwingDirection = 0;

  // Broken-path gaps (jump or fall).
  double _nextGapAt = kFirstGapMetres;

  // Special sections (zipline / water slide / mine cart).
  _Section _section = _Section.none;
  _Section _nextSectionType = _Section.zipline;
  double _nextSectionAt = 1150;
  bool _sectionApproach = false; // zipline gate approaching, not grabbed yet
  double _sectionTimer = 0;
  double _sectionSpawnTimer = 0;
  bool _cartForkDone = false;

  // Double-tap Boost surge.
  double _boostTimer = 0;

  // Death fall direction (sideways topple for corner/gap falls).
  double _deathFallSide = 0;
  double _hudTimer = 0;
  double _dustTimer = 0;
  double _runPhase = 0;

  /// Back-view run-frame clock: advances at ~7.4-9.5 frames/s with speed;
  /// floor() parity picks run stride A vs B.
  double _runFramePhase = 0;
  double _nextSceneryAt = 0;
  double _nextEnemyAt = 170;
  int _sceneryKind = 0;

  bool get _boosting => _boostTimer > 0;
  bool get _invincible =>
      _boosting || (_powerTimers[PowerUpType.invincibility] ?? 0) > 0;
  bool get _powerInvincible =>
      (_powerTimers[PowerUpType.invincibility] ?? 0) > 0;
  bool get _magnet => (_powerTimers[PowerUpType.magnet] ?? 0) > 0;
  bool get _doubleCoins => (_powerTimers[PowerUpType.doubleCoins] ?? 0) > 0;
  double get _speedMultiplier {
    var m = (_powerTimers[PowerUpType.speedBoost] ?? 0) > 0 ? 1.5 : 1.0;
    if (_boosting) m *= 1.55;
    if (_section == _Section.zipline && !_sectionApproach) m *= 1.25;
    if (_section == _Section.waterSlide) m *= 1.3;
    if (_section == _Section.mineCart) m *= 1.15;
    return m;
  }

  bool get _inSection => _section != _Section.none && !_sectionApproach;
  double get _cornerZ => _nextCornerAt - _score.distance;
  double get _gapZ => _nextGapAt - _score.distance;

  @override
  Future<void> onLoad() async {
    for (final path in AssetPaths.allGameImages) {
      try {
        _images[path] = await images.load(AssetPaths.flamePath(path));
      } catch (_) {
        // A missing decorative image must not stop the game loading;
        // rendering falls back to coloured shapes.
      }
    }
    // Preload every AI sprite BEFORE the run starts so no frame is
    // missing mid-run (missing frames used to flash the boy).
    await _loadAiSprites();
    startRun();
  }

  Future<void> _loadAiSprites() async {
    if (!_usingAiCharacter || _aiSpritesLoading) return;
    final character = _selectedAiCharacter;
    if (character == null) return;
    if (_aiSpriteBatchId != character.batchId) {
      _aiSprites.clear();
      _aiSpriteBatchId = character.batchId;
    }
    const actions = ['run-a', 'run-b', 'jump', 'slide', 'portrait'];
    if (actions.every(_aiSprites.containsKey)) return;
    _aiSpritesLoading = true;
    try {
      final service = DynamicContentService();
      final loader = AiSpriteLoader();
      // Parallel download + retry only the actions still missing.
      for (var attempt = 0; attempt < 3; attempt++) {
        final missing =
            actions.where((a) => !_aiSprites.containsKey(a)).toList();
        if (missing.isEmpty) break;
        if (attempt > 0) {
          await Future<void>.delayed(Duration(milliseconds: 400 * attempt));
        }
        await Future.wait([
          for (final action in missing)
            () async {
              final url = service.absoluteUrl(character.spritePath(action));
              final image = await loader.load(url);
              // Ignore results if the player switched character since.
              if (image != null &&
                  _aiSpriteBatchId == character.batchId &&
                  _selectedAiCharacter?.batchId == character.batchId) {
                _aiSprites[action] = image;
              }
            }(),
        ]);
      }
    } catch (_) {
      // Offline: silhouette / already-loaded AI sprites only.
    } finally {
      _aiSpritesLoading = false;
    }
  }

  void startRun() {
    // Keep cached AI sprites across runs of the same character; only a
    // different AI batch (or a local character) clears them.
    if (!_usingAiCharacter ||
        _aiSpriteBatchId != _selectedAiCharacter?.batchId) {
      _aiSprites.clear();
      _aiSpriteBatchId = null;
    }
    _character = characterById(storage.data.selectedCharacter);
    _loadAiSprites();
    _lanes.reset();
    _jumpSlide.reset();
    _score.reset();
    _chase.reset();
    _entities.clear();
    _enemies.clear();
    _nextEnemyAt = 170;
    _particles.clear();
    _scenery.clear();
    _sceneryKind = 0;
    for (var z = 8.0; z < 115; z += 13) {
      _scenery.add(_Scenery(-1, z, _sceneryKind++ % 3));
      _scenery.add(_Scenery(1, z + 6.5, _sceneryKind++ % 3));
    }
    _nextSceneryAt = 115;
    _powerTimers.clear();
    _shield = storage.data.purchasedUpgrades.contains('shield_start');
    _extraLives = 0;
    _revived = false;
    _obstaclesDodged = 0;
    _runElapsed = 0;
    _multiplierMax = 1;
    _spawner.reset();
    _nextSpawnAt = kFirstSpawnMetres;
    _nextCornerAt = kFirstCornerMetres;
    _cornerDirection = _random.nextBool() ? -1 : 1;
    // First corner is a fork: either swipe turns, while learning.
    _cornerIsFork = true;
    _turnShift = 0;
    _cornerSwingTimer = 0;
    _nextGapAt = kFirstGapMetres;
    _section = _Section.none;
    _sectionApproach = false;
    _sectionTimer = 0;
    _scheduleNextSection(0);
    _boostTimer = 0;
    _deathFallSide = 0;
    _environmentIndex = 0;
    _speedTier = 0;
    _stumbleTimer = 0;
    _fallDipTimer = 0;
    _fallDipSide = 0;
    _deathTimer = 0;
    _guardianDustTimer = 0;
    // Idol-steal opening: the guardian chases visibly on the track
    // behind the player, then falls back out of sight.
    _chase.startOpening();
    state = RunState.running;
    _showMessage('The guardian is chasing you! Run!', 2.5);
    _pushHud();
  }

  // ---- Input (called from Flutter gestures / keyboard) ----

  void swipeLeft() => _swipeSide(-1);

  void swipeRight() => _swipeSide(1);

  /// Side swipe: at a corner (inside the timing window) it TURNS;
  /// anywhere else it changes lane, exactly like Temple Run. During
  /// a mine-cart fork it leans the cart.
  void _swipeSide(int direction) {
    if (state != RunState.running) return;
    // Mine-cart fork lean takes priority while the fork is close.
    if (_section == _Section.mineCart) {
      final fork = _entities.where(
        (e) =>
            e.kind == _EntityKind.hazard &&
            e.hazardKind == _HazardKind.fork &&
            !e.resolved &&
            e.z <= 42,
      );
      if (fork.isNotEmpty) {
        final f = fork.first;
        f.resolved = true;
        if (direction == f.forkDirection) {
          _score.addBonus(50 * _score.multiplier);
          _showMessage('Good lean! +${50 * _score.multiplier}', 1.3);
          audio.turn();
          _turnShift = direction.toDouble();
        } else {
          _cartCrash('Wrong lean!');
        }
        _pushHud();
        return;
      }
    }
    if (!_inSection && _cornerZ <= 90) {
      final outcome = resolveCornerSwipe(
        swipeDirection: direction,
        cornerDirection: _cornerDirection,
        isFork: _cornerIsFork,
        cornerZ: _cornerZ,
        speed: speedForDistance(_score.distance),
        distanceMetres: _score.distance,
      );
      switch (outcome) {
        case CornerOutcome.turned:
          _makeTurn(direction);
          return;
        case CornerOutcome.wrongWay:
          if (_boosting) {
            _makeTurn(_cornerDirection);
            return;
          }
          _fallStumble(
            'Wrong way! You dropped to a lower ledge!',
            side: direction.toDouble(),
          );
          _scheduleNextCorner();
          return;
        case CornerOutcome.tooEarly:
        case CornerOutcome.missed:
          break; // ordinary lane change below
      }
    }
    if (direction < 0) {
      _lanes.moveLeft();
    } else {
      _lanes.moveRight();
    }
  }

  void _makeTurn(int direction) {
    _cornerSwingTimer = 0.7;
    _cornerSwingDirection = direction;
    _turnShift = direction.toDouble();
    final bonus = 100 * _score.multiplier;
    _score.addBonus(bonus);
    _showMessage(
      _cornerIsFork ? 'Fork taken! +$bonus' : 'Perfect turn! +$bonus',
      1.5,
    );
    audio.turn();
    _burst(_playerScreenPos(), const Color(0xFFFFD54F), 16);
    // The path bends: clear the old straight-ahead spawns near the
    // corner so nothing unfair sits on the new heading.
    _entities.removeWhere((e) => e.z < 40);
    _scheduleNextCorner();
    _pushHud();
  }

  void _scheduleNextCorner() {
    // Corners stay widely spaced through the first environment.
    final base = _score.distance < kEnvironmentLength ? 340.0 : 280.0;
    _nextCornerAt = _score.distance + base + _random.nextDouble() * 150;
    _cornerDirection = _random.nextBool() ? -1 : 1;
    _cornerIsFork = _random.nextDouble() < 0.25;
  }

  void swipeUp() {
    if (state != RunState.running) return;
    // No jumping while zipping / sliding / carting (steer + duck only).
    if (_inSection) return;
    if (_jumpSlide.jump()) audio.jump();
  }

  void swipeDown() {
    if (state != RunState.running) return;
    if (_section == _Section.zipline && !_sectionApproach) return;
    _jumpSlide.slide();
    audio.slide();
  }

  /// Double-tap (or B key): spend a full power meter on Boost —
  /// 5 s invincible speed surge that smashes through obstacles.
  /// Returns true if Boost activated.
  bool tryActivateBoost() {
    if (state != RunState.running || _boosting) return false;
    if (!_score.spendPowerMeter()) return false;
    _boostTimer = 5;
    _showMessage('BOOST!', 1.6);
    audio.powerUp();
    _burst(_playerScreenPos(), const Color(0xFF69F0AE), 26);
    _pushHud();
    return true;
  }

  /// Fall (corner / gap / zipline miss): NEVER death. The player
  /// drops to a lower ledge, speed resets briefly, and the guardian
  /// rushes close and prepares his telegraphed attack — only that
  /// attack hitting can kill.
  void _fallStumble(String message, {double side = 0}) {
    audio.collision();
    _shakeTimer = 0.5;
    _flashTimer = 0.3;
    _stumbleTimer = 0.9;
    _fallDipTimer = 0.7;
    _fallDipSide = side;
    _entities.removeWhere((e) => e.z < 35);
    _enemies.removeWhere((e) => e.brain.z < 35);
    _burst(_playerScreenPos(), const Color(0xFFEF5350), 24);
    _mistake(message: message);
    _pushHud();
  }

  void _cartCrash(String message) {
    audio.collision();
    _shakeTimer = 0.45;
    _flashTimer = 0.25;
    _stumbleTimer = 0.8;
    _burst(_playerScreenPos(), const Color(0xFFEF5350), 20);
    _showMessage(message, 1.5);
    _mistake();
  }

  /// Pick the next special section: water slides live in River Temple,
  /// mine carts in Ancient Interior, ziplines anywhere (from ~1150 m,
  /// then roughly every 850 m). Scans forward for the next slot.
  void _scheduleNextSection(double fromDistance) {
    var candidate = fromDistance + 60;
    for (var i = 0; i < 600; i++) {
      final env = environmentIndexForDistance(candidate, kEnvironments.length);
      final offset = candidate % kEnvironmentLength;
      // River Temple (index 5): water slide slots.
      if (env == 5 && ((offset - 120).abs() < 6 || (offset - 320).abs() < 6)) {
        _nextSectionType = _Section.waterSlide;
        _nextSectionAt = candidate;
        return;
      }
      // Ancient Interior (index 1): mine cart slots.
      if (env == 1 && ((offset - 200).abs() < 6 || (offset - 380).abs() < 6)) {
        _nextSectionType = _Section.mineCart;
        _nextSectionAt = candidate;
        return;
      }
      // Zipline slots from 1150 m, roughly every 850 m.
      if (candidate >= 1150 && (candidate - 1150) % 850 < 10) {
        _nextSectionType = _Section.zipline;
        _nextSectionAt = candidate;
        return;
      }
      candidate += 10;
    }
    _nextSectionType = _Section.zipline;
    _nextSectionAt = candidate;
  }

  String get _sectionLabel => switch (_section) {
    _Section.zipline => 'Zipline!',
    _Section.waterSlide => 'Water Slide!',
    _Section.mineCart => 'Mine Cart!',
    _Section.none => '',
  };

  void _beginSectionApproach() {
    _section = _nextSectionType;
    if (_section == _Section.zipline) {
      // Gate approaches: player must jump to grab the rope.
      _sectionApproach = true;
      _showMessage('Zipline ahead — JUMP to grab!', 2.2);
      audio.turn();
    } else {
      _startSection();
    }
  }

  void _startSection() {
    _sectionApproach = false;
    _sectionTimer = _section == _Section.zipline ? 4 : 6;
    _sectionSpawnTimer = 0.4;
    _cartForkDone = false;
    // Fair section: clear nearby obstacles/enemies, pause their spawns.
    _entities.removeWhere((e) => e.z < 45);
    _enemies.clear();
    // The guardian cannot ride sections: he vanishes during them.
    // A pending attack is paused, not cancelled — it resumes after.
    if (_chase.attackPhase == GuardianAttackPhase.none) {
      _chase.fallBack();
    }
    _showMessage(_sectionLabel, 2);
    audio.powerUp();
    _pushHud();
  }

  void _endSection() {
    _section = _Section.none;
    _entities.removeWhere((e) => e.kind == _EntityKind.hazard);
    _sectionApproach = false;
    _showMessage('Back on the path!', 1.4);
    // Resume normal spawning fairly, ahead of the player.
    if (_nextSpawnAt < _score.distance + 45) {
      _nextSpawnAt = _score.distance + 45;
    }
    if (_cornerZ < 130) _scheduleNextCorner();
    if (_gapZ < 130) _nextGapAt = _score.distance + 190;
    if (_nextEnemyAt < _score.distance + 60) {
      _nextEnemyAt = _score.distance + 60;
    }
    _scheduleNextSection(_score.distance + 120);
    _pushHud();
  }

  bool get canRevive => state == RunState.gameOver && !_revived;

  /// Revive once per run (coin cost handled by the Flutter layer).
  void revive() {
    if (!canRevive) return;
    _revived = true;
    _chase.fallBack();
    _deathFallSide = 0;
    _section = _Section.none;
    _sectionApproach = false;
    _entities.removeWhere((e) => e.z < 30);
    _enemies.removeWhere((e) => e.brain.z < 35);
    if (_cornerZ < 120) _scheduleNextCorner();
    if (_gapZ < 120) _nextGapAt = _score.distance + 200;
    _scheduleNextSection(_score.distance + 150);
    _powerTimers[PowerUpType.invincibility] = 3;
    state = RunState.running;
    _showMessage('Revived! Keep running!', 2);
    _pushHud();
  }

  void setPaused(bool paused) {
    if (state == RunState.dying || state == RunState.gameOver) return;
    if (state == RunState.gameOver) return;
    state = paused ? RunState.paused : RunState.running;
  }

  // ---- Simulation ----

  @override
  void update(double dt) {
    if (state == RunState.running) {
      _runElapsed += dt;
      if (_score.multiplier > _multiplierMax) {
        _multiplierMax = _score.multiplier;
      }
    }
    super.update(dt);
    if (state == RunState.dying) {
      // Visible death fall, then the game-over screen.
      dt = min(dt, 0.05);
      _time += dt;
      _deathTimer -= dt;
      for (final p in _particles) {
        p.x += p.vx * dt;
        p.y += p.vy * dt;
        p.radius += p.grow * dt;
        p.life -= dt;
      }
      _particles.removeWhere((p) => p.life <= 0);
      if (_shakeTimer > 0) _shakeTimer -= dt;
      if (_flashTimer > 0) _flashTimer -= dt;
      // Keep the guardian's killing lunge animating over the fall.
      _chase.updateVisual(
        dt,
        playerLane: _lanes.visualLane,
        playerHeight: 0,
        playerSliding: false,
      );
      if (_messageTimer > 0) _messageTimer -= dt;
      _hudTimer -= dt;
      if (_hudTimer <= 0) {
        _hudTimer = 0.1;
        _pushHud();
      }
      if (_deathTimer <= 0) _gameOver();
      return;
    }
    if (state != RunState.running) return;
    dt = min(dt, 0.05);
    _time += dt;

    final difficulty = difficultyForDistance(_score.distance);
    var speed = speedForDistance(_score.distance) * _speedMultiplier;
    if (_stumbleTimer > 0) {
      _stumbleTimer -= dt;
      speed *= 0.45;
    }
    _runPhase += dt * speed * 0.62;
    _runFramePhase += dt * min(9.5, 6.0 + speed * 0.1);
    final travelled = speed * dt;
    _score.addDistance(travelled);
    _lanes.update(dt);
    _jumpSlide.update(dt);
    if (_fallDipTimer > 0) _fallDipTimer -= dt;
    _updateGuardianAttack(dt);
    if (state != RunState.running) return;
    // Guardian runs on the track behind the player, mirroring lane
    // changes / jumps / slides with a lag; Boost shakes him off and
    // sections hide him (see ChaseSystem.updateVisual).
    _chase.updateVisual(
      dt,
      playerLane: _lanes.visualLane,
      playerHeight: _jumpSlide.height,
      playerSliding: _jumpSlide.isSliding && !_jumpSlide.isAirborne,
      boosting: _boosting,
      inSection: _inSection,
    );
    _guardianDustTimer -= dt;
    if (_guardianDustTimer <= 0 &&
        _chase.isVisible &&
        _chase.jumpHeight < 0.1 &&
        size.x > 0) {
      _guardianDustTimer = 0.07;
      final feet = _guardianGroundPos();
      _particles.add(
        _Particle(
          feet.dx + (_random.nextDouble() - 0.5) * size.x * 0.10,
          feet.dy - 4,
          (_random.nextDouble() - 0.5) * 30,
          -18 - _random.nextDouble() * 26,
          0.4,
          const Color(0x99D7CCC8),
          3.5 + _random.nextDouble() * 3.5,
        ),
      );
    }
    if (_boostTimer > 0) _boostTimer -= dt;
    if (_cornerSwingTimer > 0) _cornerSwingTimer -= dt;

    // Power-up timers
    for (final key in _powerTimers.keys.toList()) {
      _powerTimers[key] = _powerTimers[key]! - dt;
      if (_powerTimers[key]! <= 0) _powerTimers.remove(key);
    }

    // Environment cycling
    final envIndex = environmentIndexForDistance(
      _score.distance,
      kEnvironments.length,
    );
    if (envIndex != _environmentIndex) {
      _environmentIndex = envIndex;
      final tier = speedTierForDistance(_score.distance);
      if (tier > _speedTier) {
        _speedTier = tier;
        _showMessage('Speed up! ${kEnvironments[envIndex].name}', 2.2);
      } else {
        _showMessage(kEnvironments[envIndex].name, 2.2);
      }
    }

    // Real corners: missed corner = run off the edge and fall.
    if (!_inSection && _cornerZ <= 0) {
      if (_boosting) {
        _makeTurn(_cornerDirection); // Boost turns for you
      } else {
        _scheduleNextCorner();
        _fallStumble(
          'Missed the turn! You dropped to a lower ledge!',
          side: _cornerDirection.toDouble(),
        );
        if (state != RunState.running) return;
      }
    }
    _turnShift *= pow(0.18, dt).toDouble();

    // Broken-path gaps: jump (or Boost) clears, otherwise fall.
    if (!_inSection && _gapZ <= 0) {
      final cleared = clearsGap(
        jumpHeight: _jumpSlide.height,
        boosting: _boosting,
      );
      // Gaps stay sparse early; normal spacing after 500 m.
      _nextGapAt =
          _score.distance +
          (_score.distance < kEnvironmentLength ? 320 : 260) +
          _random.nextDouble() * 140;
      if (cleared) {
        _obstaclesDodged++;
        _score.addBonus(25 * _score.multiplier);
        _showMessage('Cleared the gap! +${25 * _score.multiplier}', 1.3);
      } else {
        _fallStumble('You fell to a lower ledge!');
        if (state != RunState.running) return;
      }
    }

    // Special sections: approach trigger, zipline grab, active play.
    if (_section == _Section.none && _score.distance >= _nextSectionAt - 80) {
      // Keep sections away from corners/gaps: delay if too close.
      if ((_nextCornerAt - _nextSectionAt).abs() < 90 ||
          (_nextGapAt - _nextSectionAt).abs() < 90) {
        _nextSectionAt += 110;
      } else {
        _beginSectionApproach();
      }
    }
    if (_section == _Section.zipline && _sectionApproach) {
      if (_score.distance >= _nextSectionAt) {
        if (grabsZipline(jumpHeight: _jumpSlide.height, boosting: _boosting)) {
          _startSection();
        } else {
          _section = _Section.none;
          _sectionApproach = false;
          _scheduleNextSection(_score.distance + 150);
          _fallStumble('Missed the rope! You dropped to a lower ledge!');
          if (state != RunState.running) return;
        }
      }
    } else if (_inSection) {
      _sectionTimer -= dt;
      _sectionSpawnTimer -= dt;
      if (_sectionSpawnTimer <= 0) {
        _spawnSectionContent();
      }
      if (_section == _Section.waterSlide && _random.nextDouble() < 0.5) {
        // Water spray at the player's sides.
        final pos = _playerScreenPos();
        _particles.add(
          _Particle(
            pos.dx + (_random.nextBool() ? -1 : 1) * size.x * 0.16,
            pos.dy - 6,
            (_random.nextDouble() - 0.5) * 60,
            -30 - _random.nextDouble() * 50,
            0.4,
            const Color(0xAA81D4FA),
            4 + _random.nextDouble() * 5,
            grow: 16,
          ),
        );
      }
      if (_sectionTimer <= 0) _endSection();
    }

    // Spawning (paused inside special sections; obstacle-free near
    // corners, gaps and the zipline gate so approaches stay fair)
    while (!_inSection && _nextSpawnAt < _score.distance + 110) {
      final row = _spawner.nextRow(difficulty);
      final z = _nextSpawnAt - _score.distance;
      final nearFeature =
          (_nextSpawnAt - _nextCornerAt).abs() < 34 ||
          (_nextSpawnAt - _nextGapAt).abs() < 34 ||
          (_section == _Section.zipline &&
              (_nextSpawnAt - _nextSectionAt).abs() < 40);
      if (!nearFeature) {
        row.obstacles.forEach((lane, type) {
          _entities.add(_Entity.obstacle(type, lane.toDouble(), z));
        });
      }
      row.collectibles.forEach((lane, type) {
        _entities.add(_Entity.collectible(type, lane.toDouble(), z));
      });
      if (row.powerUp != null) {
        _entities.add(
          _Entity.powerUp(row.powerUp, row.powerUpLane.toDouble(), z + 4),
        );
      }
      // Occasional coin trail in a random lane between rows.
      if (_random.nextDouble() < 0.45) {
        final lane = (_random.nextInt(3) - 1).toDouble();
        for (var i = 0; i < 5; i++) {
          _entities.add(
            _Entity.collectible(
              CollectibleType.goldCoin,
              lane,
              z + 6 + i * 3.0,
            ),
          );
        }
      }
      _nextSpawnAt += _spawner.spacingFor(difficulty, speed);
    }

    // Entities
    for (final e in _entities) {
      var closing = travelled;
      if (e.kind == _EntityKind.obstacle &&
          (e.obstacleType?.rollsTowardPlayer ?? false)) {
        closing += 6 * dt; // rolls toward the player
      }
      if (_magnet && e.kind == _EntityKind.collectible && e.z < 20 && e.z > 0) {
        e.lane += (_lanes.lane - e.lane) * min(1.0, dt * 6);
        closing += 10 * dt;
      }
      e.z -= closing;
      if (!e.resolved && e.z <= 0.7) {
        e.resolved = true;
        _resolveEntity(e);
        if (state != RunState.running) return;
      }
    }
    _entities.removeWhere((e) => e.z < -4);

    // Oncoming enemies: only in specific scenes (Ancient Interior and
    // Night Temple), capped, never completing a 3-lane block with an
    // obstacle row near their spawn point.
    if (!enemiesAllowedAtSpawn(_nextEnemyAt)) {
      _nextEnemyAt = nextEnemySpawnPoint(_nextEnemyAt);
    }
    while (!_inSection &&
        !_sectionApproach &&
        _cornerZ > 50 &&
        _score.distance >= _nextEnemyAt) {
      final blocked = <int>{
        for (final e in _entities)
          if (e.kind == _EntityKind.obstacle && (e.z - 80).abs() < 14)
            e.lane.round(),
      };
      final lane = pickEnemyLane(
        blockedLanes: blocked,
        playerLane: _lanes.lane,
        random: _random,
      );
      if (lane == null || _enemies.length >= maxConcurrentEnemies(difficulty)) {
        _nextEnemyAt += 25; // retry a little later, stay fair
        break;
      }
      _enemies.add(
        _Enemy(
          EnemyBrain(
            lane: lane,
            z: 80, // appears at the top of the track, then charges down
            runSpeed: 7 + difficulty * 5 + _random.nextDouble() * 2,
            switchesLeft: difficulty > 0.3 ? 2 : 1,
            willJump: _random.nextDouble() < 0.35,
          ),
        ),
      );
      _showMessage('Guardian ahead!', 1.4);
      _nextEnemyAt +=
          enemySpawnIntervalMetres(difficulty) *
          (0.85 + _random.nextDouble() * 0.4);
    }
    for (final enemy in _enemies) {
      final brain = enemy.brain;
      brain.update(
        dt,
        playerLane: _lanes.lane,
        closingSpeed: speed + (brain.staggered ? 0 : brain.runSpeed),
      );
      // Dust kicked up as it charges toward the camera.
      enemy.dustTimer -= dt;
      if (enemy.dustTimer <= 0 &&
          brain.z < 50 &&
          brain.z > 0 &&
          !brain.airborne) {
        enemy.dustTimer = 0.09;
        final pos = _project(brain.lanes.visualLane, brain.z);
        final t = _perspective(brain.z);
        _particles.add(
          _Particle(
            pos.dx + (_random.nextDouble() - 0.5) * size.x * 0.10 * t,
            pos.dy - 2,
            (_random.nextDouble() - 0.5) * 24,
            30 + _random.nextDouble() * 30,
            0.45,
            const Color(0x77D7CCC8),
            4 + _random.nextDouble() * 6 * t,
            grow: 20,
          ),
        );
      }
      // Attack lunge when close and roughly in the player's lane.
      if (!brain.resolved &&
          !enemy.hasAttacked &&
          brain.z <= 7 &&
          brain.z > 0 &&
          (brain.lanes.visualLane - _lanes.visualLane).abs() < 0.65) {
        enemy.hasAttacked = true;
        brain.startAttack();
        audio.turn();
        final pos = _project(brain.lanes.visualLane, max(0.0, brain.z));
        _burst(
          Offset(pos.dx, pos.dy - size.y * 0.16),
          const Color(0xFFFF8A65),
          12,
        );
      }
      if (!brain.resolved && brain.z <= 0.7) {
        brain.resolved = true;
        _resolveEnemy(enemy);
        if (state != RunState.running) return;
      }
    }
    _enemies.removeWhere((e) => e.brain.z < -5);

    // Oncoming enemies appear at the top of the track in their scenes
    // and charge down toward the player. The chasing guardian is a
    // separate on-track runner behind the player (see _renderGuardian),
    // visible at run start and while CLOSE after a mistake.

    // Trackside scenery streams toward the camera and recycles.
    for (final prop in _scenery) {
      prop.z -= travelled;
    }
    _scenery.removeWhere((prop) => prop.z < -6);
    while (_nextSceneryAt < _score.distance + 115) {
      final z = _nextSceneryAt - _score.distance;
      _scenery.add(_Scenery(-1, z, _sceneryKind++ % 3));
      _scenery.add(_Scenery(1, z + 6.5, _sceneryKind++ % 3));
      _nextSceneryAt += 13;
    }

    // Particles + running dust
    _dustTimer -= dt;
    if (_dustTimer <= 0 && !_jumpSlide.isAirborne) {
      _dustTimer = 0.055;
      final p = _playerScreenPos();
      final foot = sin(_runPhase) >= 0 ? 1.0 : -1.0;
      for (var i = 0; i < 2; i++) {
        _particles.add(
          _Particle(
            p.dx + foot * size.x * 0.045 + (_random.nextDouble() - 0.5) * 18,
            p.dy - 4,
            foot * (18 + _random.nextDouble() * 26),
            55 + _random.nextDouble() * 45, // trails toward the camera
            0.55,
            const Color(0x88D7CCC8),
            6 + _random.nextDouble() * 7,
            grow: 26,
          ),
        );
      }
    }
    for (final p in _particles) {
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.radius += p.grow * dt;
      p.life -= dt;
    }
    _particles.removeWhere((p) => p.life <= 0);

    if (_shakeTimer > 0) _shakeTimer -= dt;
    if (_flashTimer > 0) _flashTimer -= dt;
    if (_messageTimer > 0) {
      _messageTimer -= dt;
      if (_messageTimer <= 0) _message = '';
    }

    _hudTimer -= dt;
    if (_hudTimer <= 0) {
      _hudTimer = 0.1;
      _pushHud();
    }
  }

  /// Coins/hazards inside special sections. Guaranteed survivable:
  /// one rock at a time, beams are duckable, fork is telegraphed.
  void _spawnSectionContent() {
    switch (_section) {
      case _Section.zipline:
        _sectionSpawnTimer = 0.55;
        final lane = (_random.nextInt(3) - 1).toDouble();
        for (var i = 0; i < 3; i++) {
          _entities.add(
            _Entity.collectible(CollectibleType.goldCoin, lane, 70 + i * 4.0)
              ..airborne = true,
          );
        }
      case _Section.waterSlide:
        _sectionSpawnTimer = 1.15;
        final rockLane = (_random.nextInt(3) - 1).toDouble();
        _entities.add(_Entity.hazard(_HazardKind.rock, rockLane, 78));
        final coinLane = rockLane == 0 ? 1.0 : 0.0;
        for (var i = 0; i < 3; i++) {
          _entities.add(
            _Entity.collectible(
              CollectibleType.goldCoin,
              coinLane,
              72 + i * 4.0,
            ),
          );
        }
      case _Section.mineCart:
        if (!_cartForkDone && _sectionTimer < 3.2) {
          _cartForkDone = true;
          _sectionSpawnTimer = 1.6;
          final dir = _random.nextBool() ? -1 : 1;
          _entities.add(
            _Entity.hazard(_HazardKind.fork, 0, 55, forkDirection: dir),
          );
          _showMessage(dir < 0 ? 'Fork! Lean LEFT!' : 'Fork! Lean RIGHT!', 1.8);
          audio.turn();
        } else {
          _sectionSpawnTimer = 1.7;
          _entities.add(_Entity.hazard(_HazardKind.beam, 0, 78));
          final coinLane = (_random.nextInt(3) - 1).toDouble();
          _entities.add(
            _Entity.collectible(CollectibleType.goldCoin, coinLane, 70),
          );
        }
      case _Section.none:
        break;
    }
  }

  void _resolveEntity(_Entity e) {
    final sameLane = (e.lane - _lanes.lane).abs() < 0.5;
    switch (e.kind) {
      case _EntityKind.obstacle:
        if (!sameLane) {
          _obstaclesDodged++;
          return;
        }
        final type = e.obstacleType!;
        final avoided = switch (type.avoid) {
          AvoidAction.jump => _jumpSlide.clearsJumpObstacle,
          AvoidAction.slide => _jumpSlide.isSliding && !_jumpSlide.isAirborne,
          AvoidAction.laneChange => false,
        };
        if (avoided) {
          _obstaclesDodged++;
          _score.addBonus(5);
          return;
        }
        if (_invincible) {
          _obstaclesDodged++;
          _score.addBonus(25);
          _burst(_playerScreenPos(), const Color(0xFFFFD54F), 18);
          _showMessage('Smashed through! +25', 1.2);
          return;
        }
        if (_shield) {
          _shield = false;
          _showMessage('Shield saved you!', 1.6);
          audio.powerUp();
          _burst(_playerScreenPos(), const Color(0xFF4FC3F7), 18);
          return;
        }
        audio.collision();
        _shakeTimer = 0.45;
        _flashTimer = 0.25;
        _stumbleTimer = 0.8;
        _burst(_playerScreenPos(), const Color(0xFFEF5350), 22);
        _mistake();
      case _EntityKind.collectible:
        if (!sameLane && !_magnet) return;
        final type = e.collectibleType!;
        final bonusBefore = _score.bonusScore;
        final boostReadyBefore = _score.boostReady;
        _score.collect(type, doubleCoins: _doubleCoins);
        if (_score.bonusScore != bonusBefore) {
          _showMessage(
            'Bonus! +${_score.lastBonusPayout}  Multiplier x${_score.multiplier}',
            1.8,
          );
          audio.powerUp();
        } else if (_score.boostReady && !boostReadyBefore && !_boosting) {
          _showMessage('Power full — DOUBLE-TAP: BOOST!', 1.6);
        }
        if (type.isGem || type == CollectibleType.idol) {
          audio.gem();
        } else {
          audio.coin();
        }
        _burst(_playerScreenPos(), const Color(0xFFFFECB3), 10);
      case _EntityKind.powerUp:
        if (!sameLane) return;
        _activatePowerUp(e.powerUpType!);
      case _EntityKind.hazard:
        switch (e.hazardKind!) {
          case _HazardKind.rock:
            if (!sameLane) {
              _obstaclesDodged++;
              _score.addBonus(10);
              return;
            }
            if (_invincible) {
              _score.addBonus(25);
              _burst(_playerScreenPos(), const Color(0xFF81D4FA), 18);
              _showMessage('Smashed the rock! +25', 1.2);
              return;
            }
            if (_shield) {
              _shield = false;
              _showMessage('Shield saved you!', 1.6);
              audio.powerUp();
              return;
            }
            _cartCrash('Hit a rock!');
          case _HazardKind.beam:
            if (_jumpSlide.isSliding || _invincible) {
              _obstaclesDodged++;
              _score.addBonus(10);
              return;
            }
            if (_shield) {
              _shield = false;
              _showMessage('Shield saved you!', 1.6);
              audio.powerUp();
              return;
            }
            _cartCrash('Beam! Duck with swipe down!');
          case _HazardKind.fork:
            // Reached the fork without leaning: crash (stumble).
            _cartCrash('Missed the fork lean!');
        }
    }
  }

  void _resolveEnemy(_Enemy enemy) {
    final brain = enemy.brain;
    final outcome = resolveEnemyEncounter(
      sameLane: (brain.lanes.visualLane - _lanes.visualLane).abs() < 0.55,
      clearsJump: _jumpSlide.clearsJumpObstacle,
      shieldOrInvincible: _shield || _invincible,
    );
    switch (outcome) {
      case EnemyOutcome.dodged:
        _obstaclesDodged++;
        _score.addBonus(10);
        _showMessage('Dodged! +10', 1.1);
      case EnemyOutcome.jumpedOver:
        _obstaclesDodged++;
        _score.addBonus(25);
        _showMessage('Jumped the guardian! +25', 1.4);
        _burst(_playerScreenPos(), const Color(0xFFFFD54F), 14);
      case EnemyOutcome.knockedBack:
        if (_shield && !_invincible) _shield = false;
        brain.stagger();
        _obstaclesDodged++;
        _score.addBonus(50);
        _showMessage('Knocked it back! +50', 1.5);
        audio.powerUp();
        _burst(_playerScreenPos(), const Color(0xFF4FC3F7), 20);
      case EnemyOutcome.hit:
        // Oncoming-enemy hit only STUMBLES (never kills): it brings
        // the main guardian close for his telegraphed attack.
        brain.stagger();
        audio.collision();
        _shakeTimer = 0.5;
        _flashTimer = 0.3;
        _stumbleTimer = 0.8;
        _burst(_playerScreenPos(), const Color(0xFFEF5350), 24);
        _mistake(message: 'Hit! The guardian is coming!');
    }
    _pushHud();
  }

  void _activatePowerUp(PowerUpType type) {
    audio.powerUp();
    _burst(_playerScreenPos(), const Color(0xFFA5D6A7), 16);
    switch (type) {
      case PowerUpType.shield:
        _shield = true;
      case PowerUpType.extraLife:
        _extraLives++;
      case PowerUpType.magnet:
        final bonus = storage.data.purchasedUpgrades.contains('magnet_plus')
            ? 1.5
            : 1.0;
        _powerTimers[type] = type.durationSeconds * bonus;
      default:
        _powerTimers[type] = type.durationSeconds;
    }
    _showMessage('${type.label}!', 1.6);
    _pushHud();
  }

  /// Any stumble: guardian suddenly rushes in close behind the
  /// player. Stumbling NEVER kills — only his telegraphed attack
  /// hitting (see [_updateGuardianAttack]) can kill.
  void _mistake({String? message}) {
    audio.collision();
    _chase.onMistake(distanceMetres: _score.distance);
    _shakeTimer = max(_shakeTimer, 0.25);
    if (size.x > 0) {
      _burst(_guardianGroundPos(), const Color(0xFFFFCC80), 14);
    }
    _showMessage(message ?? 'The guardian is closer!', 1.6);
    _pushHud();
  }

  void _updateGuardianAttack(double dt) {
    final event = _chase.updateAttack(
      dt,
      playerLane: _lanes.lane,
      playerHeight: _jumpSlide.height,
      shieldOrInvincible: _shield || _powerInvincible,
      boosting: _boosting,
      inSection: _inSection,
    );
    switch (event) {
      case GuardianAttackEvent.none:
        break;
      case GuardianAttackEvent.telegraphStarted:
        _showMessage('Guardian attacks! DODGE!', _chase.telegraphDuration);
        audio.turn();
        _shakeTimer = max(_shakeTimer, 0.2);
        if (size.x > 0) {
          _burst(_guardianGroundPos(), const Color(0xFFEF5350), 18);
        }
        _pushHud();
      case GuardianAttackEvent.dodged:
        final bonus = 50 * _score.multiplier;
        _score.addBonus(bonus);
        _showMessage('You dodged the guardian! +$bonus', 1.8);
        audio.powerUp();
        _burst(_playerScreenPos(), const Color(0xFF69F0AE), 20);
        _pushHud();
      case GuardianAttackEvent.blocked:
        if (_shield && !_powerInvincible && !_boosting) _shield = false;
        final bonus = 50 * _score.multiplier;
        _score.addBonus(bonus);
        _showMessage('Guardian blocked! +$bonus', 1.8);
        audio.powerUp();
        _burst(_playerScreenPos(), const Color(0xFF4FC3F7), 22);
        _pushHud();
      case GuardianAttackEvent.hit:
        // The ONLY death in the game: guardian claw attack hits.
        audio.collision();
        _shakeTimer = 0.6;
        _flashTimer = 0.35;
        _burst(_playerScreenPos(), const Color(0xFFEF5350), 30);
        if (_extraLives > 0) {
          _extraLives--;
          _chase.fallBack();
          _powerTimers[PowerUpType.invincibility] = 3;
          _stumbleTimer = 0.8;
          _showMessage('Extra life! The guardian falls back!', 2);
          _pushHud();
        } else {
          _die('The guardian killed you!');
        }
    }
  }

  /// Death — only from the guardian's attack hitting. Visible fall
  /// for ~1.1s, then game over.
  void _die(String message, {double fallSide = 0}) {
    if (state != RunState.running) return;
    state = RunState.dying;
    _deathTimer = 1.1;
    _deathFallSide = fallSide;
    _showMessage(message, 1.1);
    _pushHud();
  }

  void _gameOver() {
    state = RunState.gameOver;
    audio.gameOver();
    _pushHud();
    onGameOver(
      RunResult(
        score: _score.total,
        distance: _score.distance.floor(),
        coins: _score.coins,
        gems: _score.gems,
        obstaclesDodged: _obstaclesDodged,
        character: _character.id,
        environmentReached: kEnvironments[_environmentIndex].name,
        multiplierMax: _multiplierMax,
        durationSec: _runElapsed.round(),
      ),
    );
  }

  void _showMessage(String message, double seconds) {
    _message = message;
    _messageTimer = seconds;
  }

  void _burst(Offset center, Color color, int count) {
    for (var i = 0; i < count; i++) {
      final angle = _random.nextDouble() * pi * 2;
      final speed = 40 + _random.nextDouble() * 140;
      _particles.add(
        _Particle(
          center.dx,
          center.dy - 40,
          cos(angle) * speed,
          sin(angle) * speed - 40,
          0.45 + _random.nextDouble() * 0.3,
          color,
          3 + _random.nextDouble() * 4,
        ),
      );
    }
  }

  void _pushHud() {
    final active = <String, double>{
      for (final e in _powerTimers.entries) e.key.label: e.value,
      if (_shield) 'Shield': 0,
      if (_extraLives > 0) 'Extra Life x$_extraLives': 0,
    };
    hud.value = HudState(
      score: _score.total,
      distance: _score.distance.floor(),
      coins: _score.coins,
      gems: _score.gems,
      environmentName: kEnvironments[_environmentIndex].name,
      activePowerUps: active,
      monkeyDistance: _chase.distance,
      message: _message,
      turnDirection: (!_inSection && _cornerZ <= 75) ? _cornerDirection : 0,
      turnIsFork: _cornerIsFork,
      chaseClose: _chase.isClose,
      guardianTelegraph: _chase.isTelegraphing || _chase.isAttacking,
      bonusMeter: _score.bonusMeter,
      multiplier: _score.multiplier,
      powerMeter: _score.powerMeter,
      boostReady: _score.boostReady,
      boostActive: _boosting,
      sectionName: _inSection ? _sectionLabel : '',
    );
  }

  // ---- Rendering ----

  double get _horizonY => size.y * 0.32;
  // Whole chase sits UP-screen: player feet at 0.67, the BIG
  // guardian behind him with feet at 0.76-0.87, so the bottom
  // ~13% of the screen is clear track/message area and the
  // guardian is never at the bottom edge, never beside or
  // ahead of the man.
  double get _playerGroundY => size.y * 0.67;
  double get _laneWidth => size.x * 0.30;

  /// Perspective factor: 1 at the player, ->0 at the horizon.
  // Negative z (behind the player, toward the camera) extrapolates
  // past the player so the track continues under the guardian.
  double _perspective(double z) => 1 / (1 + max(-10.0, z) * 0.055);

  Offset _project(double lane, double z) {
    final t = _perspective(z);
    // Path visibly bends toward the corner direction as it approaches:
    // far track (small t) shifts sideways, near track stays put.
    var bend = 0.0;
    if (!_inSection && _cornerZ < 95 && _cornerZ > -5) {
      final approach = ((95 - _cornerZ) / 95).clamp(0.0, 1.0).toDouble();
      bend = _cornerDirection * approach * (1 - t) * (1 - t);
    }
    final x =
        size.x / 2 +
        (lane - _lanes.visualLane * 0.25 + bend * 2.4) * _laneWidth * t +
        _turnShift * size.x * 0.12 * (1 - t);
    final y = _horizonY + (_playerGroundY - _horizonY) * t;
    return Offset(x, y);
  }

  Offset _playerScreenPos() {
    final x = size.x / 2 + _lanes.visualLane * _laneWidth * 0.75;
    return Offset(x, _playerGroundY);
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    if (size.x == 0) return;
    canvas.save();
    if (_shakeTimer > 0) {
      final s = _shakeTimer * 18;
      canvas.translate(
        (_random.nextDouble() - 0.5) * s,
        (_random.nextDouble() - 0.5) * s,
      );
    }
    _renderBackground(canvas);
    _renderTrack(canvas);
    _renderGap(canvas);
    _renderCornerGate(canvas);
    _renderZiplineGate(canvas);
    _renderScenery(canvas);

    final sorted = [..._entities]..sort((a, b) => b.z.compareTo(a.z));
    final sortedEnemies = [..._enemies]
      ..sort((a, b) => b.brain.z.compareTo(a.brain.z));
    var ei = 0;
    for (final e in sorted) {
      while (ei < sortedEnemies.length && sortedEnemies[ei].brain.z >= e.z) {
        _renderEnemy(canvas, sortedEnemies[ei++]);
      }
      if (e.z < -2 || e.z > 110) continue;
      _renderEntity(canvas, e);
    }
    while (ei < sortedEnemies.length) {
      _renderEnemy(canvas, sortedEnemies[ei++]);
    }
    _renderGuardian(canvas);
    _renderPlayer(canvas);

    for (final p in _particles) {
      canvas.drawCircle(
        Offset(p.x, p.y),
        p.radius,
        Paint()
          ..color = p.color.withValues(
            alpha: (p.life * 1.6).clamp(0.0, 1.0).toDouble(),
          ),
      );
    }
    _renderSpeedLines(canvas, strong: _speedMultiplier > 1 || _boosting);
    canvas.restore();

    if (_flashTimer > 0) {
      canvas.drawRect(
        Offset.zero & Size(size.x, size.y),
        Paint()..color = const Color(0xFFEF5350).withValues(alpha: _flashTimer),
      );
    }
  }

  void _renderBackground(Canvas canvas) {
    final env = kEnvironments[_environmentIndex];
    final rect = Offset.zero & Size(size.x, size.y);
    final image = _images[env.backgroundImage];
    if (image != null) {
      // Cover-fit with parallax from lane position and turn shift.
      final swing = _cornerSwingTimer > 0
          ? sin((0.7 - _cornerSwingTimer) / 0.7 * pi) *
                _cornerSwingDirection *
                90
          : 0.0;
      final parallax = -_lanes.visualLane * 26 + _turnShift * 60 + swing;
      // Slow breathing zoom + vertical drift so the world visibly moves
      // even though the runner stays near the bottom of the screen.
      final zoom = 1.07 + sin(_time * 0.35) * 0.025 + (_boosting ? 0.06 : 0);
      final driftY = sin(_score.distance * 0.045) * size.y * 0.012;
      final dst = Rect.fromLTWH(
        parallax - size.x * (zoom - 1) / 2,
        driftY - size.y * (zoom - 1) / 2,
        size.x * zoom,
        size.y * zoom,
      );
      _drawImageCover(canvas, image, dst);
    } else {
      canvas.drawRect(rect, Paint()..color = const Color(0xFF2E4A2E));
    }
    // Atmosphere: darken toward the track so gameplay stays readable.
    final gradient = ui.Gradient.linear(
      Offset(0, size.y * 0.25),
      Offset(0, size.y),
      [const Color(0x00000000), const Color(0x99000000)],
    );
    canvas.drawRect(rect, Paint()..shader = gradient);
  }

  void _renderTrack(Canvas canvas) {
    final env = kEnvironments[_environmentIndex];
    final topLeft = _project(-1.7, 110);
    final topRight = _project(1.7, 110);
    final bottomLeft = _project(-1.7, -10);
    final bottomRight = _project(1.7, -10);
    final track = Path()
      ..moveTo(topLeft.dx, topLeft.dy)
      ..lineTo(topRight.dx, topRight.dy)
      ..lineTo(bottomRight.dx, bottomRight.dy)
      ..lineTo(bottomLeft.dx, bottomLeft.dy)
      ..close();
    canvas.drawPath(track, Paint()..color = Color(env.trackColor));
    if (_section == _Section.waterSlide) {
      // Water channel over the track.
      canvas.drawPath(track, Paint()..color = const Color(0xAA1E88C7));
      final foam = Paint()
        ..color = const Color(0x88E1F5FE)
        ..strokeWidth = 2;
      final foamOffset = _score.distance % 7;
      for (var i = 0; i < 17; i++) {
        final z = i * 7.0 - foamOffset - 7;
        if (z < -7) continue;
        canvas.drawLine(_project(-1.5, z), _project(1.5, z), foam);
      }
    }
    if (_section == _Section.mineCart) {
      // Twin rails + sleepers.
      final rail = Paint()
        ..color = const Color(0xFFB0BEC5)
        ..strokeWidth = 3.5;
      for (final lane in [-0.55, 0.55]) {
        canvas.drawLine(_project(lane, 110), _project(lane, -10), rail);
      }
      final sleeper = Paint()
        ..color = const Color(0xFF4E342E)
        ..strokeWidth = 4;
      final sleeperOffset = _score.distance % 5;
      for (var i = 0; i < 24; i++) {
        final z = i * 5.0 - sleeperOffset - 10;
        if (z < -10) continue;
        canvas.drawLine(_project(-0.85, z), _project(0.85, z), sleeper);
      }
    }

    // Moving stone rungs give the sense of forward speed.
    final rungPaint = Paint()
      ..color = const Color(0x55000000)
      ..strokeWidth = 3;
    final offset = _score.distance % 4;
    for (var i = 0; i < 30; i++) {
      final z = i * 4.0 - offset - 8;
      if (z < -8) continue;
      final l = _project(-1.7, z);
      final r = _project(1.7, z);
      rungPaint.strokeWidth = 1 + _perspective(z) * 4;
      canvas.drawLine(l, r, rungPaint);
      // Bright dashes racing down the lane dividers + edge stones.
      final t = _perspective(z);
      for (final lane in [-0.5, 0.5]) {
        final c = _project(lane, z);
        canvas.drawOval(
          Rect.fromCenter(
            center: c,
            width: size.x * 0.018 * t + 1,
            height: size.y * 0.05 * t + 1,
          ),
          Paint()..color = const Color(0xCCFFE082),
        );
      }
      for (final lane in [-1.7, 1.7]) {
        final c = _project(lane, z);
        canvas.drawCircle(
          c,
          size.x * 0.016 * t + 1,
          Paint()..color = const Color(0xAA8D6E63),
        );
      }
    }
    // Lane dividers + glowing edges.
    final divider = Paint()
      ..color = const Color(0x88FFE082)
      ..strokeWidth = 2.5;
    for (final lane in [-0.5, 0.5]) {
      canvas.drawLine(_project(lane, 110), _project(lane, -10), divider);
    }
    final edge = Paint()
      ..color = Color(env.accentColor)
      ..strokeWidth = 5;
    canvas.drawLine(_project(-1.7, 110), _project(-1.7, -10), edge);
    canvas.drawLine(_project(1.7, 110), _project(1.7, -10), edge);
  }

  /// Broken-path gap: dark chasm strip across the whole track with
  /// jagged broken edges. Jump it or fall.
  void _renderGap(Canvas canvas) {
    if (_inSection) return;
    final z = _gapZ;
    if (z < -12 || z > 110) return;
    final nearL = _project(-1.85, max(0.0, z));
    final nearR = _project(1.85, max(0.0, z));
    final farL = _project(-1.85, z + 11);
    final farR = _project(1.85, z + 11);
    final chasm = Path()
      ..moveTo(nearL.dx, nearL.dy)
      ..lineTo(nearR.dx, nearR.dy)
      ..lineTo(farR.dx, farR.dy)
      ..lineTo(farL.dx, farL.dy)
      ..close();
    canvas.drawPath(chasm, Paint()..color = const Color(0xFF0D0A08));
    // Jagged broken edges + warning glow on the near lip.
    final edgePaint = Paint()
      ..color = const Color(0xFFFFB300)
      ..strokeWidth = max(1.5, 5 * _perspective(max(0.0, z)));
    canvas.drawLine(nearL, nearR, edgePaint);
    final rockPaint = Paint()..color = const Color(0xFF6E5F4B);
    for (var i = 0; i <= 8; i++) {
      final fx = nearL.dx + (nearR.dx - nearL.dx) * i / 8;
      final fy = nearL.dy + (i.isEven ? -3 : 3) * _perspective(max(0.0, z));
      canvas.drawCircle(
        Offset(fx, fy),
        max(1.5, size.x * 0.02 * _perspective(max(0.0, z))),
        rockPaint,
      );
    }
  }

  /// Corner gate: arch posts at the bend + big chevron arrow in the
  /// turn direction (both ways for a fork).
  void _renderCornerGate(Canvas canvas) {
    if (_inSection) return;
    final z = _cornerZ;
    if (z < -2 || z > 95) return;
    final t = _perspective(max(0.0, z));
    final left = _project(-1.9, max(0.0, z));
    final right = _project(1.9, max(0.0, z));
    final postH = size.y * 0.34 * t;
    final postW = max(2.0, size.x * 0.05 * t);
    final postPaint = Paint()..color = const Color(0xFF8A7A63);
    final capPaint = Paint()..color = const Color(0xFF6E5F4B);
    for (final base in [left, right]) {
      canvas.drawRect(
        Rect.fromLTWH(base.dx - postW / 2, base.dy - postH, postW, postH),
        postPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(
          base.dx - postW * 0.8,
          base.dy - postH,
          postW * 1.6,
          postH * 0.10,
        ),
        capPaint,
      );
    }
    // Lintel between posts.
    canvas.drawRect(
      Rect.fromLTRB(
        left.dx,
        left.dy - postH,
        right.dx,
        left.dy - postH + postH * 0.10,
      ),
      capPaint,
    );
    // Chevron arrow(s) over the gate, pulsing as it nears.
    final cx = (left.dx + right.dx) / 2;
    final cy = left.dy - postH - size.y * 0.07 * t;
    final pulse = 0.8 + sin(_time * 6) * 0.2;
    final arrowPaint = Paint()
      ..color = const Color(0xFFFFD54F).withValues(alpha: pulse)
      ..style = PaintingStyle.stroke
      ..strokeWidth = max(2.0, size.x * 0.022 * t)
      ..strokeCap = StrokeCap.round;
    final dirs = _cornerIsFork ? const [-1, 1] : [_cornerDirection];
    for (final dir in dirs) {
      for (var i = 0; i < 2; i++) {
        final ax = cx + dir * (size.x * 0.05 * t + i * size.x * 0.07 * t);
        final ay = cy;
        final w = size.x * 0.045 * t;
        final h = size.y * 0.045 * t;
        final chevron = Path()
          ..moveTo(ax - dir * w, ay - h)
          ..lineTo(ax + dir * w, ay)
          ..lineTo(ax - dir * w, ay + h);
        canvas.drawPath(chevron, arrowPaint);
      }
    }
  }

  /// Zipline: gate posts + rope over a chasm while approaching; while
  /// zipping, the rope runs from the player's hands to the horizon.
  void _renderZiplineGate(Canvas canvas) {
    if (_section == _Section.zipline && !_sectionApproach) {
      final ground = _playerScreenPos();
      final hand = Offset(ground.dx, ground.dy - size.y * 0.46);
      final horizon = Offset(size.x / 2, _horizonY - size.y * 0.06);
      final rope = Paint()
        ..color = const Color(0xFFD7CCC8)
        ..strokeWidth = 3;
      canvas.drawLine(hand, horizon, rope);
      canvas.drawLine(
        Offset(hand.dx - size.x * 0.10, hand.dy + size.y * 0.02),
        horizon,
        Paint()
          ..color = const Color(0x66D7CCC8)
          ..strokeWidth = 2,
      );
      // Chasm darkness below the rope.
      canvas.drawRect(
        Rect.fromLTWH(0, _horizonY + size.y * 0.10, size.x, size.y * 0.30),
        Paint()..color = const Color(0x550D0A08),
      );
      return;
    }
    if (_section != _Section.zipline || !_sectionApproach) return;
    final z = _nextSectionAt - _score.distance;
    if (z < 0 || z > 95) return;
    final t = _perspective(z);
    final left = _project(-1.9, z);
    final right = _project(1.9, z);
    final postH = size.y * 0.42 * t;
    final postW = max(2.0, size.x * 0.05 * t);
    final postPaint = Paint()..color = const Color(0xFF5D4037);
    for (final base in [left, right]) {
      canvas.drawRect(
        Rect.fromLTWH(base.dx - postW / 2, base.dy - postH, postW, postH),
        postPaint,
      );
    }
    final topY = left.dy - postH;
    canvas.drawLine(
      Offset(left.dx, topY),
      Offset(right.dx, topY),
      Paint()
        ..color = const Color(0xFFD7CCC8)
        ..strokeWidth = max(1.5, 4 * t),
    );
    // Rope sagging into the distance + chasm strip beyond the gate.
    final mid = Offset((left.dx + right.dx) / 2, topY);
    canvas.drawLine(
      mid,
      Offset(size.x / 2, _horizonY - size.y * 0.04),
      Paint()
        ..color = const Color(0xFFD7CCC8)
        ..strokeWidth = max(1.5, 3 * t),
    );
    final chasmNearL = _project(-1.85, z);
    final chasmNearR = _project(1.85, z);
    final chasmFarL = _project(-1.85, z + 26);
    final chasmFarR = _project(1.85, z + 26);
    final chasm = Path()
      ..moveTo(chasmNearL.dx, chasmNearL.dy)
      ..lineTo(chasmNearR.dx, chasmNearR.dy)
      ..lineTo(chasmFarR.dx, chasmFarR.dy)
      ..lineTo(chasmFarL.dx, chasmFarL.dy)
      ..close();
    canvas.drawPath(chasm, Paint()..color = const Color(0xFF0D0A08));
  }

  void _renderEntity(Canvas canvas, _Entity e) {
    final pos = _project(e.lane, e.z);
    final t = _perspective(e.z);
    switch (e.kind) {
      case _EntityKind.obstacle:
        final type = e.obstacleType!;
        // (width, height, lift above ground) as screen fractions at t=1.
        // Overhead obstacles are lifted so sliding under reads clearly.
        final (wf, hf, lift) = switch (type) {
          ObstacleType.log => (0.40, 0.15, 0.0),
          ObstacleType.spikes => (0.38, 0.19, 0.0),
          ObstacleType.fire => (0.38, 0.19, 0.0),
          ObstacleType.brokenBridge => (0.44, 0.15, 0.0),
          ObstacleType.lowBranch => (0.46, 0.20, 0.15),
          ObstacleType.swingingBlade => (0.42, 0.28, 0.10),
          ObstacleType.dartTrap => (0.34, 0.28, 0.0),
          ObstacleType.stoneWall => (0.34, 0.32, 0.0),
          ObstacleType.boulder => (0.30, 0.23, 0.0),
          ObstacleType.spikeBall => (0.30, 0.23, 0.0),
          ObstacleType.fallingRocks => (0.30, 0.28, 0.04),
        };
        final w = size.x * wf * t;
        final h = size.y * hf * t;
        final bottom = pos.dy - size.y * lift * t;
        final rect = Rect.fromLTWH(pos.dx - w / 2, bottom - h, w, h);
        // Avoid-action hint as a soft glow ellipse on the ground:
        // amber = jump, blue = slide, red = change lane.
        final hint = switch (type.avoid) {
          AvoidAction.jump => const Color(0xFFFFB300),
          AvoidAction.slide => const Color(0xFF29B6F6),
          AvoidAction.laneChange => const Color(0xFFEF5350),
        };
        final pulse = 0.75 + sin(_time * 5 + e.z) * 0.25;
        canvas.drawOval(
          Rect.fromCenter(center: pos, width: w * 1.12, height: w * 0.30),
          Paint()..color = hint.withValues(alpha: 0.30 * pulse),
        );
        canvas.drawOval(
          Rect.fromCenter(center: pos, width: w * 0.8, height: w * 0.20),
          Paint()..color = hint.withValues(alpha: 0.38 * pulse),
        );
        _shadow(canvas, pos, w * 0.40);
        canvas.save();
        if (type == ObstacleType.swingingBlade) {
          // Pendulum swing around the top mount.
          canvas.translate(rect.center.dx, rect.top);
          canvas.rotate(sin(_time * 2.4 + e.z * 0.1) * 0.30);
          canvas.translate(-rect.center.dx, -rect.top);
        } else if (type.rollsTowardPlayer) {
          canvas.translate(rect.center.dx, rect.center.dy);
          canvas.rotate(-e.z * 0.45);
          canvas.translate(-rect.center.dx, -rect.center.dy);
        }
        _drawImageContain(
          canvas,
          _images[type.image],
          rect,
          fallback: const Color(0xFF795548),
        );
        canvas.restore();
      case _EntityKind.collectible:
        final type = e.collectibleType!;
        final bob = sin(_time * 4 + e.z) * 6 * t;
        final r = size.x * 0.085 * t;
        final lift = e.airborne ? size.y * 0.20 * t : 0.0;
        final center = Offset(pos.dx, pos.dy - r * 1.6 + bob - lift);
        canvas.drawCircle(
          center,
          r * 1.25,
          Paint()..color = const Color(0x44FFD54F),
        );
        _drawImageContain(
          canvas,
          _images[type.image],
          Rect.fromCircle(center: center, radius: r * 1.15),
          fallback: const Color(0xFFFFD54F),
        );
      case _EntityKind.powerUp:
        final type = e.powerUpType!;
        final pulse = 1 + sin(_time * 5) * 0.08;
        final w = size.x * 0.20 * t * pulse;
        final rect = Rect.fromCenter(
          center: Offset(pos.dx, pos.dy - w * 0.8),
          width: w,
          height: w,
        );
        canvas.drawCircle(
          rect.center,
          w * 0.78,
          Paint()..color = const Color(0x5533FF99),
        );
        canvas.drawCircle(
          rect.center,
          w * 0.62,
          Paint()
            ..color = const Color(0xAA69F0AE)
            ..style = PaintingStyle.stroke
            ..strokeWidth = max(1.5, 3.5 * t),
        );
        _drawImageContain(
          canvas,
          _images[type.image],
          rect,
          fallback: const Color(0xFF26A69A),
        );
      case _EntityKind.hazard:
        _renderHazard(canvas, e, pos, t);
    }
  }

  void _renderHazard(Canvas canvas, _Entity e, Offset pos, double t) {
    switch (e.hazardKind!) {
      case _HazardKind.rock:
        final w = size.x * 0.34 * t;
        final h = size.y * 0.20 * t;
        canvas.drawOval(
          Rect.fromCenter(center: pos, width: w * 1.05, height: w * 0.26),
          Paint()..color = const Color(0x55EF5350),
        );
        _shadow(canvas, pos, w * 0.42);
        final rock = Path()
          ..moveTo(pos.dx - w / 2, pos.dy)
          ..lineTo(pos.dx - w * 0.28, pos.dy - h)
          ..lineTo(pos.dx + w * 0.10, pos.dy - h * 1.12)
          ..lineTo(pos.dx + w / 2, pos.dy - h * 0.45)
          ..lineTo(pos.dx + w * 0.34, pos.dy)
          ..close();
        canvas.drawPath(rock, Paint()..color = const Color(0xFF78909C));
        canvas.drawPath(
          rock,
          Paint()
            ..color = const Color(0xFF455A64)
            ..style = PaintingStyle.stroke
            ..strokeWidth = max(1, 3 * t),
        );
        // White water splash at its base.
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(pos.dx, pos.dy - 2),
            width: w * 1.15,
            height: w * 0.20,
          ),
          Paint()..color = const Color(0x99E1F5FE),
        );
      case _HazardKind.beam:
        // Overhead beam across the whole track: duck (slide) under it.
        final left = _project(-1.85, max(0.0, e.z));
        final right = _project(1.85, max(0.0, e.z));
        final beamH = size.y * 0.30 * t;
        final beamThick = max(3.0, size.y * 0.07 * t);
        canvas.drawRect(
          Rect.fromLTRB(
            left.dx,
            left.dy - beamH,
            right.dx,
            left.dy - beamH + beamThick,
          ),
          Paint()..color = const Color(0xFF6D4C41),
        );
        final stripe = Paint()..color = const Color(0xFFFFB300);
        for (var i = 0; i < 6; i++) {
          final x = left.dx + (right.dx - left.dx) * i / 6;
          canvas.drawRect(
            Rect.fromLTWH(
              x,
              left.dy - beamH,
              (right.dx - left.dx) / 12,
              beamThick,
            ),
            stripe,
          );
        }
        // Blue slide hint glow.
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset((left.dx + right.dx) / 2, left.dy),
            width: (right.dx - left.dx) * 0.9,
            height: size.y * 0.05 * t,
          ),
          Paint()..color = const Color(0x5529B6F6),
        );
      case _HazardKind.fork:
        // Track split marker + lean arrow.
        final left = _project(-1.7, max(0.0, e.z));
        final right = _project(1.7, max(0.0, e.z));
        final mid = Offset((left.dx + right.dx) / 2, left.dy);
        canvas.drawOval(
          Rect.fromCenter(
            center: mid,
            width: (right.dx - left.dx) * 0.95,
            height: size.y * 0.07 * t,
          ),
          Paint()..color = const Color(0x66FFD54F),
        );
        final dir = e.forkDirection;
        final arrowPaint = Paint()
          ..color = const Color(0xFFFFD54F)
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(2.0, size.x * 0.025 * t)
          ..strokeCap = StrokeCap.round;
        final ay = mid.dy - size.y * 0.22 * t;
        for (var i = 0; i < 2; i++) {
          final ax = mid.dx + dir * (size.x * 0.06 * t + i * size.x * 0.09 * t);
          final w = size.x * 0.05 * t;
          final h = size.y * 0.05 * t;
          final chevron = Path()
            ..moveTo(ax - dir * w, ay - h)
            ..lineTo(ax + dir * w, ay)
            ..lineTo(ax - dir * w, ay + h);
          canvas.drawPath(chevron, arrowPaint);
        }
    }
  }

  /// Decorative pillars / torches / trees streaming past the track edges.
  void _renderScenery(Canvas canvas) {
    final sorted = [..._scenery]..sort((a, b) => b.z.compareTo(a.z));
    for (final prop in sorted) {
      if (prop.z < -4 || prop.z > 112) continue;
      final base = _project(prop.side * 2.3, prop.z);
      final t = _perspective(prop.z);
      final h = size.y * 0.36 * t;
      final w = size.x * 0.13 * t;
      if (h < 4) continue;
      _shadow(canvas, base, w * 0.55);
      switch (prop.kind) {
        case 0: // stone pillar
          final body = Rect.fromLTWH(
            base.dx - w * 0.32,
            base.dy - h,
            w * 0.64,
            h,
          );
          canvas.drawRect(body, Paint()..color = const Color(0xFF8A7A63));
          canvas.drawRect(
            Rect.fromLTWH(body.left - w * 0.12, body.top, w * 0.88, h * 0.09),
            Paint()..color = const Color(0xFF6E5F4B),
          );
          canvas.drawRect(
            Rect.fromLTWH(
              body.left - w * 0.12,
              base.dy - h * 0.08,
              w * 0.88,
              h * 0.08,
            ),
            Paint()..color = const Color(0xFF6E5F4B),
          );
          final groove = Paint()
            ..color = const Color(0x55000000)
            ..strokeWidth = max(1, 2 * t);
          for (var i = 1; i < 4; i++) {
            final y = body.top + h * i / 4;
            canvas.drawLine(
              Offset(body.left, y),
              Offset(body.right, y),
              groove,
            );
          }
          canvas.drawCircle(
            Offset(base.dx, body.top - h * 0.03),
            w * 0.34,
            Paint()..color = const Color(0xFF3E6B34),
          );
        case 1: // torch
          canvas.drawRect(
            Rect.fromLTWH(
              base.dx - w * 0.07,
              base.dy - h * 0.72,
              w * 0.14,
              h * 0.72,
            ),
            Paint()..color = const Color(0xFF5D4037),
          );
          final flicker = 1 + sin(_time * 13 + prop.z) * 0.18;
          canvas.drawCircle(
            Offset(base.dx, base.dy - h * 0.80),
            w * 0.42 * flicker,
            Paint()..color = const Color(0x55FF9800),
          );
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(base.dx, base.dy - h * 0.82),
              width: w * 0.42,
              height: h * 0.30 * flicker,
            ),
            Paint()..color = const Color(0xFFFFA726),
          );
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset(base.dx, base.dy - h * 0.80),
              width: w * 0.20,
              height: h * 0.18 * flicker,
            ),
            Paint()..color = const Color(0xFFFFECB3),
          );
        default: // jungle tree
          canvas.drawRect(
            Rect.fromLTWH(
              base.dx - w * 0.10,
              base.dy - h * 0.55,
              w * 0.20,
              h * 0.55,
            ),
            Paint()..color = const Color(0xFF4E342E),
          );
          final leaf = Paint()..color = const Color(0xFF2F5D2A);
          final leafLight = Paint()..color = const Color(0xFF47803C);
          canvas.drawCircle(
            Offset(base.dx, base.dy - h * 0.78),
            w * 0.62,
            leaf,
          );
          canvas.drawCircle(
            Offset(base.dx - w * 0.42, base.dy - h * 0.62),
            w * 0.42,
            leafLight,
          );
          canvas.drawCircle(
            Offset(base.dx + w * 0.42, base.dy - h * 0.62),
            w * 0.42,
            leaf,
          );
      }
    }
  }

  void _renderEnemy(Canvas canvas, _Enemy enemy) {
    final brain = enemy.brain;
    if (brain.z < -3 || brain.z > 112) return;
    final t = _perspective(max(0.0, brain.z));
    final pos = _project(brain.lanes.visualLane, max(0.0, brain.z));
    final running = !brain.attacking && !brain.staggered;
    final bob = running
        ? sin(brain.framePhase * pi).abs() * size.y * 0.020 * t
        : 0.0;
    final jumpPx = brain.jumpHeight * size.y * 0.15 * t;
    var w = size.x * 0.42 * t;
    var h = size.y * 0.34 * t;
    if (brain.attacking) {
      // Lunge scale pop toward the camera.
      final pop = 1 + sin((0.5 - brain.attackTimer) / 0.5 * pi) * 0.16;
      w *= pop;
      h *= pop;
    }
    if (brain.telegraphing) h *= 0.92; // crouch before lane switch
    // Red danger glow on the ground; brighter while telegraphing.
    final glowAlpha = brain.telegraphing ? 0.55 + sin(_time * 14) * 0.25 : 0.30;
    canvas.drawOval(
      Rect.fromCenter(center: pos, width: w * 1.05, height: w * 0.28),
      Paint()..color = const Color(0xFFEF5350).withValues(alpha: glowAlpha),
    );
    _shadow(canvas, pos, w * 0.40 * (1 - brain.jumpHeight * 0.35));
    final bottom = pos.dy - bob - jumpPx;
    final rect = Rect.fromLTWH(pos.dx - w / 2, bottom - h, w, h);
    final imagePath = brain.staggered
        ? AssetPaths.enemyStagger
        : brain.attacking
        ? AssetPaths.enemyAttack
        : (brain.framePhase.floor() % 2 == 0
              ? AssetPaths.enemyRunA
              : AssetPaths.enemyRunB);
    canvas.save();
    canvas.translate(rect.center.dx, rect.bottom);
    // Lean toward the lane it is switching to; stagger tips it back.
    final lean = (brain.lanes.lane - brain.lanes.visualLane) * 0.20;
    canvas.rotate(
      lean + (brain.staggered ? -0.22 : sin(brain.framePhase * pi) * 0.03),
    );
    if (running) {
      final squash = sin(brain.framePhase * pi * 2) * 0.04;
      canvas.scale(1 - squash * 0.6, 1 + squash);
    }
    canvas.translate(-rect.center.dx, -rect.bottom);
    _drawImageContain(
      canvas,
      _images[imagePath],
      rect,
      fallback: const Color(0xFF5D4037),
    );
    canvas.restore();
    if (brain.telegraphing) {
      // Exclamation telegraph above its head.
      final cx = rect.center.dx;
      final top = rect.top - size.y * 0.055 * t;
      final paint = Paint()
        ..color = const Color(0xFFFFD54F)
        ..strokeWidth = max(2.0, size.x * 0.012 * t)
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(cx, top),
        Offset(cx, top + size.y * 0.035 * t),
        paint,
      );
      canvas.drawCircle(
        Offset(cx, top + size.y * 0.052 * t),
        max(1.6, size.x * 0.008 * t),
        Paint()..color = const Color(0xFFFFD54F),
      );
    }
    if (brain.attacking) {
      // Claw swipe arcs in front of the lunge.
      final claw = Paint()
        ..color = const Color(0xCCFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1.5, 4 * t)
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 3; i++) {
        final r = w * (0.30 + i * 0.13);
        canvas.drawArc(
          Rect.fromCircle(
            center: Offset(rect.center.dx, rect.center.dy),
            radius: r,
          ),
          -0.5 + i * 0.18,
          1.5,
          false,
          claw,
        );
      }
    }
  }

  /// Ground position (feet) of the chasing guardian: DIRECTLY BEHIND
  /// the player, centred in the player's own lane — never beside him.
  /// His lane only trails the player's briefly during a lane change
  /// (see [ChaseSystem.updateVisual]) and then converges to exactly
  /// the player's lane centre. Feet sit below the player's feet on
  /// the track (nearer the camera) but stay above the bottom edge,
  /// whole body visible. [ChaseSystem.presence] 1 = right behind
  /// the player; smaller = fallen back (smaller, higher, faded).
  Offset _guardianGroundPos() {
    final p = _chase.presence;
    // Exactly the player's screen-x formula, using the guardian's
    // lagged lane: no permanent lateral offset, no corner-swing
    // shift away from the player.
    var x = size.x / 2 + _chase.visualLane * _laneWidth * 0.75;
    // Behind the man but NOT at the bottom: feet 0.09-0.20 of
    // screen height below his 0.67 (0.87 when CLOSE, never below
    // 0.88), leaving the bottom ~13% clear. Falling back shrinks
    // him upward/backward, never sinking to the bottom.
    var feetY = _playerGroundY + size.y * (0.09 + 0.11 * p);
    if (_chase.mode == GuardianMode.lunging) {
      // Attack lunge: he surges up the track at the TARGET lane
      // (where the player was when the telegraph started), so a
      // lane change visibly dodges him.
      final t = _chase.lungeProgress;
      final targetX = size.x / 2 + _chase.attackTargetLane * _laneWidth * 0.75;
      x += (targetX - x) * t * 0.9;
      feetY += (_playerGroundY - feetY) * t * 0.8;
    }
    return Offset(x, feetY);
  }

  /// The chasing guardian: a back-view runner ON the path behind the
  /// player with the same movement as the player — run A/B cycle at
  /// the player's cadence, lane changes mirrored with a lag, leap when
  /// the player jumps, crouch when the player slides, corner shift,
  /// and he falls back during Boost. Visible at run start and while
  /// CLOSE after a mistake; otherwise trailing out of sight.
  void _renderGuardian(Canvas canvas) {
    if (!_chase.isVisible) return;
    final p = _chase.presence;
    final ground = _guardianGroundPos();
    final pose = _chase.pose;
    // BIG monster at the BACK, up-screen: rect 0.54 x 0.30 of
    // screen vs player's 0.36 x 0.30, so he draws ~0.54 of
    // screen width and ~0.27 of screen height — noticeably
    // larger than the man. Feet at 0.87 when CLOSE put his head
    // top (~0.60) below the man's shoulder line, overlapping
    // only behind the man's legs (drawn behind him), with the
    // bottom ~13% of the screen clear below him — never at the
    // bottom, never beside/ahead/wrapping around.
    // Verified with hidden_files/guardian_behind_mock.png.
    // Smaller and faded as he falls back.
    final scale = 0.45 + 0.55 * p;
    var w = size.x * 0.54 * scale;
    var h = size.y * 0.30 * scale;
    if (pose == GuardianPose.slide) {
      w *= 1.05;
      h *= 0.58; // low crouch, mirroring the player's slide
    }
    if (_chase.isTelegraphing) {
      // Telegraph crouch: coiled low, about to spring.
      w *= 1.08;
      h *= 0.72;
    } else if (pose == GuardianPose.attack) {
      // Sudden attack only: the lunge surges him up onto the man.
      final pop =
          1 +
          sin(_chase.lungeProgress * pi) * 0.16 +
          _chase.lungeProgress * 0.30;
      w *= pop;
      h *= pop;
    }
    final running = pose == GuardianPose.run;
    // Same run cycle as the player, phase-offset so strides differ.
    final bob = running
        ? sin((_runFramePhase + 0.5) * pi).abs() * size.y * 0.022 * scale
        : 0.0;
    // Same sway phase/amplitude as the player so he stays centred
    // directly behind him instead of drifting to one side.
    final sway = running ? sin(_runPhase) * size.x * 0.010 : 0.0;
    final jumpPx = _chase.jumpHeight * size.y * 0.19;
    final alpha = (0.25 + 0.75 * p).clamp(0.0, 1.0).toDouble();
    if (_chase.isTelegraphing) {
      final pulse = 0.55 + 0.45 * sin(_time * 18).abs();
      // Red glow under the guardian + red target marker in the
      // lane he is about to attack: move out of it or jump!
      canvas.drawOval(
        Rect.fromCenter(center: ground, width: w * 0.95, height: w * 0.30),
        Paint()
          ..color = const Color(0xFFEF5350).withValues(alpha: 0.45 * pulse),
      );
      final targetX = size.x / 2 + _chase.attackTargetLane * _laneWidth * 0.75;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(targetX, _playerGroundY),
          width: _laneWidth * 0.85,
          height: size.y * 0.035,
        ),
        Paint()
          ..color = const Color(0xFFEF5350).withValues(alpha: 0.55 * pulse)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      final bang = Paint()
        ..color = const Color(0xFFEF5350)
        ..strokeWidth = max(3.0, size.x * 0.014)
        ..strokeCap = StrokeCap.round;
      final bx = ground.dx;
      final by = ground.dy - h - size.y * 0.075;
      canvas.drawLine(Offset(bx, by), Offset(bx, by + size.y * 0.04), bang);
      canvas.drawCircle(
        Offset(bx, by + size.y * 0.058),
        max(2.5, size.x * 0.01),
        Paint()..color = const Color(0xFFEF5350),
      );
    }
    _shadow(canvas, ground, w * (0.42 - min(0.2, _chase.jumpHeight * 0.08)));
    final rect = Rect.fromCenter(
      center: Offset(ground.dx + sway, ground.dy - h / 2 - jumpPx - bob),
      width: w,
      height: h,
    );
    final frame = switch (pose) {
      GuardianPose.attack => AssetPaths.monkeyBackAttack,
      GuardianPose.leap => AssetPaths.monkeyBackLeap,
      // No dedicated slide sprite: attack pose squashed low reads as
      // a crouching slide under the obstacle.
      GuardianPose.slide => AssetPaths.monkeyBackAttack,
      GuardianPose.run =>
        (_runFramePhase + 0.5).floor() % 2 == 0
            ? AssetPaths.monkeyBackRunA
            : AssetPaths.monkeyBackRunB,
    };
    canvas.save();
    // Lean into his (lagging) lane changes + run rock, like the player.
    final lean = (_lanes.lane - _chase.visualLane) * 0.16;
    final rock = running ? sin(_runPhase + pi) * 0.05 + 0.035 : 0.0;
    canvas.translate(rect.center.dx, rect.bottom);
    canvas.rotate(lean + rock);
    if (running) {
      final squash = sin(_runPhase * 2 + pi) * 0.045;
      canvas.scale(1 - squash * 0.6, 1 + squash);
    }
    canvas.translate(-rect.center.dx, -rect.bottom);
    _drawImageContain(
      canvas,
      _images[frame],
      rect,
      fallback: const Color(0xFF5D4037),
      opacity: alpha,
    );
    canvas.restore();
  }

  void _renderPlayer(Canvas canvas) {
    var ground = _playerScreenPos();
    if (_fallDipTimer > 0) {
      // Dropped to a lower ledge: dip down/sideways, then recover.
      final dip = sin((0.7 - _fallDipTimer) / 0.7 * pi);
      ground = ground.translate(
        _fallDipSide * dip * size.x * 0.08,
        dip * size.y * 0.045,
      );
    }
    // Visual jump height only; physics/clearance timing unchanged.
    // Zipline hangs the player high; water slide keeps him low.
    final zipLift = (_section == _Section.zipline && !_sectionApproach)
        ? size.y * 0.20
        : 0.0;
    final jumpPx = _jumpSlide.height * size.y * 0.19 + zipLift;
    final inWater = _section == _Section.waterSlide;
    final sliding = inWater || (_jumpSlide.isSliding && !_jumpSlide.isAirborne);
    final running = !_jumpSlide.isAirborne && !sliding && zipLift == 0;
    // Run cycle: phase advances with actual speed (see update), driving
    // bob, squash-and-stretch, sway and shadow pulse together so the
    // still sprite reads as sprinting in place while the world streams.
    final cycle = sin(_runPhase);
    // Bob peaks mid-stride, synced to the A/B frame alternation.
    final bob = running ? sin(_runFramePhase * pi).abs() * size.y * 0.024 : 0.0;
    final sway = running ? cycle * size.x * 0.010 : 0.0;
    var w = size.x * 0.36;
    var h = size.y * 0.30;
    if (sliding) {
      w *= 1.25;
      h *= 0.55;
    }
    final shadowScale = 1 - (bob / (size.y * 0.024 + 1)) * 0.22;
    _shadow(
      canvas,
      ground,
      w * (0.42 - min(0.2, _jumpSlide.height * 0.08)) * shadowScale,
    );
    final rect = Rect.fromCenter(
      center: Offset(ground.dx + sway, ground.dy - h / 2 - jumpPx - bob),
      width: w,
      height: h,
    );
    // Back-view sprites in gameplay: the runner faces away from the
    // camera, into the screen. Run strides A/B alternate at cadence.
    final imagePath = zipLift > 0 || _jumpSlide.isAirborne
        ? _character.backJumpImage
        : sliding
        ? _character.backSlideImage
        : (_runFramePhase.floor() % 2 == 0
              ? _character.backRunAImage
              : _character.backRunBImage);
    canvas.save();
    // Lean into lane changes + run-cycle rock + slight forward lean.
    final lean = (_lanes.lane - _lanes.visualLane) * 0.18;
    final rock = running ? cycle * 0.05 + 0.035 : 0.0;
    // Death fall: topple sideways and sink as the timer runs out.
    final deathProgress = state == RunState.dying
        ? (1 - (_deathTimer / 1.1)).clamp(0.0, 1.0).toDouble()
        : 0.0;
    canvas.translate(
      rect.center.dx + _deathFallSide * deathProgress * size.x * 0.16,
      rect.bottom + deathProgress * h * 0.22,
    );
    canvas.rotate(
      lean +
          rock +
          deathProgress * (_deathFallSide == 0 ? 1.35 : _deathFallSide * 1.5),
    );
    if (running) {
      final squash = sin(_runPhase * 2) * 0.045;
      canvas.scale(1 - squash * 0.6, 1 + squash);
    }
    canvas.translate(
      -(rect.center.dx + _deathFallSide * deathProgress * size.x * 0.16),
      -(rect.bottom + deathProgress * h * 0.22),
    );
    if (_invincible || _shield) {
      canvas.drawCircle(
        rect.center,
        w * 0.62,
        Paint()..color = const Color(0x334FC3F7),
      );
    }
    final aiAction = zipLift > 0 || _jumpSlide.isAirborne
        ? 'jump'
        : sliding
        ? 'slide'
        : (_runFramePhase.floor() % 2 == 0 ? 'run-a' : 'run-b');
    if (_usingAiCharacter) {
      // AI/created character: AI sprites only, never boy/girl/hunter.
      final aiImage = pickAiSprite(_aiSprites, aiAction);
      if (aiImage != null) {
        _drawImageContain(
          canvas,
          aiImage,
          rect,
          fallback: const Color(0xFF8D6E63),
        );
      } else {
        _drawPlayerSilhouette(canvas, rect);
      }
    } else {
      _drawImageContain(
        canvas,
        _images[imagePath],
        rect,
        fallback: const Color(0xFF8D6E63),
      );
    }
    canvas.restore();
    if (_section == _Section.mineCart) {
      // Mine-cart bucket around the player's lower body + wheels.
      final cartW = size.x * 0.46;
      final cartH = size.y * 0.13;
      final cartRect = Rect.fromCenter(
        center: Offset(ground.dx + sway, ground.dy - cartH * 0.28),
        width: cartW,
        height: cartH,
      );
      final bucket = Path()
        ..moveTo(cartRect.left, cartRect.top)
        ..lineTo(cartRect.right, cartRect.top)
        ..lineTo(cartRect.right - cartW * 0.10, cartRect.bottom)
        ..lineTo(cartRect.left + cartW * 0.10, cartRect.bottom)
        ..close();
      canvas.drawPath(bucket, Paint()..color = const Color(0xFF6D4C41));
      canvas.drawPath(
        bucket,
        Paint()
          ..color = const Color(0xFF3E2723)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      final plank = Paint()
        ..color = const Color(0x55000000)
        ..strokeWidth = 2;
      for (var i = 1; i < 4; i++) {
        final y = cartRect.top + cartH * i / 4;
        canvas.drawLine(
          Offset(cartRect.left + 4, y),
          Offset(cartRect.right - 4, y),
          plank,
        );
      }
      for (final fx in [0.22, 0.78]) {
        canvas.drawCircle(
          Offset(cartRect.left + cartW * fx, cartRect.bottom + size.y * 0.012),
          size.x * 0.035,
          Paint()..color = const Color(0xFF37474F),
        );
      }
    }
  }

  /// Neutral loading silhouette for an AI character whose sprites have
  /// not downloaded yet. Deliberately not any local character.
  void _drawPlayerSilhouette(Canvas canvas, Rect rect) {
    final paint = Paint()..color = const Color(0xCC263238);
    final outline = Paint()
      ..color = const Color(0xFFFFD54F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final headR = rect.width * 0.20;
    final head = Offset(rect.center.dx, rect.top + headR + rect.height * 0.04);
    canvas.drawCircle(head, headR, paint);
    canvas.drawCircle(head, headR, outline);
    final body = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        rect.center.dx - rect.width * 0.24,
        head.dy + headR * 0.8,
        rect.center.dx + rect.width * 0.24,
        rect.bottom,
      ),
      Radius.circular(rect.width * 0.18),
    );
    canvas.drawRRect(body, paint);
    canvas.drawRRect(body, outline);
  }

  void _renderSpeedLines(Canvas canvas, {required bool strong}) {
    final count = strong ? 18 : 9;
    final alpha = strong ? 0.40 : 0.13;
    final paint = Paint()
      ..color = const Color(0xFFFFFFFF).withValues(alpha: alpha)
      ..strokeWidth = strong ? 2.5 : 1.8;
    for (var i = 0; i < count; i++) {
      // Deterministic pseudo-random lane per streak, racing downward
      // with distance travelled (no per-frame flicker).
      final seed = (i * 2654435761) % 1000 / 1000.0;
      final edge = i.isEven ? seed * 0.16 : 0.84 + seed * 0.16;
      final x = edge * size.x;
      final travel = _score.distance * (strong ? 160 : 110) + i * 211;
      final y = travel % (size.y + 120) - 60;
      final len = (strong ? 64 : 40) * (0.6 + seed * 0.7);
      canvas.drawLine(Offset(x, y), Offset(x, y + len), paint);
    }
  }

  void _shadow(Canvas canvas, Offset ground, double radiusX) {
    canvas.drawOval(
      Rect.fromCenter(
        center: ground,
        width: radiusX * 2,
        height: radiusX * 0.42,
      ),
      Paint()..color = const Color(0x66000000),
    );
  }

  /// Centre-crop [image] to cover [dst] without stretching.
  void _drawImageCover(Canvas canvas, ui.Image image, Rect dst) {
    final srcAspect = image.width / image.height;
    final dstAspect = dst.width / dst.height;
    Rect src;
    if (srcAspect > dstAspect) {
      final w = image.height * dstAspect;
      src = Rect.fromLTWH((image.width - w) / 2, 0, w, image.height.toDouble());
    } else {
      final h = image.width / dstAspect;
      src = Rect.fromLTWH(0, (image.height - h) / 2, image.width.toDouble(), h);
    }
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  /// Fit [image] inside [rect] preserving aspect (transparent sprites).
  void _drawImageContain(
    Canvas canvas,
    ui.Image? image,
    Rect rect, {
    required Color fallback,
    double opacity = 1,
  }) {
    if (image == null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(12)),
        Paint()..color = fallback.withValues(alpha: opacity),
      );
      return;
    }
    final scale = min(rect.width / image.width, rect.height / image.height);
    final dst = Rect.fromCenter(
      center: rect.center,
      width: image.width * scale,
      height: image.height * scale,
    );
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      dst,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(255, 255, 255, opacity),
    );
  }
}

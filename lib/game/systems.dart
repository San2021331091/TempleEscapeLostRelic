import 'dart:math';

import 'models.dart';

/// Pure, testable gameplay logic: lanes, jumping/sliding physics,
/// procedural spawning with a guaranteed safe path, and scoring.
/// The Flame layer renders state produced here; nothing in this file
/// depends on Flutter or Flame.

/// Three lanes: -1 left, 0 middle, 1 right.
class LaneSystem {
  int lane = 0;

  /// Smooth visual position, eased toward [lane] each tick.
  double visualLane = 0;

  bool moveLeft() {
    if (lane <= -1) return false;
    lane--;
    return true;
  }

  bool moveRight() {
    if (lane >= 1) return false;
    lane++;
    return true;
  }

  void update(double dt) {
    final diff = lane - visualLane;
    // Exponential approach: fast start, soft landing, no teleporting.
    visualLane += diff * min(1.0, dt * 10);
    if (diff.abs() < 0.001) visualLane = lane.toDouble();
  }

  void reset() {
    lane = 0;
    visualLane = 0;
  }
}

/// Vertical jump + timed slide state.
class JumpSlideSystem {
  static const double gravity = 26; // units/s^2 (1 unit ~ player height)
  static const double jumpVelocity = 8.2;
  static const double slideDuration = 0.65;

  double height = 0; // 0 = grounded
  double _vy = 0;
  double slideTimer = 0;

  bool get isAirborne => height > 0.001;
  bool get isSliding => slideTimer > 0;

  /// True when high enough to clear a jump obstacle.
  bool get clearsJumpObstacle => height > 0.55;

  bool jump() {
    if (isAirborne) return false; // no double jump
    slideTimer = 0;
    _vy = jumpVelocity;
    height = 0.01;
    return true;
  }

  bool slide() {
    if (isAirborne) {
      // Slam down fast, then slide on landing.
      _vy = min(_vy, -16);
    }
    slideTimer = slideDuration;
    return true;
  }

  void update(double dt) {
    if (isAirborne || _vy != 0) {
      _vy -= gravity * dt;
      height += _vy * dt;
      if (height <= 0) {
        height = 0;
        _vy = 0;
      }
    }
    if (slideTimer > 0 && !isAirborne) {
      slideTimer = max(0, slideTimer - dt);
    }
  }

  void reset() {
    height = 0;
    _vy = 0;
    slideTimer = 0;
  }
}

/// One planned spawn row: obstacles in some lanes, always leaving at
/// least one lane completely free (the guaranteed safe path), plus
/// optional collectibles / a power-up.
class SpawnRow {
  SpawnRow({
    required this.obstacles,
    required this.collectibles,
    this.powerUp,
    this.powerUpLane = 0,
  });

  /// lane -> obstacle type
  final Map<int, ObstacleType> obstacles;

  /// lane -> collectible type
  final Map<int, CollectibleType> collectibles;
  final PowerUpType? powerUp;
  final int powerUpLane;

  bool get hasSafeLane => obstacles.length < 3;
}

class ObstacleSpawner {
  ObstacleSpawner([Random? random]) : _random = random ?? Random();
  final Random _random;

  int _rowsSpawned = 0;

  /// Restart the early-game guarantees (see [nextRow]).
  void reset() => _rowsSpawned = 0;

  static const _jumpTypes = [
    ObstacleType.log,
    ObstacleType.spikes,
    ObstacleType.fire,
    ObstacleType.brokenBridge,
  ];
  static const _slideTypes = [
    ObstacleType.lowBranch,
    ObstacleType.swingingBlade,
    ObstacleType.dartTrap,
  ];
  static const _laneTypes = [
    ObstacleType.stoneWall,
    ObstacleType.boulder,
    ObstacleType.spikeBall,
    ObstacleType.fallingRocks,
  ];

  /// [difficulty] 0..1 grows with distance. Early rows block one lane;
  /// later rows may block two, never three, and never with a mix that
  /// forces jump+slide in the same instant on the safe lane.
  SpawnRow nextRow(double difficulty) {
    _rowsSpawned++;
    final lanes = [-1, 0, 1]..shuffle(_random);
    final blockCount = (difficulty > 0.35 && _random.nextDouble() < difficulty)
        ? 2
        : 1;
    final obstacles = <int, ObstacleType>{};
    for (var i = 0; i < blockCount; i++) {
      obstacles[lanes[i]] = _pickObstacle(difficulty);
    }
    final safeLane = lanes[blockCount];

    final collectibles = <int, CollectibleType>{};
    final roll = _random.nextDouble();
    if (roll < 0.75) {
      // Reward the safe lane, sometimes tempt with a coin in a blocked lane
      // that can be grabbed mid-jump/slide.
      collectibles[safeLane] = _pickCollectible();
      if (_random.nextDouble() < 0.3) {
        final other = lanes.firstWhere((l) => l != safeLane);
        collectibles[other] = CollectibleType.goldCoin;
      }
    }

    PowerUpType? powerUp;
    var powerUpLane = safeLane;
    // Early help: the 3rd row of a run always carries a shield in
    // the safe lane (~130 m in), so a new player gets protection
    // before the first gap/corner. Power-ups are also a little
    // more frequent while difficulty is low.
    if (_rowsSpawned == 3) {
      powerUp = PowerUpType.shield;
    } else if (_random.nextDouble() < (difficulty < 0.12 ? 0.16 : 0.10)) {
      powerUp = PowerUpType.values[_random.nextInt(PowerUpType.values.length)];
    }
    return SpawnRow(
      obstacles: obstacles,
      collectibles: collectibles,
      powerUp: powerUp,
      powerUpLane: powerUpLane,
    );
  }

  ObstacleType _pickObstacle(double difficulty) {
    // Gentle introduction: only the simplest jump/slide obstacles
    // for roughly the first 300 m, the full jump/slide pool next,
    // and lane-change blockers only once the player is settled
    // (difficulty 0.25 is ~950 m on the current curve).
    if (difficulty < 0.08) {
      const simple = [
        ObstacleType.log,
        ObstacleType.spikes,
        ObstacleType.lowBranch,
      ];
      return simple[_random.nextInt(simple.length)];
    }
    final pool = <ObstacleType>[..._jumpTypes, ..._slideTypes];
    if (difficulty > 0.25) pool.addAll(_laneTypes);
    return pool[_random.nextInt(pool.length)];
  }

  CollectibleType _pickCollectible() {
    final r = _random.nextDouble();
    if (r < 0.55) return CollectibleType.goldCoin;
    if (r < 0.70) return CollectibleType.silverCoin;
    if (r < 0.80) return CollectibleType.bronzeCoin;
    if (r < 0.90) {
      return const [
        CollectibleType.blueGem,
        CollectibleType.redGem,
        CollectibleType.greenGem,
        CollectibleType.purpleGem,
      ][_random.nextInt(4)];
    }
    if (r < 0.96) return CollectibleType.star;
    if (r < 0.99) return CollectibleType.chest;
    return CollectibleType.idol;
  }

  /// Metres between spawn rows; shrinks slightly with difficulty but
  /// never so close that rows become impossible at current speed.
  double spacingFor(double difficulty, double speed) {
    // Sparse early (36 m rows at the start, ~34 m at 500 m) so a
    // new player can reach the second environment; rows tighten
    // gradually to 18 m at full difficulty.
    final base = 36 - difficulty.clamp(0.0, 1.0) * 18;
    return max(base, speed * 0.9);
  }
}

/// Score = multiplied distance + collectibles + bonuses, Temple Run
/// style. Coins fill the bonus meter; a full meter pays out a score
/// bonus scaled by the multiplier and raises the multiplier (cap x10).
/// Coins and distance also fill the power meter; a full power meter
/// can be spent (double-tap) on a Boost surge.
class ScoreSystem {
  double distance = 0;
  double _distanceScore = 0;
  int collectibleScore = 0;
  int bonusScore = 0;
  int coins = 0;
  int gems = 0;

  /// Score multiplier for distance (and bonus payouts). Starts x1.
  int multiplier = 1;
  static const int maxMultiplier = 10;

  /// 0..100. Full -> payout + multiplier up, then resets.
  double bonusMeter = 0;

  /// 0..100. Full -> double-tap Boost is ready.
  double powerMeter = 0;
  static const double meterFull = 100;

  /// Last bonus-meter payout (for HUD message); 0 if none pending.
  int lastBonusPayout = 0;

  bool get boostReady => powerMeter >= meterFull;

  int get total => _distanceScore.floor() + collectibleScore + bonusScore;

  void addDistance(double metres) {
    distance += metres;
    _distanceScore += metres * multiplier;
    powerMeter = min(meterFull, powerMeter + metres * 0.04);
  }

  void collect(CollectibleType type, {bool doubleCoins = false}) {
    collectibleScore += type.scoreValue;
    if (type.isCoin) {
      coins += type.coinValue * (doubleCoins ? 2 : 1);
    } else if (type.isGem) {
      gems++;
    }
    if (type == CollectibleType.chest) {
      coins += type.coinValue * (doubleCoins ? 2 : 1);
    }
    // Meters fill from the collectible's value (double coins doubles
    // the bonus-meter fill too, like the real game's coin bonus).
    bonusMeter += type.meterValue * (doubleCoins && type.isCoin ? 2 : 1);
    powerMeter = min(meterFull, powerMeter + type.meterValue * 0.6);
    while (bonusMeter >= meterFull) {
      bonusMeter -= meterFull;
      lastBonusPayout = 250 * multiplier;
      bonusScore += lastBonusPayout;
      if (multiplier < maxMultiplier) multiplier++;
    }
  }

  void addBonus(int points) => bonusScore += points;

  /// Spend a full power meter on Boost. Returns false if not ready.
  bool spendPowerMeter() {
    if (!boostReady) return false;
    powerMeter = 0;
    return true;
  }

  void reset() {
    distance = 0;
    _distanceScore = 0;
    collectibleScore = 0;
    bonusScore = 0;
    coins = 0;
    gems = 0;
    multiplier = 1;
    bonusMeter = 0;
    powerMeter = 0;
    lastBonusPayout = 0;
  }
}

/// How the chasing guardian is currently presented on the track.
enum GuardianMode {
  hidden,
  opening,
  rushingIn,
  close,
  telegraphing,
  fallingBack,
  lunging,
}

/// Which back-view pose the guardian uses, mirroring the player.
enum GuardianPose { run, leap, slide, attack }

/// Guardian attack state machine. Stumbling NEVER kills: it only
/// brings the guardian close, and then he reliably prepares one
/// sudden, telegraphed attack at the lane the player is in when the
/// telegraph starts. Only that attack hitting kills.
enum GuardianAttackPhase { none, approaching, telegraph, lunge }

enum GuardianAttackEvent { none, telegraphStarted, dodged, blocked, hit }

/// Telegraph (dodge-warning) seconds by distance: generous in the
/// first environment, tightening gradually later, always dodgeable.
double guardianTelegraphSeconds(double distanceMetres) {
  if (distanceMetres < kEnvironmentLength) return 1.2;
  final t = ((distanceMetres - kEnvironmentLength) / 3000).clamp(0.0, 1.0);
  return 0.9 - t * 0.25; // 0.9 s -> 0.65 s
}

/// Close-running seconds before the telegraph starts.
double guardianApproachSeconds(double distanceMetres) =>
    distanceMetres < kEnvironmentLength ? 1.0 : 0.7;

/// The chasing guardian — THE main enemy and the ONLY killer:
/// - Run start: chases visibly behind you, then falls back.
/// - Clean running: far behind, not visible.
/// - Any stumble (obstacle, oncoming enemy, section hazard, fall):
///   he suddenly rushes in CLOSE behind you. Stumbling itself never
///   kills, however many times it happens; a repeat stumble while
///   close only makes his attack come sooner.
/// - While close he telegraphs ("Guardian attacks! DODGE!") aimed at
///   your lane at telegraph start, then lunges. Change lane or jump
///   to dodge; shield/invincibility/Boost blocks him and knocks him
///   back. Only the lunge hitting you (same lane, grounded) kills.
/// [presence] 0 = out of sight, 1 = right behind the player.
class ChaseSystem {
  static const double maxDistance = 3;
  static const double openingSeconds = 2.5;
  static const double rushInSeconds = 0.35;
  static const double lungeSeconds = 0.38;

  bool _close = false;
  GuardianMode _mode = GuardianMode.hidden;
  double _openingTimer = 0;

  GuardianAttackPhase _phase = GuardianAttackPhase.none;
  int _targetLane = 0;
  double _approachTimer = 0;
  double _telegraphTimer = 0;
  double _telegraphDuration = 0.9;
  double _lungeTimer = 0;
  double _distanceMetres = 1000;

  /// 0 hidden .. 1 right behind the player.
  double presence = 0;

  /// Guardian's visual lane: follows the player's lane with a short
  /// lag, then converges to EXACTLY the player's lane centre.
  double visualLane = 0;
  double jumpHeight = 0;
  double slideAmount = 0;

  /// 0..1 progress of the attack lunge.
  double lungeProgress = 0;

  bool get isClose => _close;
  GuardianMode get mode => _mode;
  bool get isVisible => presence > 0.02;
  double get distance => maxDistance - 2 * presence;
  GuardianAttackPhase get attackPhase => _phase;
  bool get isTelegraphing => _phase == GuardianAttackPhase.telegraph;
  bool get isAttacking => _phase == GuardianAttackPhase.lunge;
  int get attackTargetLane => _targetLane;
  double get telegraphRemaining => _telegraphTimer;
  double get telegraphDuration => _telegraphDuration;

  GuardianPose get pose {
    if (_phase == GuardianAttackPhase.telegraph ||
        _phase == GuardianAttackPhase.lunge) {
      return GuardianPose.attack;
    }
    if (jumpHeight > 0.15) return GuardianPose.leap;
    if (slideAmount > 0.5) return GuardianPose.slide;
    return GuardianPose.run;
  }

  void startOpening() {
    _close = false;
    _phase = GuardianAttackPhase.none;
    _mode = GuardianMode.opening;
    _openingTimer = openingSeconds;
    presence = 0.9;
    visualLane = 0;
    jumpHeight = 0;
    slideAmount = 0;
    lungeProgress = 0;
  }

  /// Register a stumble. NEVER kills and never "catches" by itself:
  /// it brings the guardian close and (re)arms his one telegraphed
  /// attack. A repeat stumble while close shortens the wait.
  void onMistake({double distanceMetres = 1000}) {
    _distanceMetres = distanceMetres;
    if (_phase == GuardianAttackPhase.lunge) return; // already attacking
    if (_close) {
      // Attack comes sooner, still dodgeable, never instant death.
      if (_phase == GuardianAttackPhase.approaching) {
        _approachTimer = min(_approachTimer, 0.25);
      } else if (_phase == GuardianAttackPhase.telegraph) {
        _telegraphTimer = max(0.45, _telegraphTimer * 0.6);
      }
      presence = max(presence, 0.85);
      return;
    }
    _close = true;
    _phase = GuardianAttackPhase.approaching;
    _approachTimer = guardianApproachSeconds(distanceMetres);
    _mode = GuardianMode.rushingIn;
    presence = max(presence, 0.55);
  }

  /// Advance the attack state machine. Call every frame while
  /// running. [shieldOrInvincible] includes Boost. Paused inside
  /// special sections (he attacks after the section instead).
  GuardianAttackEvent updateAttack(
    double dt, {
    required int playerLane,
    required double playerHeight,
    bool shieldOrInvincible = false,
    bool boosting = false,
    bool inSection = false,
  }) {
    if (_phase == GuardianAttackPhase.none || inSection) {
      return GuardianAttackEvent.none;
    }
    // Shield/invincibility/Boost blocks the attack at any point
    // once he is committed (telegraph or lunge) and knocks him back.
    if ((shieldOrInvincible || boosting) &&
        _phase != GuardianAttackPhase.approaching) {
      fallBack();
      return GuardianAttackEvent.blocked;
    }
    switch (_phase) {
      case GuardianAttackPhase.approaching:
        if (boosting) {
          // Boost shakes him off before he commits.
          fallBack();
          return GuardianAttackEvent.blocked;
        }
        _approachTimer -= dt;
        if (_approachTimer <= 0) {
          _phase = GuardianAttackPhase.telegraph;
          _mode = GuardianMode.telegraphing;
          _targetLane = playerLane; // aimed where you are NOW
          _telegraphDuration = guardianTelegraphSeconds(_distanceMetres);
          _telegraphTimer = _telegraphDuration;
          presence = 1;
          return GuardianAttackEvent.telegraphStarted;
        }
      case GuardianAttackPhase.telegraph:
        _telegraphTimer -= dt;
        if (_telegraphTimer <= 0) {
          _phase = GuardianAttackPhase.lunge;
          _mode = GuardianMode.lunging;
          _lungeTimer = lungeSeconds;
          lungeProgress = 0;
        }
      case GuardianAttackPhase.lunge:
        _lungeTimer -= dt;
        lungeProgress = (1 - _lungeTimer / lungeSeconds).clamp(0.0, 1.0);
        final dodged = playerLane != _targetLane || playerHeight > 0.18;
        if (dodged) {
          fallBack();
          return GuardianAttackEvent.dodged;
        }
        if (_lungeTimer <= 0) {
          // Same lane, grounded: the claw attack hits. This is the
          // ONLY death in the game. Stay lunging for the death fall;
          // the game calls fallBack() if an extra life saves.
          _close = false;
          _phase = GuardianAttackPhase.none;
          return GuardianAttackEvent.hit;
        }
      case GuardianAttackPhase.none:
        break;
    }
    return GuardianAttackEvent.none;
  }

  /// Legacy clean-running tick: running clean no longer escapes —
  /// the attack reliably comes while close. Kept returning false
  /// so old callers stay harmless; use [updateAttack].
  bool update(double dt) => false;

  /// Advance his on-track presence and player-mirroring movement.
  void updateVisual(
    double dt, {
    required double playerLane,
    required double playerHeight,
    required bool playerSliding,
    bool boosting = false,
    bool inSection = false,
  }) {
    visualLane += (playerLane - visualLane) * min(1.0, dt * 5.5);
    if ((playerLane - visualLane).abs() < 0.005) {
      visualLane = playerLane;
    }
    jumpHeight += (playerHeight - jumpHeight) * min(1.0, dt * 7);
    final slideTarget = playerSliding ? 1.0 : 0.0;
    slideAmount += (slideTarget - slideAmount) * min(1.0, dt * 6);

    if (inSection && _mode != GuardianMode.lunging) {
      presence = max(0, presence - dt * 1.6);
      if (presence <= 0 && _phase == GuardianAttackPhase.none) {
        _mode = GuardianMode.hidden;
      }
      return;
    }

    switch (_mode) {
      case GuardianMode.hidden:
        presence = 0;
      case GuardianMode.opening:
        _openingTimer -= dt;
        final target = boosting ? 0.15 : 0.92;
        presence = _approach(presence, target, dt * (boosting ? 1.4 : 0.6));
        if (_openingTimer <= 0) _mode = GuardianMode.fallingBack;
      case GuardianMode.rushingIn:
        presence = min(1, presence + dt / rushInSeconds);
        if (presence >= 1) _mode = GuardianMode.close;
      case GuardianMode.close:
      case GuardianMode.telegraphing:
        // Stays right behind you until he attacks, is dodged/blocked,
        // or Boost shakes him off.
        presence = _approach(
          presence,
          boosting ? 0.15 : 1,
          dt * (boosting ? 1.3 : 0.8),
        );
      case GuardianMode.fallingBack:
        presence = max(0, presence - dt * (boosting ? 1.6 : 0.85));
        if (presence <= 0) _mode = GuardianMode.hidden;
      case GuardianMode.lunging:
        presence = 1;
        lungeProgress = min(1, lungeProgress + dt / lungeSeconds);
    }
  }

  double _approach(double value, double target, double maxStep) {
    if (value < target) return min(target, value + maxStep);
    return max(target, value - maxStep);
  }

  /// Guardian falls back to safe (dodged, blocked, extra life,
  /// revive, section start). He visibly drops back and disappears.
  void fallBack() {
    _close = false;
    _phase = GuardianAttackPhase.none;
    lungeProgress = 0;
    _mode = presence > 0 ? GuardianMode.fallingBack : GuardianMode.hidden;
  }

  void reset() {
    _close = false;
    _phase = GuardianAttackPhase.none;
    _mode = GuardianMode.hidden;
    presence = 0;
    visualLane = 0;
    jumpHeight = 0;
    slideAmount = 0;
    lungeProgress = 0;
  }
}

/// First-feature distances, tuned so a new player comfortably
/// reaches the second environment (Ancient Interior, 500 m):
/// first obstacle row, first broken-path gap, first corner.
/// The first corner is a fork (either swipe turns).
const double kFirstSpawnMetres = 60;
const double kFirstGapMetres = 320;
const double kFirstCornerMetres = 400;

/// Difficulty 0..1 from distance; speed grows with it. Gentle in
/// the first environment (0.12 at 500 m), then ramps steadily to
/// full difficulty at 3500 m — no wall at the environment change.
double difficultyForDistance(double metres) {
  if (metres < kEnvironmentLength) {
    return (metres / kEnvironmentLength) * 0.12;
  }
  return 0.12 + min(0.88, (metres - kEnvironmentLength) / 3000 * 0.88);
}

/// Speed tier: +1 every environment (500 m). Each tier adds a small
/// step on top of the continuous curve and is announced ('Speed up!').
int speedTierForDistance(double metres) => metres ~/ kEnvironmentLength;

double speedForDistance(double metres) {
  // Easy start: 8.5 m/s, easing up to 13 m/s by the second
  // environment at 500 m, then a steady ramp (plus the small
  // announced tier step each environment), capped under 30 m/s
  // so corners stay fair.
  if (metres < kEnvironmentLength) {
    return 8.5 + (metres / kEnvironmentLength) * 4.5;
  }
  final tierStep = min(speedTierForDistance(metres), 6) * 0.7;
  final ramp = min(1.0, (metres - kEnvironmentLength) / 3000) * 10.5;
  return min(29.5, 13 + ramp + tierStep);
}

/// Which environment index applies at a distance.
int environmentIndexForDistance(double metres, int environmentCount) =>
    (metres ~/ kEnvironmentLength) % environmentCount;

/// Enemies appear only in specific environment scenes (see
/// [EnvironmentDef.hasEnemies]), and only early enough in the scene
/// that the encounter finishes before the scenery changes.
bool enemiesAllowedAtSpawn(double metres) {
  final env =
      kEnvironments[environmentIndexForDistance(metres, kEnvironments.length)];
  if (!env.hasEnemies) return false;
  return metres % kEnvironmentLength <= kEnvironmentLength - 80;
}

/// First spawn point at/after [metres] inside an enemy scene, set a
/// little way into the scene so the player settles in first.
double nextEnemySpawnPoint(double metres) {
  var candidate = metres;
  while (!enemiesAllowedAtSpawn(candidate)) {
    final segmentStart = (candidate ~/ kEnvironmentLength) * kEnvironmentLength;
    candidate = segmentStart + kEnvironmentLength + 60;
  }
  return candidate;
}

/// ---- Oncoming enemies -------------------------------------------------
/// Stone guardians that run TOWARD the player (front view), switch lanes
/// toward the player with a telegraph, occasionally jump, and lunge-attack
/// at close range. Pure logic here; the Flame layer renders it.

enum EnemyOutcome {
  /// Player was in another lane: clean dodge.
  dodged,

  /// Player jumped over the enemy.
  jumpedOver,

  /// Shield/invincibility: enemy is knocked back, player unharmed.
  knockedBack,

  /// Enemy clawed the player (sliding does NOT avoid an enemy).
  hit,
}

EnemyOutcome resolveEnemyEncounter({
  required bool sameLane,
  required bool clearsJump,
  required bool shieldOrInvincible,
}) {
  if (!sameLane) return EnemyOutcome.dodged;
  if (clearsJump) return EnemyOutcome.jumpedOver;
  if (shieldOrInvincible) return EnemyOutcome.knockedBack;
  return EnemyOutcome.hit;
}

/// Metres of player travel between enemy spawns; denser as difficulty
/// rises, but never a wall of enemies.
double enemySpawnIntervalMetres(double difficulty) =>
    175 - difficulty.clamp(0.0, 1.0) * 75; // 175m -> 100m

int maxConcurrentEnemies(double difficulty) => difficulty > 0.45 ? 2 : 1;

/// Pick a spawn lane that never completes a full 3-lane block together
/// with obstacle lanes near the spawn point. Prefers the player's lane
/// (the enemy is coming for you) when that stays fair; returns null if
/// every lane would complete the block (caller delays the spawn).
int? pickEnemyLane({
  required Set<int> blockedLanes,
  required int playerLane,
  required Random random,
}) {
  final candidates = [
    for (final lane in [-1, 0, 1])
      if ({...blockedLanes, lane}.length < 3) lane,
  ];
  if (candidates.isEmpty) return null;
  if (candidates.contains(playerLane) && random.nextDouble() < 0.65) {
    return playerLane;
  }
  return candidates[random.nextInt(candidates.length)];
}

/// One lane step from [enemyLane] toward [playerLane] (0 if already there).
int enemyStepToward(int enemyLane, int playerLane) =>
    (playerLane - enemyLane).sign;

/// Per-enemy brain: lane movement with telegraph, jump arc, attack and
/// stagger timers, run-frame clock. Mirrors the player's movement
/// functionality (smooth visual lane, jump) from the other direction.
class EnemyBrain {
  EnemyBrain({
    required int lane,
    required this.z,
    required this.runSpeed,
    this.switchesLeft = 2,
    this.willJump = false,
  }) : lanes = LaneSystem()..lane = lane {
    lanes.visualLane = lane.toDouble();
  }

  final LaneSystem lanes;

  /// Metres ahead of the player; decreases at player speed + [runSpeed].
  double z;

  /// Enemy's own running speed toward the player (m/s).
  final double runSpeed;
  int switchesLeft;
  final bool willJump;

  double framePhase = 0;
  double telegraphTimer = 0;
  double attackTimer = 0;
  double staggerTimer = 0;
  double _switchCooldown = 0;
  double _jumpTimer = 0;
  bool _hasJumped = false;
  bool resolved = false;

  static const double telegraphDuration = 0.55;
  static const double jumpDuration = 0.7;

  bool get telegraphing => telegraphTimer > 0;
  bool get attacking => attackTimer > 0;
  bool get staggered => staggerTimer > 0;
  bool get airborne => _jumpTimer > 0;

  /// Jump arc height 0..1 (0 = grounded).
  double get jumpHeight => airborne
      ? sin(pi * (1 - _jumpTimer / jumpDuration)).clamp(0.0, 1.0).toDouble()
      : 0;

  void startAttack() => attackTimer = 0.5;

  void stagger() {
    staggerTimer = 0.9;
    attackTimer = 0;
    telegraphTimer = 0;
  }

  /// Advance one tick. [closingSpeed] is player speed + enemy run speed
  /// (or just player speed once staggered, as it falls behind).
  void update(
    double dt, {
    required int playerLane,
    required double closingSpeed,
  }) {
    z -= closingSpeed * dt;
    if (!staggered) {
      framePhase += dt * min(10.0, 6.5 + runSpeed * 0.35);
    }
    lanes.update(dt);
    if (attackTimer > 0) attackTimer -= dt;
    if (staggerTimer > 0) staggerTimer -= dt;
    if (_jumpTimer > 0) _jumpTimer -= dt;
    if (_switchCooldown > 0) _switchCooldown -= dt;

    if (telegraphTimer > 0) {
      telegraphTimer -= dt;
      if (telegraphTimer <= 0) {
        // Telegraph finished: step one lane toward the player.
        final step = enemyStepToward(lanes.lane, playerLane);
        if (step < 0) lanes.moveLeft();
        if (step > 0) lanes.moveRight();
        _switchCooldown = 2.4;
      }
      return;
    }
    if (staggered || resolved) return;

    // Decide to hunt the player's lane: telegraph first, never teleport,
    // and only while there is still time for the player to react.
    if (switchesLeft > 0 &&
        _switchCooldown <= 0 &&
        lanes.lane != playerLane &&
        z < 54 &&
        z > 20) {
      telegraphTimer = telegraphDuration;
      switchesLeft--;
    }

    // Occasional jump as it closes in.
    if (willJump && !_hasJumped && z < 34 && z > 16) {
      _hasJumped = true;
      _jumpTimer = jumpDuration;
    }
  }
}

/// ---- Corners, gaps, ziplines -----------------------------------------
/// Real Temple Run turns: the path bends 90 degrees and the player must
/// swipe in the turn direction inside a fair timing window. Swiping
/// early (outside the window) is just a lane change, never death.
/// Forks accept either direction.

enum CornerOutcome {
  /// Correct direction (or a fork): turn made.
  turned,

  /// Swiped the wrong way inside the window: run off the edge.
  wrongWay,

  /// No turn swipe before the corner: run off the edge.
  missed,

  /// Swipe outside the timing window: ordinary lane change.
  tooEarly,
}

/// How far ahead (metres) a turn swipe starts counting as a turn.
/// Scales with speed so the reaction time stays ~1.5 s, clamped
/// fair. In the first environment the window is much more
/// generous (~2.2 s, at least 38 m) while the player learns.
double cornerWindowMetres(double speed, {double distanceMetres = 1000}) {
  if (distanceMetres < kEnvironmentLength + 100) {
    return (speed * 2.2).clamp(38.0, 58.0).toDouble();
  }
  return (speed * 1.5).clamp(30.0, 48.0).toDouble();
}

CornerOutcome resolveCornerSwipe({
  required int swipeDirection,
  required int cornerDirection,
  required bool isFork,
  required double cornerZ,
  required double speed,
  double distanceMetres = 1000,
}) {
  if (cornerZ > cornerWindowMetres(speed, distanceMetres: distanceMetres)) {
    return CornerOutcome.tooEarly;
  }
  if (isFork || swipeDirection == cornerDirection) {
    return CornerOutcome.turned;
  }
  return CornerOutcome.wrongWay;
}

/// A broken-path gap: jump (or Boost) clears it, anything else falls.
bool clearsGap({required double jumpHeight, required bool boosting}) =>
    boosting || jumpHeight > 0.18;

/// Zipline gate: must be airborne from a jump as the gate is reached
/// (or boosting) to grab the rope; otherwise the player falls.
bool grabsZipline({required double jumpHeight, required bool boosting}) =>
    boosting || jumpHeight > 0.12;

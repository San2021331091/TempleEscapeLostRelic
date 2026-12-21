import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:temple_escape_lost_relic/game/asset_paths.dart';
import 'package:temple_escape_lost_relic/game/models.dart';
import 'package:temple_escape_lost_relic/game/systems.dart';
import 'package:temple_escape_lost_relic/services/storage_service.dart';

void main() {
  group('LaneSystem', () {
    test('clamps at outer lanes and eases visually', () {
      final lanes = LaneSystem();
      expect(lanes.moveLeft(), isTrue);
      expect(lanes.lane, -1);
      expect(lanes.moveLeft(), isFalse);
      expect(lanes.moveRight(), isTrue);
      expect(lanes.moveRight(), isTrue);
      expect(lanes.moveRight(), isFalse);
      expect(lanes.lane, 1);
      lanes.update(0.05);
      expect(lanes.visualLane, greaterThan(-1));
      expect(lanes.visualLane, lessThan(1));
    });
  });

  group('JumpSlideSystem', () {
    test('jump rises, clears obstacles, lands, no double jump', () {
      final js = JumpSlideSystem();
      expect(js.jump(), isTrue);
      expect(js.jump(), isFalse);
      var cleared = false;
      for (var i = 0; i < 120; i++) {
        js.update(1 / 60);
        if (js.clearsJumpObstacle) cleared = true;
      }
      expect(cleared, isTrue);
      expect(js.isAirborne, isFalse);
      expect(js.height, 0);
    });

    test('slide is timed and expires', () {
      final js = JumpSlideSystem();
      js.slide();
      expect(js.isSliding, isTrue);
      js.update(1);
      expect(js.isSliding, isFalse);
    });
  });

  group('ObstacleSpawner', () {
    test('always leaves a safe lane across difficulties', () {
      final spawner = ObstacleSpawner(Random(42));
      for (final difficulty in [0.0, 0.3, 0.6, 1.0]) {
        for (var i = 0; i < 500; i++) {
          final row = spawner.nextRow(difficulty);
          expect(row.hasSafeLane, isTrue);
          expect(row.obstacles.length, lessThan(3));
          for (final lane in row.obstacles.keys) {
            expect(lane, inInclusiveRange(-1, 1));
          }
        }
      }
    });

    test('spacing never impossibly tight at speed', () {
      final spawner = ObstacleSpawner(Random(1));
      expect(spawner.spacingFor(1, 28), greaterThanOrEqualTo(28 * 0.9));
    });

    test('early rows: single simple obstacle, guaranteed shield', () {
      final spawner = ObstacleSpawner(Random(7));
      SpawnRow? third;
      for (var i = 0; i < 60; i++) {
        final row = spawner.nextRow(difficultyForDistance(i * 5));
        if (i == 2) third = row;
        if (i < 60) {
          // No multi-lane rows anywhere near the start.
          expect(row.obstacles.length, 1);
        }
      }
      expect(third!.powerUp, PowerUpType.shield);
      // Only simple jump/slide types in roughly the first 300 m.
      final early = ObstacleSpawner(Random(3));
      const simple = {
        ObstacleType.log,
        ObstacleType.spikes,
        ObstacleType.lowBranch,
      };
      for (var i = 0; i < 200; i++) {
        final row = early.nextRow(difficultyForDistance(150));
        expect(simple.contains(row.obstacles.values.single), isTrue);
      }
      // reset() restores the early shield guarantee for a new run.
      spawner.reset();
      spawner.nextRow(0);
      spawner.nextRow(0);
      expect(spawner.nextRow(0).powerUp, PowerUpType.shield);
    });
  });

  group('ScoreSystem', () {
    test('distance + collectibles + bonus, double coins', () {
      final score = ScoreSystem();
      score.addDistance(120.7);
      score.collect(CollectibleType.goldCoin, doubleCoins: true);
      score.collect(CollectibleType.blueGem);
      score.addBonus(100);
      expect(score.coins, 2);
      expect(score.gems, 1);
      expect(score.total, 120 + 10 + 50 + 100);
    });

    test('bonus meter fills by coin value, pays out, multiplier up', () {
      final score = ScoreSystem();
      // Bronze 2 < silver 3 < gold 5 meter value.
      score.collect(CollectibleType.bronzeCoin);
      expect(score.bonusMeter, 2);
      score.collect(CollectibleType.silverCoin);
      expect(score.bonusMeter, 5);
      // 19 gold coins = 95 more -> exactly full at 100.
      for (var i = 0; i < 19; i++) {
        score.collect(CollectibleType.goldCoin);
      }
      expect(score.bonusMeter, 0); // reset after payout
      expect(score.multiplier, 2);
      expect(score.lastBonusPayout, 250); // 250 x old multiplier x1
      // Distance now scores at x2.
      final before = score.total;
      score.addDistance(100);
      expect(score.total - before, 200);
      // Multiplier caps at x10.
      for (var i = 0; i < 40; i++) {
        score.collect(CollectibleType.chest);
      }
      expect(score.multiplier, ScoreSystem.maxMultiplier);
    });

    test('power meter fills from coins + distance, spends on boost', () {
      final score = ScoreSystem();
      expect(score.boostReady, isFalse);
      expect(score.spendPowerMeter(), isFalse);
      score.addDistance(1000); // 40 power from distance
      expect(score.powerMeter, closeTo(40, 0.01));
      for (var i = 0; i < 20; i++) {
        score.collect(CollectibleType.goldCoin); // +3 power each
      }
      expect(score.boostReady, isTrue);
      expect(score.spendPowerMeter(), isTrue);
      expect(score.powerMeter, 0);
      expect(score.boostReady, isFalse);
    });
  });

  // Drive the guardian attack machine; returns events seen.
  List<GuardianAttackEvent> driveAttack(
    ChaseSystem chase, {
    double seconds = 6,
    int playerLane = 0,
    double playerHeight = 0,
    bool shieldOrInvincible = false,
    bool boosting = false,
    void Function(double t)? onTick,
  }) {
    final events = <GuardianAttackEvent>[];
    for (var i = 0; i < seconds * 60; i++) {
      onTick?.call(i / 60);
      final e = chase.updateAttack(
        1 / 60,
        playerLane: playerLane,
        playerHeight: playerHeight,
        shieldOrInvincible: shieldOrInvincible,
        boosting: boosting,
      );
      if (e != GuardianAttackEvent.none) events.add(e);
    }
    return events;
  }

  group('ChaseSystem', () {
    test('stumbling never kills, however many times', () {
      final chase = ChaseSystem();
      chase.onMistake();
      chase.onMistake();
      chase.onMistake();
      expect(chase.isClose, isTrue);
      expect(chase.attackPhase, GuardianAttackPhase.approaching);
      // Clean running does not escape: attack reliably comes.
      final events = driveAttack(chase, seconds: 2);
      expect(events, contains(GuardianAttackEvent.telegraphStarted));
    });

    test('attack hit kills: same lane, grounded at lunge', () {
      final chase = ChaseSystem()..onMistake(distanceMetres: 200);
      final events = driveAttack(chase, seconds: 6);
      expect(events.first, GuardianAttackEvent.telegraphStarted);
      expect(events.last, GuardianAttackEvent.hit);
      expect(chase.attackTargetLane, 0);
    });

    test('lane dodge survives; guardian falls back', () {
      final chase = ChaseSystem()..onMistake(distanceMetres: 200);
      var lane = 0;
      final events = <GuardianAttackEvent>[];
      for (var i = 0; i < 60 * 6; i++) {
        final e = chase.updateAttack(1 / 60, playerLane: lane, playerHeight: 0);
        if (e != GuardianAttackEvent.none) events.add(e);
        if (e == GuardianAttackEvent.telegraphStarted) lane = 1;
      }
      expect(events, contains(GuardianAttackEvent.dodged));
      expect(events, isNot(contains(GuardianAttackEvent.hit)));
      expect(chase.isClose, isFalse);
    });

    test('jump dodge survives', () {
      final chase = ChaseSystem()..onMistake(distanceMetres: 200);
      var height = 0.0;
      final events = <GuardianAttackEvent>[];
      for (var i = 0; i < 60 * 6; i++) {
        final e = chase.updateAttack(
          1 / 60,
          playerLane: 0,
          playerHeight: height,
        );
        if (e != GuardianAttackEvent.none) events.add(e);
        if (chase.isAttacking) height = 0.8;
      }
      expect(events, contains(GuardianAttackEvent.dodged));
      expect(events, isNot(contains(GuardianAttackEvent.hit)));
    });

    test('shield blocks the attack; boost shakes him off', () {
      final shielded = ChaseSystem()..onMistake(distanceMetres: 200);
      final events = driveAttack(
        shielded,
        seconds: 6,
        shieldOrInvincible: true,
      );
      expect(events, contains(GuardianAttackEvent.blocked));
      expect(events, isNot(contains(GuardianAttackEvent.hit)));
      expect(shielded.isClose, isFalse);

      final boosted = ChaseSystem()..onMistake(distanceMetres: 200);
      final boostEvents = driveAttack(boosted, seconds: 3, boosting: true);
      expect(boostEvents, contains(GuardianAttackEvent.blocked));
      expect(boosted.isClose, isFalse);
    });

    test('telegraph generous early, tighter later, repeat stumble sooner', () {
      expect(guardianTelegraphSeconds(200), 1.2);
      expect(guardianTelegraphSeconds(800), closeTo(0.875, 0.01));
      expect(guardianTelegraphSeconds(4000), closeTo(0.65, 0.01));
      final chase = ChaseSystem()..onMistake(distanceMetres: 200);
      driveAttack(chase, seconds: 1.05); // into telegraph
      expect(chase.isTelegraphing, isTrue);
      final before = chase.telegraphRemaining;
      chase.onMistake(distanceMetres: 200);
      expect(chase.telegraphRemaining, lessThan(before));
      expect(chase.telegraphRemaining, greaterThanOrEqualTo(0.45));
    });

    test('opening: visible behind player, then falls back out of sight', () {
      final chase = ChaseSystem()..startOpening();
      expect(chase.isVisible, isTrue);
      expect(chase.mode, GuardianMode.opening);
      expect(chase.isClose, isFalse); // opening chase is not a strike
      for (var i = 0; i < 60 * 5; i++) {
        chase.update(1 / 60);
        chase.updateVisual(
          1 / 60,
          playerLane: 0,
          playerHeight: 0,
          playerSliding: false,
        );
      }
      expect(chase.isVisible, isFalse);
      expect(chase.mode, GuardianMode.hidden);
      expect(chase.distance, ChaseSystem.maxDistance);
    });

    test('mistake: suddenly rushes in behind, stays while close', () {
      final chase = ChaseSystem();
      expect(chase.isVisible, isFalse);
      chase.onMistake();
      expect(chase.presence, greaterThanOrEqualTo(0.55)); // suddenly there
      for (var i = 0; i < 30; i++) {
        chase.updateVisual(
          1 / 60,
          playerLane: 0,
          playerHeight: 0,
          playerSliding: false,
        );
      }
      expect(chase.presence, 1); // rushed right in behind the player
      expect(chase.mode, GuardianMode.close);
      expect(chase.isClose, isTrue);
    });

    test('mirrors player movement with lag: lane, leap, slide', () {
      final chase = ChaseSystem()..onMistake();
      // Player switches to the right lane: guardian follows, delayed.
      chase.updateVisual(
        0.05,
        playerLane: 1,
        playerHeight: 0,
        playerSliding: false,
      );
      expect(chase.visualLane, greaterThan(0));
      expect(chase.visualLane, lessThan(0.5)); // still lagging behind
      for (var i = 0; i < 60; i++) {
        chase.updateVisual(
          1 / 60,
          playerLane: 1,
          playerHeight: 0,
          playerSliding: false,
        );
      }
      expect(chase.visualLane, 1); // converged: directly behind, same lane
      // Player jumps: guardian leaps after him.
      for (var i = 0; i < 30; i++) {
        chase.updateVisual(
          1 / 60,
          playerLane: 1,
          playerHeight: 1,
          playerSliding: false,
        );
      }
      expect(chase.pose, GuardianPose.leap);
      // Player slides: guardian crouches.
      for (var i = 0; i < 60; i++) {
        chase.updateVisual(
          1 / 60,
          playerLane: 1,
          playerHeight: 0,
          playerSliding: true,
        );
      }
      expect(chase.pose, GuardianPose.slide);
    });

    test('boost shakes him off; sections hide him; attack = lunge', () {
      final chase = ChaseSystem()..onMistake();
      for (var i = 0; i < 30; i++) {
        chase.updateVisual(
          1 / 60,
          playerLane: 0,
          playerHeight: 0,
          playerSliding: false,
        );
      }
      expect(chase.presence, 1);
      for (var i = 0; i < 60; i++) {
        chase.updateVisual(
          1 / 60,
          playerLane: 0,
          playerHeight: 0,
          playerSliding: false,
          boosting: true,
        );
      }
      expect(chase.presence, lessThan(0.3)); // fell back during Boost
      // Section: he cannot ride, disappears.
      chase.fallBack();
      chase.onMistake();
      for (var i = 0; i < 60; i++) {
        chase.updateVisual(
          1 / 60,
          playerLane: 0,
          playerHeight: 0,
          playerSliding: false,
          inSection: true,
        );
      }
      expect(chase.isVisible, isFalse);
      // Attack lunge pose while lunging at the target lane.
      final attacker = ChaseSystem()..onMistake(distanceMetres: 200);
      driveAttack(attacker, seconds: 2.3);
      expect(attacker.isAttacking, isTrue);
      expect(attacker.mode, GuardianMode.lunging);
      expect(attacker.pose, GuardianPose.attack);
    });
  });

  group('Corners, gaps, ziplines', () {
    test('corner window scales with speed and stays fair', () {
      expect(cornerWindowMetres(14), 30); // clamped minimum
      expect(cornerWindowMetres(20), 30);
      expect(cornerWindowMetres(28), 42);
      expect(cornerWindowMetres(60), 48); // clamped maximum
    });

    test('correct turn, fork either way, wrong way, too early', () {
      expect(
        resolveCornerSwipe(
          swipeDirection: -1,
          cornerDirection: -1,
          isFork: false,
          cornerZ: 20,
          speed: 20,
        ),
        CornerOutcome.turned,
      );
      expect(
        resolveCornerSwipe(
          swipeDirection: 1,
          cornerDirection: -1,
          isFork: true,
          cornerZ: 20,
          speed: 20,
        ),
        CornerOutcome.turned,
      );
      expect(
        resolveCornerSwipe(
          swipeDirection: 1,
          cornerDirection: -1,
          isFork: false,
          cornerZ: 20,
          speed: 20,
        ),
        CornerOutcome.wrongWay,
      );
      // Early swipe is just a lane change, never death.
      expect(
        resolveCornerSwipe(
          swipeDirection: 1,
          cornerDirection: -1,
          isFork: false,
          cornerZ: 80,
          speed: 20,
        ),
        CornerOutcome.tooEarly,
      );
    });

    test('gap and zipline need airborne jump or boost', () {
      expect(clearsGap(jumpHeight: 0, boosting: false), isFalse);
      expect(clearsGap(jumpHeight: 0.1, boosting: false), isFalse);
      expect(clearsGap(jumpHeight: 0.6, boosting: false), isTrue);
      expect(clearsGap(jumpHeight: 0, boosting: true), isTrue);
      expect(grabsZipline(jumpHeight: 0, boosting: false), isFalse);
      expect(grabsZipline(jumpHeight: 0.5, boosting: false), isTrue);
      expect(grabsZipline(jumpHeight: 0, boosting: true), isTrue);
    });

    test('speed tiers step every 500m and cap', () {
      expect(speedTierForDistance(0), 0);
      expect(speedTierForDistance(499), 0);
      expect(speedTierForDistance(500), 1);
      expect(speedTierForDistance(3500), 7);
      expect(speedForDistance(500), greaterThan(speedForDistance(499)));
      expect(speedForDistance(100000), lessThanOrEqualTo(29.5));
    });
  });

  group('difficulty/speed/environment', () {
    test('speed increases and environments cycle', () {
      expect(speedForDistance(0), lessThan(speedForDistance(2000)));
      expect(environmentIndexForDistance(0, 7), 0);
      expect(environmentIndexForDistance(600, 7), 1);
      expect(environmentIndexForDistance(500 * 7, 7), 0);
    });

    test('early game is easy enough to reach 500 m', () {
      // Slow start, gentle curve to the second environment.
      expect(speedForDistance(0), 8.5);
      expect(speedForDistance(250), closeTo(10.75, 0.01));
      expect(speedForDistance(499), lessThan(13));
      expect(speedForDistance(500), closeTo(13.7, 0.01));
      // No wall after 500 m: still moderate in Ancient Interior.
      expect(speedForDistance(1000), lessThan(17));
      expect(difficultyForDistance(0), 0);
      expect(difficultyForDistance(500), closeTo(0.12, 0.001));
      expect(difficultyForDistance(3500), closeTo(1, 0.001));
      // Sparse early rows, tightening later.
      final spawner = ObstacleSpawner(Random(1));
      final earlySpacing = spawner.spacingFor(
        difficultyForDistance(0),
        speedForDistance(0),
      );
      final at500 = spawner.spacingFor(
        difficultyForDistance(500),
        speedForDistance(500),
      );
      final late = spawner.spacingFor(1, 28);
      expect(earlySpacing, 36);
      expect(at500, greaterThan(33));
      expect(late, lessThan(earlySpacing));
      // First features come late enough to learn the controls.
      expect(kFirstSpawnMetres, 60);
      expect(kFirstGapMetres, 320);
      expect(kFirstCornerMetres, 400);
      expect(kFirstCornerMetres, lessThan(500));
      // Generous early corner window.
      expect(
        cornerWindowMetres(speedForDistance(400), distanceMetres: 400),
        greaterThanOrEqualTo(38),
      );
      expect(cornerWindowMetres(20), 30); // normal window later
      // Forgiving early guardian attack: longer telegraph.
      expect(guardianTelegraphSeconds(200), 1.2);
      expect(guardianApproachSeconds(200), 1.0);
    });
  });

  group('StorageService', () {
    test('records runs, best score, leaderboard and daily reward', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.load();
      final isBest = await storage.recordRun(
        score: 1500,
        distance: 800,
        coins: 40,
        gems: 3,
        obstaclesDodged: 12,
      );
      expect(isBest, isTrue);
      expect(storage.data.bestScore, 1500);
      expect(storage.data.totalCoins, 40);
      expect(storage.data.topScores, [1500]);

      final reward = await storage.claimDailyReward();
      expect(reward, greaterThan(0));
      expect(await storage.claimDailyReward(), 0); // once per day

      // Reload from the same mock store: persistence round-trip.
      final reloaded = await StorageService.load();
      expect(reloaded.data.bestScore, 1500);
      expect(reloaded.data.totalGems, 3);
    });
  });

  group('Enemies', () {
    test('spawn lane never completes a 3-lane block', () {
      final random = Random(7);
      for (var i = 0; i < 500; i++) {
        final blocked = <int>{-1, 0};
        final lane = pickEnemyLane(
          blockedLanes: blocked,
          playerLane: 1,
          random: random,
        );
        expect(lane, isNotNull);
        expect({...blocked, lane}.length, lessThan(3));
        expect(lane, isNot(1)); // safe lane stays safe
      }
      expect(
        pickEnemyLane(blockedLanes: {-1, 0, 1}, playerLane: 0, random: random),
        isNull,
      );
      expect(enemySpawnIntervalMetres(0), greaterThan(150));
      expect(
        enemySpawnIntervalMetres(1),
        lessThan(enemySpawnIntervalMetres(0)),
      );
      expect(maxConcurrentEnemies(0), 1);
      expect(maxConcurrentEnemies(1), 2);
    });

    test('enemy telegraphs, then steps one lane toward the player', () {
      final brain = EnemyBrain(lane: -1, z: 50, runSpeed: 6);
      // Player in right lane: first tick starts the telegraph, no move yet.
      brain.update(0.016, playerLane: 1, closingSpeed: 20);
      expect(brain.telegraphing, isTrue);
      expect(brain.lanes.lane, -1);
      // After the telegraph it steps one lane (not a teleport to player).
      for (var i = 0; i < 60; i++) {
        brain.update(1 / 60, playerLane: 1, closingSpeed: 5);
      }
      expect(brain.lanes.lane, 0);
      expect(brain.lanes.visualLane, greaterThan(-1));
      expect(brain.lanes.visualLane, lessThanOrEqualTo(0));
      expect(enemyStepToward(-1, 1), 1);
      expect(enemyStepToward(1, -1), -1);
      expect(enemyStepToward(0, 0), 0);
    });

    test('enemy jump arc rises and lands', () {
      final brain = EnemyBrain(lane: 0, z: 33, runSpeed: 6, willJump: true);
      var maxHeight = 0.0;
      for (var i = 0; i < 120; i++) {
        brain.update(1 / 60, playerLane: 0, closingSpeed: 10);
        if (brain.jumpHeight > maxHeight) maxHeight = brain.jumpHeight;
      }
      expect(maxHeight, greaterThan(0.8));
      expect(brain.airborne, isFalse);
      expect(brain.jumpHeight, 0);
    });

    test('encounter outcomes: dodge / jump-over / knockback / hit', () {
      expect(
        resolveEnemyEncounter(
          sameLane: false,
          clearsJump: false,
          shieldOrInvincible: false,
        ),
        EnemyOutcome.dodged,
      );
      expect(
        resolveEnemyEncounter(
          sameLane: true,
          clearsJump: true,
          shieldOrInvincible: false,
        ),
        EnemyOutcome.jumpedOver,
      );
      expect(
        resolveEnemyEncounter(
          sameLane: true,
          clearsJump: false,
          shieldOrInvincible: true,
        ),
        EnemyOutcome.knockedBack,
      );
      // Grounded or sliding in its lane: the claw lands.
      expect(
        resolveEnemyEncounter(
          sameLane: true,
          clearsJump: false,
          shieldOrInvincible: false,
        ),
        EnemyOutcome.hit,
      );
    });
  });

  group('Enemy scenes', () {
    test('enemies only spawn in Ancient Interior and Night Temple', () {
      // Segments are 500 m: jungle, interior, desert, snow, lava,
      // river, night, then cycle.
      expect(enemiesAllowedAtSpawn(100), isFalse); // Jungle
      expect(enemiesAllowedAtSpawn(600), isTrue); // Ancient Interior
      expect(enemiesAllowedAtSpawn(1100), isFalse); // Desert
      expect(enemiesAllowedAtSpawn(1600), isFalse); // Snow
      expect(enemiesAllowedAtSpawn(2100), isFalse); // Lava
      expect(enemiesAllowedAtSpawn(2600), isFalse); // River
      expect(enemiesAllowedAtSpawn(3100), isTrue); // Night
      expect(enemiesAllowedAtSpawn(3600), isFalse); // Jungle again
      // Too late in an enemy scene: encounter would spill over.
      expect(enemiesAllowedAtSpawn(960), isFalse);
      // Spawn schedule jumps to the next enemy scene.
      expect(nextEnemySpawnPoint(170), 560);
      expect(nextEnemySpawnPoint(960), 3060);
      expect(nextEnemySpawnPoint(600), 600);
    });
  });

  group('AssetPaths', () {
    test('every gameplay image exists and obstacles are PNG cut-outs', () {
      for (final path in AssetPaths.allGameImages) {
        expect(File(path).existsSync(), isTrue, reason: 'missing $path');
      }
      for (final type in ObstacleType.values) {
        expect(type.image.endsWith('.png'), isTrue, reason: type.label);
      }
      // Gameplay uses back-view sprites (runner faces into the screen).
      for (final c in kCharacters) {
        for (final path in [
          c.backRunAImage,
          c.backRunBImage,
          c.backJumpImage,
          c.backSlideImage,
        ]) {
          expect(path, contains('sprites/back-'), reason: c.id);
          expect(File(path).existsSync(), isTrue, reason: 'missing $path');
        }
      }
    });
  });
}

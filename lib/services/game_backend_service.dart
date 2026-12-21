import 'dart:math';

import 'package:dio/dio.dart';

import 'ai_assistant_service.dart';
import 'storage_service.dart';

class LeaderboardEntry {
  const LeaderboardEntry({
    required this.rank,
    required this.displayName,
    required this.highScore,
    this.totalDistanceM = 0,
    this.totalRuns = 0,
  });
  final int rank;
  final String displayName;
  final int highScore;
  final int totalDistanceM;
  final int totalRuns;

  factory LeaderboardEntry.fromJson(Map<String, dynamic> j) => LeaderboardEntry(
    rank: (j['rank'] as num?)?.toInt() ?? 0,
    displayName: (j['displayName'] as String?) ?? 'Explorer',
    highScore: (j['highScore'] as num?)?.toInt() ?? 0,
    totalDistanceM: (j['totalDistanceM'] as num?)?.toInt() ?? 0,
    totalRuns: (j['totalRuns'] as num?)?.toInt() ?? 0,
  );
}

class RunSubmission {
  const RunSubmission({
    required this.score,
    required this.distanceM,
    required this.coins,
    required this.gems,
    required this.character,
    required this.environmentReached,
    this.deathReason = 'guardian_attack',
    this.multiplierMax = 1,
    this.durationSec = 0,
  });
  final int score, distanceM, coins, gems, multiplierMax, durationSec;
  final String character, environmentReached, deathReason;

  Map<String, dynamic> toJson({String? playerId, String? deviceId}) => {
    if (playerId != null) 'playerId': playerId,
    if (deviceId != null) 'deviceId': deviceId,
    'score': score,
    'distanceM': distanceM,
    'coins': coins,
    'gems': gems,
    'character': character,
    'environmentReached': environmentReached,
    'deathReason': deathReason,
    'multiplierMax': multiplierMax,
    'durationSec': durationSec,
  };
}

/// Game backend client (Hono + Drizzle). Every call is best-effort:
/// the game must work fully offline, local storage is the fallback.
class GameBackendService {
  GameBackendService(this.storage, {Dio? dio, String? baseUrl})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl ?? AiAssistantService().baseUrl,
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 20),
              headers: {'Content-Type': 'application/json'},
            ),
          ) {
    if (dio != null && baseUrl != null) _dio.options.baseUrl = baseUrl;
  }

  final StorageService storage;
  final Dio _dio;

  String get deviceId {
    var id = storage.data.backendDeviceId;
    if (id == null || id.isEmpty) {
      final r = Random.secure();
      id =
          'device-${DateTime.now().microsecondsSinceEpoch}-${r.nextInt(1 << 32).toRadixString(16)}';
      storage.data.backendDeviceId = id;
      storage.save();
    }
    return id;
  }

  Future<String?> ensurePlayer() async {
    try {
      final res = await _dio.post<dynamic>(
        '/api/players',
        data: {'deviceId': deviceId, 'displayName': 'Explorer'},
      );
      final data = res.data;
      if (data is Map && data['player'] is Map) {
        final id = (data['player'] as Map)['id']?.toString();
        if (id != null && id.isNotEmpty) {
          storage.data.backendPlayerId = id;
          await storage.save();
          return id;
        }
      }
    } catch (_) {
      // Offline: local play continues.
    }
    return storage.data.backendPlayerId;
  }

  /// Fire-and-forget run submission; returns backend rank or null.
  Future<int?> submitRun(RunSubmission run) async {
    try {
      final playerId = await ensurePlayer();
      final res = await _dio.post<dynamic>(
        '/api/game/runs',
        data: run.toJson(playerId: playerId, deviceId: deviceId),
      );
      final data = res.data;
      if (data is Map) {
        final player = data['player'];
        if (player is Map && player['id'] != null) {
          storage.data.backendPlayerId = player['id'].toString();
          await storage.save();
        }
        return (data['rank'] as num?)?.toInt();
      }
    } catch (_) {
      // Swallow: local record already saved.
    }
    return null;
  }

  Future<List<LeaderboardEntry>?> fetchLeaderboard({int limit = 20}) async {
    try {
      final res = await _dio.get<dynamic>(
        '/api/game/leaderboard',
        queryParameters: {'limit': limit},
      );
      final data = res.data;
      if (data is Map && data['leaderboard'] is List) {
        return [
          for (final e in data['leaderboard'] as List)
            if (e is Map)
              LeaderboardEntry.fromJson(Map<String, dynamic>.from(e)),
        ];
      }
    } catch (_) {}
    return null;
  }

  Future<bool> syncProgress() async {
    try {
      final playerId = await ensurePlayer();
      if (playerId == null) return false;
      final d = storage.data;
      final res = await _dio.put<dynamic>(
        '/api/players/$playerId/progress',
        data: {
          'unlockedCharacters': d.unlockedCharacters.toList(),
          'completedMissions': d.claimedMissions.toList(),
          'achievements': <String>[],
          'powerupLevels': {for (final u in d.purchasedUpgrades) u: 1},
          'dailyStreak': d.dailyStreak,
          'settings': {
            'soundOn': d.soundOn,
            'musicOn': d.musicOn,
            'vibrationOn': d.vibrationOn,
            'selectedCharacter': d.selectedCharacter,
          },
        },
      );
      final data = res.data;
      return data is Map && data['ok'] == true;
    } catch (_) {
      return false;
    }
  }
}

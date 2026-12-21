import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ai_assistant_service.dart';
import 'storage_service.dart';

enum DynamicKind { shop, mission, achievement, menu, character }

extension DynamicKindPath on DynamicKind {
  String get apiPath => switch (this) {
    DynamicKind.shop => '/api/content/shop',
    DynamicKind.mission => '/api/content/missions',
    DynamicKind.achievement => '/api/content/achievements',
    DynamicKind.menu => '/api/content/menu',
    DynamicKind.character => '/api/content/characters',
  };
  String get wireName => name;
}

/// One AI-generated (or seed fallback) shop/mission/achievement item.
class DynamicContentItem {
  const DynamicContentItem({
    required this.id,
    required this.kind,
    required this.slug,
    required this.title,
    required this.description,
    this.priceCoins = 0,
    this.priceGems = 0,
    this.rewardCoins = 0,
    this.rewardGems = 0,
    this.targetValue = 0,
    this.targetType = 'distance',
    this.rarity = 'common',
    this.badge = '',
    this.themeColor = '',
    this.action = '',
    this.sortOrder = 0,
    this.imageUrl,
    this.source = 'seed',
  });

  final String id;
  final DynamicKind kind;
  final String slug;
  final String title;
  final String description;
  final int priceCoins;
  final int priceGems;
  final int rewardCoins;
  final int rewardGems;
  final int targetValue;
  final String targetType;
  final String rarity;

  /// Leaderboard bottom-button fields (kind menu): badge chip text,
  /// accent colour hex, fixed action (play|shop|refresh), display order.
  final String badge;
  final String themeColor;
  final String action;
  final int sortOrder;

  /// Backend-relative image path or null when no Workers AI image
  /// exists — UI falls back to a local icon/portrait.
  final String? imageUrl;
  final String source;

  /// Stable local key for owned/claimed state across batch refreshes.
  String get localKey => slug;

  factory DynamicContentItem.fromJson(
    Map<String, dynamic> j,
    DynamicKind kind,
  ) {
    int num_(String key) => (j[key] as num?)?.toInt() ?? 0;
    return DynamicContentItem(
      id: j['id']?.toString() ?? 'seed-${j['slug']}',
      kind: kind,
      slug: (j['slug'] as String?) ?? 'item',
      title: (j['title'] as String?) ?? 'Temple Treasure',
      description: (j['description'] as String?) ?? '',
      priceCoins: num_('priceCoins'),
      priceGems: num_('priceGems'),
      rewardCoins: num_('rewardCoins'),
      rewardGems: num_('rewardGems'),
      targetValue: num_('targetValue'),
      targetType: (j['targetType'] as String?) ?? 'distance',
      rarity: (j['rarity'] as String?) ?? 'common',
      badge: (j['badge'] as String?) ?? '',
      themeColor: (j['themeColor'] as String?) ?? '',
      action: (j['action'] as String?) ?? '',
      sortOrder: num_('sortOrder'),
      imageUrl: j['imageUrl'] as String?,
      source: (j['source'] as String?) ?? 'ai',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'slug': slug,
    'title': title,
    'description': description,
    'priceCoins': priceCoins,
    'priceGems': priceGems,
    'rewardCoins': rewardCoins,
    'rewardGems': rewardGems,
    'targetValue': targetValue,
    'targetType': targetType,
    'rarity': rarity,
    'badge': badge,
    'themeColor': themeColor,
    'action': action,
    'sortOrder': sortOrder,
    'imageUrl': imageUrl,
    'source': source,
  };

  /// Local progress toward this item's target, from saved game stats.
  int progressOf(GameData d) => switch (targetType) {
    'coins' => d.totalCoins,
    'gems' => d.totalGems,
    'runs' => d.totalRuns,
    'dodges' => d.totalObstaclesDodged,
    'score' => d.bestScore,
    'characters' => d.unlockedCharacters.length,
    _ => d.bestDistance, // distance
  };

  bool isComplete(GameData d) =>
      targetValue > 0 && progressOf(d) >= targetValue;
}

/// Fetches AI-generated shop/missions/achievements from the Hono backend
/// (OpenRouter content + Workers AI images). Caches the last good batch
/// in shared_preferences; offline it serves the cache, then local seed
/// content — the screens always have something to show.
class DynamicContentService {
  DynamicContentService({Dio? dio, String? baseUrl, this._prefs})
    : baseUrl = baseUrl ?? AiAssistantService().baseUrl,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              // First fetch may generate content + images server-side.
              receiveTimeout: const Duration(seconds: 120),
              headers: {'Content-Type': 'application/json'},
            ),
          ) {
    _dio.options.baseUrl = this.baseUrl;
  }

  final Dio _dio;
  Dio get dioForAiCharacter => _dio;
  final String baseUrl;
  SharedPreferences? _prefs;

  Future<SharedPreferences> get _preferences async =>
      _prefs ??= await SharedPreferences.getInstance();

  String absoluteImageUrl(DynamicContentItem item) {
    final path = item.imageUrl;
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http')) return path;
    return '$baseUrl$path';
  }

  static List<DynamicContentItem> parseItems(dynamic data, DynamicKind kind) {
    if (data is Map && data['items'] is List) {
      return [
        for (final e in data['items'] as List)
          if (e is Map)
            DynamicContentItem.fromJson(Map<String, dynamic>.from(e), kind),
      ];
    }
    return const [];
  }

  Future<List<DynamicContentItem>> fetch(DynamicKind kind) async {
    try {
      final res = await _dio.get<dynamic>(kind.apiPath);
      final items = parseItems(res.data, kind);
      if (items.isNotEmpty) {
        await _cache(kind, items);
        return items;
      }
    } catch (_) {
      // Offline / backend down: cache, then seed.
    }
    return await _cached(kind) ?? seedItems(kind);
  }

  /// Force a fresh AI batch on the backend, then return it.
  Future<List<DynamicContentItem>> refresh(DynamicKind kind) async {
    try {
      final res = await _dio.post<dynamic>(
        '/api/content/refresh',
        data: {'kind': kind.wireName},
      );
      final data = res.data;
      if (data is Map && data['content'] is Map) {
        final items = parseItems((data['content'] as Map)[kind.wireName], kind);
        if (items.isNotEmpty) {
          await _cache(kind, items);
          return items;
        }
      }
    } catch (_) {}
    return fetch(kind);
  }

  /// Dynamic Leaderboard-screen bottom buttons (play/shop/refresh),
  /// sorted, always exactly the three fixed actions — seed fills gaps.
  /// (Kind/endpoint stay "menu" for backend/DB compatibility.)
  Future<List<DynamicContentItem>> fetchMenu() async =>
      normalizeMenu(await fetch(DynamicKind.menu));

  Future<List<DynamicContentItem>> refreshMenu() async =>
      normalizeMenu(await refresh(DynamicKind.menu));

  /// Workers AI character portraits keyed by character id
  /// (boy/girl/hunter); seed (no image) fills gaps offline.
  Future<List<DynamicContentItem>> fetchCharacters() async =>
      normalizeCharacters(await fetch(DynamicKind.character));

  Future<List<DynamicContentItem>> refreshCharacters() async =>
      normalizeCharacters(await refresh(DynamicKind.character));

  static const characterIds = ['boy', 'girl', 'hunter'];

  static List<DynamicContentItem> normalizeCharacters(
    List<DynamicContentItem> items,
  ) {
    final byId = <String, DynamicContentItem>{};
    for (final i in items) {
      final id = characterIds.contains(i.slug) ? i.slug : i.action;
      if (characterIds.contains(id)) byId.putIfAbsent(id, () => i);
    }
    for (final seed in seedItems(DynamicKind.character)) {
      byId.putIfAbsent(seed.slug, () => seed);
    }
    return [for (final id in characterIds) byId[id]!];
  }

  static const menuActions = ['play', 'shop', 'refresh'];

  static List<DynamicContentItem> normalizeMenu(
    List<DynamicContentItem> items,
  ) {
    final byAction = <String, DynamicContentItem>{};
    for (final i in items) {
      if (menuActions.contains(i.action)) {
        byAction.putIfAbsent(i.action, () => i);
      }
    }
    for (final seed in seedItems(DynamicKind.menu)) {
      byAction.putIfAbsent(seed.action, () => seed);
    }
    final list = byAction.values.toList()
      ..sort((a, b) {
        final byOrder = a.sortOrder.compareTo(b.sortOrder);
        return byOrder != 0
            ? byOrder
            : menuActions
                  .indexOf(a.action)
                  .compareTo(menuActions.indexOf(b.action));
      });
    return list;
  }

  Future<void> _cache(DynamicKind kind, List<DynamicContentItem> items) async {
    try {
      final prefs = await _preferences;
      await prefs.setString(
        'dynamicContent_${kind.wireName}',
        jsonEncode([for (final i in items) i.toJson()]),
      );
    } catch (_) {}
  }

  Future<List<DynamicContentItem>?> _cached(DynamicKind kind) async {
    try {
      final prefs = await _preferences;
      final raw = prefs.getString('dynamicContent_${kind.wireName}');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is List && decoded.isNotEmpty) {
        return [
          for (final e in decoded)
            if (e is Map)
              DynamicContentItem.fromJson(Map<String, dynamic>.from(e), kind),
        ];
      }
    } catch (_) {}
    return null;
  }

  /// Local static content (mirrors backend seed) for full offline use.
  static List<DynamicContentItem> seedItems(DynamicKind kind) {
    DynamicContentItem item(
      String slug,
      String title,
      String description, {
      int priceCoins = 0,
      int priceGems = 0,
      int rewardCoins = 0,
      int rewardGems = 0,
      int targetValue = 0,
      String targetType = 'distance',
      String rarity = 'common',
      String badge = '',
      String themeColor = '',
      String action = '',
      int sortOrder = 0,
    }) => DynamicContentItem(
      id: 'seed-${kind.wireName}-$slug',
      kind: kind,
      slug: slug,
      title: title,
      description: description,
      priceCoins: priceCoins,
      priceGems: priceGems,
      rewardCoins: rewardCoins,
      rewardGems: rewardGems,
      targetValue: targetValue,
      targetType: targetType,
      rarity: rarity,
      badge: badge,
      themeColor: themeColor,
      action: action,
      sortOrder: sortOrder,
    );
    return switch (kind) {
      DynamicKind.shop => [
        for (final u in kUpgrades)
          item(u.id, u.title, u.description, priceCoins: u.price),
        item(
          'swift-sandals',
          'Swift Sandals',
          'Lane changes feel snappier.',
          priceCoins: 350,
        ),
        item(
          'relic-charm',
          'Relic Charm',
          'A lucky charm from the lost temple.',
          priceCoins: 750,
          priceGems: 5,
          rarity: 'legendary',
        ),
      ],
      DynamicKind.mission => [
        item(
          'jungle-sprint',
          'Jungle Sprint',
          'Reach 500 m in one run.',
          targetValue: 500,
          rewardCoins: 50,
        ),
        item(
          'deep-temple',
          'Deep Temple',
          'Reach 2,000 m in one run.',
          targetValue: 2000,
          rewardCoins: 200,
          rarity: 'rare',
        ),
        item(
          'coin-purse',
          'Coin Purse',
          'Hold 100 coins.',
          targetType: 'coins',
          targetValue: 100,
          rewardCoins: 50,
        ),
        item(
          'gem-collector',
          'Gem Collector',
          'Collect 10 gems in total.',
          targetType: 'gems',
          targetValue: 10,
          rewardCoins: 150,
          rarity: 'rare',
        ),
        item(
          'seasoned-runner',
          'Seasoned Runner',
          'Play 10 runs.',
          targetType: 'runs',
          targetValue: 10,
          rewardCoins: 100,
        ),
        item(
          'trap-dancer',
          'Trap Dancer',
          'Dodge 50 obstacles.',
          targetType: 'dodges',
          targetValue: 50,
          rewardCoins: 120,
          rarity: 'epic',
        ),
      ],
      DynamicKind.menu => [
        item(
          'menu-play',
          'PLAY',
          'Outrun the guardian',
          action: 'play',
          themeColor: '#EF6C00',
          sortOrder: 0,
        ),
        item(
          'menu-shop',
          'SHOP',
          'Gear up for the run',
          action: 'shop',
          themeColor: '#2E7D32',
          sortOrder: 1,
        ),
        item(
          'menu-refresh',
          'REFRESH',
          'Latest scores',
          action: 'refresh',
          themeColor: '#1565C0',
          sortOrder: 2,
        ),
      ],
      DynamicKind.character => [
        item(
          'boy',
          'Male Explorer',
          'Fast feet, quicker reflexes. The classic temple runner.',
          action: 'boy',
          sortOrder: 0,
        ),
        item(
          'girl',
          'Female Explorer',
          'Agile and fearless. Slides under anything.',
          action: 'girl',
          sortOrder: 1,
        ),
        item(
          'hunter',
          'Older Treasure Hunter',
          'Decades of relic hunting. Slow to scare, hard to catch.',
          action: 'hunter',
          sortOrder: 2,
        ),
      ],
      DynamicKind.achievement => [
        item(
          'first-steps',
          'First Steps',
          'Finish a run.',
          targetType: 'runs',
          targetValue: 1,
          rewardCoins: 25,
        ),
        item(
          'marathon-runner',
          'Marathon Runner',
          'Reach 1,000 m in one run.',
          targetValue: 1000,
          rewardCoins: 100,
          rarity: 'rare',
        ),
        item(
          'temple-legend',
          'Temple Legend',
          'Reach 3,000 m in one run.',
          targetValue: 3000,
          rewardCoins: 300,
          rewardGems: 5,
          rarity: 'legendary',
        ),
        item(
          'coin-collector',
          'Coin Collector',
          'Hold 500 coins.',
          targetType: 'coins',
          targetValue: 500,
          rewardCoins: 100,
          rarity: 'rare',
        ),
        item(
          'gem-hunter',
          'Gem Hunter',
          'Collect 25 gems.',
          targetType: 'gems',
          targetValue: 25,
          rewardCoins: 150,
          rarity: 'epic',
        ),
        item(
          'high-scorer',
          'High Scorer',
          'Score 10,000 points.',
          targetType: 'score',
          targetValue: 10000,
          rewardCoins: 250,
          rarity: 'epic',
        ),
      ],
    };
  }
}

/// The unlockable 4th character, invented + illustrated server-side
/// (Workers AI portrait and back-view run/jump/slide sprites).
class AiCharacter {
  const AiCharacter({
    required this.name,
    required this.description,
    required this.outfit,
    required this.batchId,
    required this.sprites,
    this.source = 'ai',
  });

  final String name;
  final String description;
  final String outfit;
  final String batchId;

  /// action (portrait|run-a|run-b|jump|slide) -> backend-relative URL.
  final Map<String, String?> sprites;
  final String source;

  String? spritePath(String action) => sprites[action];

  factory AiCharacter.fromJson(Map<String, dynamic> j) {
    final raw = j['sprites'];
    return AiCharacter(
      name: (j['name'] as String?) ?? 'Mystery Explorer',
      description: (j['description'] as String?) ?? '',
      outfit: (j['outfit'] as String?) ?? '',
      batchId: (j['batchId'] as String?) ?? '',
      source: (j['source'] as String?) ?? 'ai',
      sprites: {
        for (final a in const ['portrait', 'run-a', 'run-b', 'jump', 'slide'])
          a: raw is Map ? raw[a] as String? : null,
      },
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'description': description,
    'outfit': outfit,
    'batchId': batchId,
    'source': source,
    'sprites': sprites,
  };

  String encode() => jsonEncode(toJson());

  String get selectionId => 'ai:$batchId';

  static List<AiCharacter> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final data = jsonDecode(raw);
      if (data is List) {
        return data
            .whereType<Map>()
            .map((e) => AiCharacter.fromJson(Map<String, dynamic>.from(e)))
            .where((c) => c.batchId.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return [];
  }

  static String encodeList(List<AiCharacter> list) =>
      jsonEncode(list.map((c) => c.toJson()).toList());

  static AiCharacter? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final data = jsonDecode(raw);
      if (data is Map) return AiCharacter.fromJson(Map<String, dynamic>.from(data));
    } catch (_) {}
    return null;
  }
}

extension AiCharacterApi on DynamicContentService {
  String absoluteUrl(String? path) {
    if (path == null || path.isEmpty) return '';
    if (path.startsWith('http')) return path;
    return '$baseUrl$path';
  }

  /// Generate (or idempotently re-fetch for [requestId]) the unlockable
  /// AI character. Null on failure — caller must not charge then.
  Future<AiCharacter?> unlockAiCharacter(String requestId) async {
    try {
      final res = await dioForAiCharacter.post<dynamic>(
        '/api/content/characters/unlock',
        data: {'requestId': requestId},
      );
      final data = res.data;
      if (data is Map && data['character'] is Map) {
        return AiCharacter.fromJson(
          Map<String, dynamic>.from(data['character'] as Map),
        );
      }
    } catch (_) {}
    return null;
  }

  /// Create a character from the user's own description prompt.
  Future<AiCharacter?> createAiCharacter({
    required String prompt,
    String name = '',
    required String requestId,
  }) async {
    try {
      final res = await dioForAiCharacter.post<dynamic>(
        '/api/content/characters/create',
        data: {'prompt': prompt, 'name': name, 'requestId': requestId},
      );
      final data = res.data;
      if (data is Map && data['character'] is Map) {
        return AiCharacter.fromJson(
          Map<String, dynamic>.from(data['character'] as Map),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<AiCharacter?> fetchUnlockedAiCharacter() async {
    try {
      final res = await dioForAiCharacter.get<dynamic>(
        '/api/content/characters/unlocked',
      );
      final data = res.data;
      if (data is Map && data['character'] is Map) {
        return AiCharacter.fromJson(
          Map<String, dynamic>.from(data['character'] as Map),
        );
      }
    } catch (_) {}
    return null;
  }
}

/// Result of background removal: cropped RGBA bytes + dimensions.
class CutoutResult {
  const CutoutResult(this.rgba, this.width, this.height);
  final Uint8List rgba;
  final int width;
  final int height;
}

/// Edge flood-fill background removal for AI sprites.
///
/// The old global white-key left a white box in gameplay: Flux JPEGs
/// have off-white/grey gradient backgrounds (below the key threshold)
/// and white RGB under zero alpha can still render. This instead:
///  1. samples the four corners for the background colour,
///  2. BFS flood-fills from every border pixel through background-like
///     pixels (near corner colour, or bright + low saturation, with
///     neighbour-gradient tolerance for JPEG/gradient backgrounds),
///  3. makes flooded pixels fully transparent AND zeroes their RGB,
///  4. feathers the boundary (partial alpha + white decontamination),
///  5. auto-crops transparent margins (small pad, feet baseline kept
///     because crop is to the alpha bounding box).
/// Interior light clothing survives: it is not connected to the border.
CutoutResult removeSpriteBackground(Uint8List rgba, int width, int height) {
  final out = Uint8List.fromList(rgba);
  if (width <= 0 || height <= 0 || out.length < width * height * 4) {
    return CutoutResult(out, width, height);
  }
  int idx(int x, int y) => (y * width + x) * 4;

  // Corner colour average (background reference).
  var cr = 0, cg = 0, cb = 0, cn = 0;
  for (final (x, y) in [
    (0, 0),
    (width - 1, 0),
    (0, height - 1),
    (width - 1, height - 1),
    (width ~/ 2, 0),
    (0, height ~/ 2),
    (width - 1, height ~/ 2),
  ]) {
    final i = idx(x, y);
    cr += out[i];
    cg += out[i + 1];
    cb += out[i + 2];
    cn++;
  }
  cr ~/= cn;
  cg ~/= cn;
  cb ~/= cn;

  bool bgLike(int i, int fromI) {
    final r = out[i], g = out[i + 1], b = out[i + 2];
    final mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
    final sat = mx - mn;
    // Bright, low-saturation = white/grey background or JPEG halo.
    if (mn > 165 && sat < 42) return true;
    // Near the sampled corner colour (coloured/gradient backgrounds).
    final dr = r - cr, dg = g - cg, db = b - cb;
    if (dr * dr + dg * dg + db * db < 52 * 52 && sat < 70) return true;
    // Smooth gradient step from the pixel we flooded from.
    if (fromI >= 0 && mn > 120 && sat < 55) {
      final d = (r - out[fromI]).abs() +
          (g - out[fromI + 1]).abs() +
          (b - out[fromI + 2]).abs();
      if (d < 36) return true;
    }
    return false;
  }

  final visited = Uint8List(width * height);
  final queue = <int>[];
  void seed(int x, int y) {
    final p = y * width + x;
    if (visited[p] == 0 && bgLike(idx(x, y), -1)) {
      visited[p] = 1;
      queue.add(p);
    }
  }

  for (var x = 0; x < width; x++) {
    seed(x, 0);
    seed(x, height - 1);
  }
  for (var y = 0; y < height; y++) {
    seed(0, y);
    seed(width - 1, y);
  }
  var head = 0;
  while (head < queue.length) {
    final p = queue[head++];
    final x = p % width, y = p ~/ width;
    final i = idx(x, y);
    // Fully transparent + zero RGB (premultiplied-safe, no white box).
    out[i] = 0;
    out[i + 1] = 0;
    out[i + 2] = 0;
    out[i + 3] = 0;
    for (final (nx, ny) in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]) {
      if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
      final np = ny * width + nx;
      if (visited[np] != 0) continue;
      if (bgLike(idx(nx, ny), i)) {
        visited[np] = 1;
        queue.add(np);
      }
    }
  }

  // Feather boundary: non-bg pixels touching bg that are still bright
  // and low-saturation get partial alpha and white decontamination.
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final p = y * width + x;
      if (visited[p] != 0) continue;
      final touchesBg = (x > 0 && visited[p - 1] != 0) ||
          (x + 1 < width && visited[p + 1] != 0) ||
          (y > 0 && visited[p - width] != 0) ||
          (y + 1 < height && visited[p + width] != 0);
      if (!touchesBg) continue;
      final i = idx(x, y);
      final r = out[i], g = out[i + 1], b = out[i + 2];
      final mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
      if (mn > 150 && mx - mn < 60) {
        final t = ((mn - 150) / 105).clamp(0.0, 1.0);
        out[i + 3] = (out[i + 3] * (1 - t * 0.85)).round();
        // Decontaminate: pull colour away from white.
        out[i] = (r * (1 - t * 0.5)).round();
        out[i + 1] = (g * (1 - t * 0.5)).round();
        out[i + 2] = (b * (1 - t * 0.5)).round();
      }
    }
  }


  // Keep ONE character: Flux sometimes returns duplicates / turnaround
  // poses side-by-side in one sprite. Connected-component analysis on
  // alpha; keep the largest/central component plus detached parts in
  // its central column (shoes/hair), erase side duplicate characters.
  {
    final label = Int32List(width * height)..fillRange(0, width * height, -1);
    final comps = <({int area, int minX, int minY, int maxX, int maxY, double cx, double cy})>[];
    for (var start = 0; start < width * height; start++) {
      if (label[start] != -1 || out[start * 4 + 3] <= 12) continue;
      final id = comps.length;
      var area = 0, minX = width, minY = height, maxX = -1, maxY = -1;
      var sumX = 0.0, sumY = 0.0;
      final stack = <int>[start];
      label[start] = id;
      while (stack.isNotEmpty) {
        final q = stack.removeLast();
        final x = q % width, y = q ~/ width;
        area++; sumX += x; sumY += y;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            if (dx == 0 && dy == 0) continue;
            final nx = x + dx, ny = y + dy;
            if (nx < 0 || ny < 0 || nx >= width || ny >= height) continue;
            final nq = ny * width + nx;
            if (label[nq] == -1 && out[nq * 4 + 3] > 12) {
              label[nq] = id;
              stack.add(nq);
            }
          }
        }
      }
      comps.add((area: area, minX: minX, minY: minY, maxX: maxX, maxY: maxY, cx: sumX / area, cy: sumY / area));
    }
    if (comps.length > 1) {
      final largest = comps.map((c) => c.area).reduce((a, b) => a > b ? a : b);
      var mainId = 0;
      var bestScore = double.infinity;
      for (var i = 0; i < comps.length; i++) {
        final c = comps[i];
        if (c.area < largest * 0.45) continue;
        // Among big components prefer the one nearest image centre.
        final score = (c.cx - width / 2).abs() - c.area / (width * height) * width * 0.25;
        if (score < bestScore) { bestScore = score; mainId = i; }
      }
      final m = comps[mainId];
      final expandX = (m.maxX - m.minX + 1) * 0.22 + 3;
      final keep = <int>{mainId};
      for (var i = 0; i < comps.length; i++) {
        if (i == mainId) continue;
        final c = comps[i];
        final inCentralColumn = c.cx >= m.minX - expandX && c.cx <= m.maxX + expandX;
        final verticalNear = c.maxY >= m.minY - height * 0.15 && c.minY <= m.maxY + height * 0.15;
        // Detached shoe/hair/accessory of the main character only:
        // clearly smaller than main and inside its central column.
        if (inCentralColumn && verticalNear && c.area < m.area * 0.45) keep.add(i);
      }
      for (var q = 0; q < width * height; q++) {
        final id = label[q];
        if (id >= 0 && !keep.contains(id)) {
          final i = q * 4;
          out[i] = out[i + 1] = out[i + 2] = out[i + 3] = 0;
        }
      }
    }
  }

  // Auto-crop to alpha bounding box (+2px pad).
  var minX = width, minY = height, maxX = -1, maxY = -1;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      if (out[idx(x, y) + 3] > 12) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return CutoutResult(out, width, height);
  minX = (minX - 2).clamp(0, width - 1);
  minY = (minY - 2).clamp(0, height - 1);
  maxX = (maxX + 2).clamp(0, width - 1);
  maxY = (maxY + 2).clamp(0, height - 1);
  final cw = maxX - minX + 1, ch = maxY - minY + 1;
  if (cw == width && ch == height) return CutoutResult(out, width, height);
  final cropped = Uint8List(cw * ch * 4);
  for (var y = 0; y < ch; y++) {
    final src = idx(minX, minY + y);
    cropped.setRange(y * cw * 4, (y + 1) * cw * 4, out, src);
  }
  return CutoutResult(cropped, cw, ch);
}

/// Back-compat wrapper (older tests/callers): flood-fill assuming a
/// square-ish buffer is not possible without dimensions, so this keeps
/// the simple global key but also zeroes RGB under transparency.
Uint8List applyWhiteKey(Uint8List rgba, {int soft = 200, int hard = 245}) {
  final out = Uint8List.fromList(rgba);
  for (var i = 0; i + 3 < out.length; i += 4) {
    final r = out[i], g = out[i + 1], b = out[i + 2];
    final mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
    final mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
    if (mx - mn > 28) continue;
    if (mn >= hard) {
      out[i] = out[i + 1] = out[i + 2] = out[i + 3] = 0;
    } else if (mn > soft) {
      final t = (mn - soft) / (hard - soft);
      out[i + 3] = (out[i + 3] * (1 - t)).round();
    }
  }
  return out;
}

/// Picks the sprite to render for an AI/created character.
///
/// Fallback stays INSIDE the AI character's own sprites: exact action,
/// then run-a, then the other AI actions, then the AI portrait, then any
/// loaded AI sprite. Returns null when nothing AI has loaded yet (the
/// renderer draws a neutral silhouette). It must NEVER fall back to a
/// local boy/girl/hunter sprite — that made the AI character alternate
/// with the boy while frames were still downloading.
T? pickAiSprite<T>(Map<String, T> sprites, String action) {
  for (final key in [action, 'run-a', 'run-b', 'jump', 'slide', 'portrait']) {
    final sprite = sprites[key];
    if (sprite != null) return sprite;
  }
  return sprites.values.firstOrNull;
}

/// Downloads AI sprite bytes and decodes them to background-removed
/// ui.Images for the Flame renderer. Cached per URL+version; failures
/// return null (renderer uses another AI sprite or a silhouette).
class AiSpriteLoader {
  AiSpriteLoader({Dio? dio}) : _dio = dio ?? Dio();
  final Dio _dio;

  /// Bump when processing changes so old white-box sprites are not
  /// reused from the in-memory cache.
  static const int processingVersion = 3;
  static final Map<String, ui.Image> _cache = {};

  Future<ui.Image?> load(String url) async {
    if (url.isEmpty) return null;
    final cacheKey = 'v$processingVersion:$url';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;
    try {
      final res = await _dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
      final bytes = res.data;
      if (bytes == null || bytes.isEmpty) return null;
      final image = await decodeWhiteKeyed(Uint8List.fromList(bytes));
      if (image != null) _cache[cacheKey] = image;
      return image;
    } catch (_) {
      return null;
    }
  }

  static Future<ui.Image?> decodeWhiteKeyed(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      final raw = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (raw == null) return image;
      final rgba = raw.buffer.asUint8List(
        raw.offsetInBytes,
        image.width * image.height * 4,
      );
      final cut = removeSpriteBackground(rgba, image.width, image.height);
      final completer = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        cut.rgba,
        cut.width,
        cut.height,
        ui.PixelFormat.rgba8888,
        completer.complete,
      );
      return await completer.future;
    } catch (_) {
      return null;
    }
  }
}

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:temple_escape_lost_relic/services/dynamic_content_service.dart';
import 'package:temple_escape_lost_relic/services/storage_service.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(String body) => ResponseBody.fromString(
  body,
  200,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parses backend dynamic items with image url', () {
    final items = DynamicContentService.parseItems({
      'ok': true,
      'items': [
        {
          'id': 'abc',
          'slug': 'sun-charm',
          'title': 'Sun Charm',
          'description': 'Glows warmly.',
          'priceCoins': 450,
          'priceGems': 2,
          'rarity': 'epic',
          'imageUrl': '/api/content/items/abc/image',
          'source': 'ai',
        },
      ],
    }, DynamicKind.shop);
    expect(items.single.title, 'Sun Charm');
    expect(items.single.priceGems, 2);
    expect(items.single.imageUrl, '/api/content/items/abc/image');
  });

  test('fetch caches, offline serves cache then seed', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var online = true;
    final dio = Dio();
    dio.httpClientAdapter = _FakeAdapter((options) {
      if (!online) throw DioException(requestOptions: options);
      return _json(
        '{"ok":true,"items":[{"id":"1","slug":"ai-mission",'
        '"title":"AI Mission","description":"Run far.",'
        '"targetType":"distance","targetValue":800,"rewardCoins":120,'
        '"source":"ai","imageUrl":null}]}',
      );
    });
    final service = DynamicContentService(
      dio: dio,
      baseUrl: 'https://example.test',
      prefs: prefs,
    );
    final fetched = await service.fetch(DynamicKind.mission);
    expect(fetched.single.title, 'AI Mission');

    online = false;
    final cached = await service.fetch(DynamicKind.mission);
    expect(cached.single.title, 'AI Mission');

    final seed = await service.fetch(DynamicKind.achievement);
    expect(seed.length, 6);
    expect(seed.first.source, 'seed');
  });

  test('progress mapping uses local stats', () {
    final d = GameData()
      ..bestDistance = 900
      ..totalGems = 12
      ..bestScore = 5000;
    const distance = DynamicContentItem(
      id: '1',
      kind: DynamicKind.mission,
      slug: 'run',
      title: 'Run',
      description: '',
      targetType: 'distance',
      targetValue: 800,
    );
    const gems = DynamicContentItem(
      id: '2',
      kind: DynamicKind.achievement,
      slug: 'gems',
      title: 'Gems',
      description: '',
      targetType: 'gems',
      targetValue: 25,
    );
    expect(distance.progressOf(d), 900);
    expect(distance.isComplete(d), isTrue);
    expect(gems.progressOf(d), 12);
    expect(gems.isComplete(d), isFalse);
  });

  test('absolute image url joins backend base', () async {
    SharedPreferences.setMockInitialValues({});
    final service = DynamicContentService(
      baseUrl: 'https://temple-escape-backend.temple-run.workers.dev',
      prefs: await SharedPreferences.getInstance(),
    );
    const item = DynamicContentItem(
      id: 'x',
      kind: DynamicKind.shop,
      slug: 'x',
      title: 'X',
      description: '',
      imageUrl: '/api/content/items/x/image',
    );
    expect(
      service.absoluteImageUrl(item),
      'https://temple-escape-backend.temple-run.workers.dev/api/content/items/x/image',
    );
  });

  test(
    'leaderboard bottom-button parsing, action mapping, seed gap-fill',
    () async {
      final parsed = DynamicContentService.parseItems({
        'ok': true,
        'kind': 'menu',
        'items': [
          {
            'id': 'm1',
            'slug': 'menu-shop',
            'title': 'Treasure Bazaar',
            'description': 'Fresh relics daily',
            'badge': 'NEW',
            'themeColor': '#6A1B9A',
            'action': 'shop',
            'sortOrder': 0,
            'imageUrl': '/api/content/items/m1/image',
            'source': 'ai',
          },
          {
            'id': 'm2',
            'slug': 'menu-play',
            'title': 'RUN!',
            'description': 'Escape now',
            'badge': '',
            'themeColor': '#EF6C00',
            'action': 'play',
            'sortOrder': 1,
            'source': 'ai',
          },
          {
            'id': 'm3',
            'slug': 'menu-leaderboard',
            'title': 'Hack',
            'description': 'old main-menu action',
            'action': 'leaderboard',
            'sortOrder': 2,
          },
        ],
      }, DynamicKind.menu);
      final menu = DynamicContentService.normalizeMenu(parsed);
      // Unknown/old action dropped, missing refresh filled from seed, sorted.
      expect(menu.map((i) => i.action), ['shop', 'play', 'refresh']);
      expect(menu.first.title, 'Treasure Bazaar');
      expect(menu.first.badge, 'NEW');
      expect(menu.first.themeColor, '#6A1B9A');
      expect(menu.last.title, 'REFRESH');
      expect(menu.last.source, 'seed');

      // Offline fetchMenu still returns exactly the 3 fixed actions.
      SharedPreferences.setMockInitialValues({});
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter(
        (options) => throw DioException(requestOptions: options),
      );
      final service = DynamicContentService(
        dio: dio,
        baseUrl: 'https://example.test',
        prefs: await SharedPreferences.getInstance(),
      );
      final offline = await service.fetchMenu();
      expect(offline.map((i) => i.action), ['play', 'shop', 'refresh']);
    },
  );
  test('character portraits normalize to boy/girl/hunter, seed fills gaps', () {
    final parsed = DynamicContentService.parseItems(
      {
        'items': [
          {
            'id': 'c1',
            'slug': 'girl',
            'title': 'Female Explorer',
            'description': 'Agile',
            'action': 'girl',
            'imageUrl': '/api/content/items/c1/image',
            'source': 'ai',
          },
          {
            'id': 'c2',
            'slug': 'bogus',
            'title': 'Hack',
            'action': 'bogus',
            'imageUrl': '/api/content/items/c2/image',
          },
        ],
      },
      DynamicKind.character,
    );
    final chars = DynamicContentService.normalizeCharacters(parsed);
    expect(chars.map((i) => i.slug), ['boy', 'girl', 'hunter']);
    expect(chars[1].imageUrl, '/api/content/items/c1/image');
    expect(chars[1].source, 'ai');
    // Missing characters fall back to seed with no image (local portrait).
    expect(chars[0].source, 'seed');
    expect(chars[0].imageUrl, isNull);
    expect(chars[2].title, 'Older Treasure Hunter');
    expect(DynamicKind.character.apiPath, '/api/content/characters');
  });
}

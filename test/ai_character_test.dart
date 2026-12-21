import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:temple_escape_lost_relic/services/dynamic_content_service.dart';
import 'package:temple_escape_lost_relic/services/storage_service.dart';
import 'package:temple_escape_lost_relic/game/asset_paths.dart';
import 'package:temple_escape_lost_relic/game/models.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AiCharacter json round-trip keeps sprite urls', () {
    const c = AiCharacter(
      name: 'Kira',
      description: 'Maps the unmapped.',
      outfit: 'teal scarf',
      batchId: 'ai-char-req-1',
      sprites: {
        'portrait': '/api/content/items/1/image',
        'run-a': '/api/content/items/2/image',
        'run-b': null,
        'jump': '/api/content/items/4/image',
        'slide': '/api/content/items/5/image',
      },
    );
    final back = AiCharacter.decode(c.encode())!;
    expect(back.name, 'Kira');
    expect(back.spritePath('run-a'), '/api/content/items/2/image');
    expect(back.spritePath('run-b'), isNull);
    expect(AiCharacter.decode('not json'), isNull);
    expect(AiCharacter.decode(null), isNull);
  });

  test('unlock posts requestId and parses generated character', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    String? seenPath;
    Object? seenData;
    final dio = Dio();
    dio.httpClientAdapter = _FakeAdapter((options) {
      seenPath = options.path;
      seenData = options.data;
      return ResponseBody.fromString(
        '{"ok":true,"character":{"name":"Dario Flint","description":"Fast.",'
        '"outfit":"crimson jacket","batchId":"ai-char-req-9","source":"ai",'
        '"sprites":{"portrait":"/p","run-a":"/a","run-b":"/b","jump":"/j","slide":"/s"}}}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    });
    final service = DynamicContentService(
      dio: dio,
      baseUrl: 'https://example.test',
      prefs: prefs,
    );
    final character = await service.unlockAiCharacter('req-9');
    expect(seenPath, '/api/content/characters/unlock');
    expect((seenData as Map)['requestId'], 'req-9');
    expect(character!.name, 'Dario Flint');
    expect(service.absoluteUrl(character.spritePath('jump')),
        'https://example.test/j');

    // Failure returns null so the UI does not charge coins.
    final failing = Dio();
    failing.httpClientAdapter = _FakeAdapter(
      (_) => ResponseBody.fromString('{"ok":false}', 502),
    );
    final offline = DynamicContentService(
      dio: failing,
      baseUrl: 'https://example.test',
      prefs: prefs,
    );
    expect(await offline.unlockAiCharacter('req-10'), isNull);
  });

  test('white-key clears white bg, keeps colours', () {
    final rgba = Uint8List.fromList([
      255, 255, 255, 255, // pure white -> transparent
      200, 30, 30, 255, // red clothing -> untouched
      250, 248, 246, 255, // near white -> transparent
      240, 240, 240, 255, // light grey -> feathered alpha
      255, 240, 200, 255, // saturated highlight -> kept
    ]);
    final out = applyWhiteKey(rgba);
    expect(out[3], 0);
    expect(out[7], 255);
    expect(out[11], 0);
    expect(out[15], lessThan(255));
    expect(out[15], greaterThan(0));
    expect(out[19], 255);
  });

  test('flood-fill removes off-white bg, keeps interior white, crops', () {
    const w = 24, h = 24;
    final rgba = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        // Off-white/grey gradient background (JPEG-like, below old key).
        final v = 225 + (x + y) ~/ 4;
        rgba[i] = v;
        rgba[i + 1] = v - 3;
        rgba[i + 2] = v - 6;
        rgba[i + 3] = 255;
      }
    }
    // Blue character block in the centre with a white interior detail.
    for (var y = 6; y < 18; y++) {
      for (var x = 9; x < 15; x++) {
        final i = (y * w + x) * 4;
        rgba[i] = 30;
        rgba[i + 1] = 90;
        rgba[i + 2] = 220;
        rgba[i + 3] = 255;
      }
    }
    final interior = (12 * w + 12) * 4;
    rgba[interior] = rgba[interior + 1] = rgba[interior + 2] = 255;

    final cut = removeSpriteBackground(rgba, w, h);
    // Cropped to character + pad, not the full white square.
    expect(cut.width, lessThan(w));
    expect(cut.height, lessThan(h));
    expect(cut.width, greaterThanOrEqualTo(6));
    // Corner of cropped result: transparent with zeroed RGB.
    expect(cut.rgba[3], 0);
    expect(cut.rgba[0], 0);
    // Blue clothing survives somewhere opaque; interior white preserved.
    var blue = 0, white = 0;
    for (var i = 0; i + 3 < cut.rgba.length; i += 4) {
      if (cut.rgba[i + 3] == 255 && cut.rgba[i + 2] > 180) blue++;
      if (cut.rgba[i + 3] == 255 &&
          cut.rgba[i] == 255 &&
          cut.rgba[i + 1] == 255 &&
          cut.rgba[i + 2] == 255) {
        white++;
      }
    }
    expect(blue, greaterThan(20));
    expect(white, 1);
  });


  test('duplicate characters in one sprite: only centre kept', () {
    const w = 90, h = 60;
    final rgba = Uint8List(w * h * 4);
    for (var i = 0; i < w * h; i++) {
      rgba[i * 4] = rgba[i * 4 + 1] = rgba[i * 4 + 2] = 245;
      rgba[i * 4 + 3] = 255;
    }
    void block(int x0, int r, int g, int b) {
      for (var y = 10; y < 50; y++) {
        for (var x = x0; x < x0 + 16; x++) {
          final i = (y * w + x) * 4;
          rgba[i] = r; rgba[i + 1] = g; rgba[i + 2] = b; rgba[i + 3] = 255;
        }
      }
    }
    block(4, 220, 30, 30); // left duplicate (red)
    block(37, 130, 40, 220); // centre character (purple)
    block(70, 30, 200, 60); // right duplicate (green)
    // Detached shoe under centre character.
    for (var y = 53; y < 57; y++) {
      for (var x = 42; x < 50; x++) {
        final i = (y * w + x) * 4;
        rgba[i] = 20; rgba[i + 1] = 20; rgba[i + 2] = 20; rgba[i + 3] = 255;
      }
    }
    final cut = removeSpriteBackground(rgba, w, h);
    var red = 0, purple = 0, green = 0, shoe = 0;
    for (var i = 0; i + 3 < cut.rgba.length; i += 4) {
      if (cut.rgba[i + 3] <= 12) continue;
      if (cut.rgba[i] > 180 && cut.rgba[i + 1] < 80) red++;
      if (cut.rgba[i] > 100 && cut.rgba[i + 2] > 180) purple++;
      if (cut.rgba[i + 1] > 150 && cut.rgba[i] < 80) green++;
      if (cut.rgba[i] < 40 && cut.rgba[i + 1] < 40 && cut.rgba[i + 2] < 40) shoe++;
    }
    expect(purple, greaterThan(300));
    expect(red, 0);
    expect(green, 0);
    expect(shoe, greaterThan(0));
    expect(cut.width, lessThan(30));
  });

  test('AI character storage state persists', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.load();
    expect(storage.data.aiCharacterUnlocked, isFalse);
    storage.data.aiCharacterUnlocked = true;
    storage.data.selectedCharacter = 'ai';
    storage.data.aiCharacterJson = const AiCharacter(
      name: 'Sana Ember',
      description: 'Fire-dancer.',
      outfit: 'amber tunic',
      batchId: 'ai-char-req-2',
      sprites: {'portrait': '/p'},
    ).encode();
    storage.data.aiCharacterChargedRequestId = 'req-2';
    await storage.save();
    final reloaded = await StorageService.load();
    expect(reloaded.data.aiCharacterUnlocked, isTrue);
    expect(reloaded.data.selectedCharacter, 'ai');
    expect(
      AiCharacter.decode(reloaded.data.aiCharacterJson)!.name,
      'Sana Ember',
    );
    expect(reloaded.data.aiCharacterChargedRequestId, 'req-2');
  });

  test('girl uses girl sprites in every pose, backdrop has no baked boy', () {
    final girl = characterById('girl');
    expect(girl.portraitImage, AssetPaths.charGirlPortrait);
    expect(girl.backRunAImage, contains('back-girl'));
    expect(girl.backRunBImage, contains('back-girl'));
    expect(girl.backJumpImage, contains('back-girl'));
    expect(girl.backSlideImage, contains('back-girl'));
    expect(AssetPaths.uiCharacterSelect, isNot(contains('83-character')));
  });

  test('AI sprite selection never falls back to a local character', () {
    // Missing run-b (still downloading) -> run-a of the SAME AI character.
    expect(
      pickAiSprite({'run-a': 'ai-run-a', 'portrait': 'ai-portrait'}, 'run-b'),
      'ai-run-a',
    );
    // Missing jump/slide -> run-a, not boy jump/slide.
    expect(pickAiSprite({'run-a': 'ai-run-a'}, 'jump'), 'ai-run-a');
    expect(pickAiSprite({'run-b': 'ai-run-b'}, 'slide'), 'ai-run-b');
    // Only portrait loaded -> portrait.
    expect(pickAiSprite({'portrait': 'ai-portrait'}, 'run-a'), 'ai-portrait');
    // Exact action wins when present.
    expect(
      pickAiSprite({'run-a': 'ai-run-a', 'run-b': 'ai-run-b'}, 'run-b'),
      'ai-run-b',
    );
    // Nothing loaded -> null (silhouette), never a boy/girl/hunter path.
    expect(pickAiSprite(<String, String>{}, 'run-a'), isNull);
  });

  test('created AI characters list round-trips with selection ids', () {
    const a = AiCharacter(name: 'Pirate', description: 'd', outfit: 'o',
        batchId: 'ai-created-1', sprites: {'portrait': '/p'});
    const b = AiCharacter(name: 'Robot', description: 'd', outfit: 'o',
        batchId: 'ai-created-2', sprites: {'portrait': '/q'});
    final back = AiCharacter.decodeList(AiCharacter.encodeList([a, b]));
    expect(back.map((c) => c.name), ['Pirate', 'Robot']);
    expect(back.first.selectionId, 'ai:ai-created-1');
  });
}

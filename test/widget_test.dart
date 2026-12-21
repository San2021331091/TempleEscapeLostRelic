import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:temple_escape_lost_relic/game/asset_paths.dart';
import 'package:temple_escape_lost_relic/screens/menu_screens.dart';
import 'package:temple_escape_lost_relic/services/audio_service.dart';
import 'package:temple_escape_lost_relic/services/dynamic_content_service.dart';
import 'package:temple_escape_lost_relic/services/game_backend_service.dart';
import 'package:temple_escape_lost_relic/services/storage_service.dart';

void main() {
  testWidgets('main menu renders static buttons with all entries', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.load();
    final services = AppServices(storage, AudioService(storage));
    await tester.pumpWidget(
      MaterialApp(home: MainMenuScreen(services: services)),
    );
    await tester.pump();
    expect(find.text('TEMPLE ESCAPE: LOST RELIC'), findsOneWidget);
    // Static main-menu buttons, no AI menu subtitles/refresh.
    expect(find.text('PLAY'), findsOneWidget);
    expect(find.text('LEADERBOARD'), findsOneWidget);
    expect(find.text('SHOP'), findsOneWidget);
    expect(find.text('Outrun the guardian'), findsNothing);
    expect(find.textContaining('AI menu'), findsNothing);
    expect(find.text('Characters'), findsOneWidget);
    expect(find.text('Gallery'), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('leaderboard bottom buttons are dynamic with seed fallback', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.load();
    final services = AppServices(storage, AudioService(storage));
    Dio offlineDio() {
      final dio = Dio();
      dio.httpClientAdapter = _OfflineAdapter();
      return dio;
    }

    await tester.pumpWidget(
      MaterialApp(
        home: LeaderboardScreen(
          services: services,
          backend: GameBackendService(
            storage,
            dio: offlineDio(),
            baseUrl: 'https://example.test',
          ),
          content: DynamicContentService(
            dio: offlineDio(),
            baseUrl: 'https://example.test',
            prefs: await SharedPreferences.getInstance(),
          ),
        ),
      ),
    );
    await tester.pump();
    // Seed bottom bar is pinned/visible immediately, even while loading.
    expect(find.text('PLAY'), findsOneWidget);
    expect(find.text('SHOP'), findsOneWidget);
    expect(find.text('REFRESH'), findsOneWidget);
    expect(find.text('Latest scores'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // settle offline fetches
    expect(find.text('REFRESH'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('character select shows three characters', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.load();
    final services = AppServices(storage, AudioService(storage));
    final dio = Dio();
    dio.httpClientAdapter = _OfflineAdapter();
    await tester.pumpWidget(
      MaterialApp(
        home: CharacterSelectScreen(
          services: services,
          content: DynamicContentService(
            dio: dio,
            baseUrl: 'https://example.test',
            prefs: await SharedPreferences.getInstance(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Male Explorer'), findsOneWidget);
    expect(find.text('Female Explorer'), findsOneWidget);
    expect(find.text('Older Treasure Hunter'), findsOneWidget);
    // Main three are STATIC local portraits: no AI portrait fetch/label.
    expect(find.text('New AI portraits'), findsNothing);
    expect(find.text('AI portrait'), findsNothing);
    expect(find.textContaining('AI portraits'), findsNothing);

    String portraitAsset(String id) {
      final image = tester.widget<Image>(
        find.byKey(ValueKey('portrait-image-$id')),
      );
      return (image.image as AssetImage).assetName;
    }

    // Swipe/scroll through boy -> girl -> hunter -> back to girl; each
    // card must keep its own portrait (regression: girl showed male).
    final list = find.byType(ListView).first;
    await tester.drag(list, const Offset(0, -300));
    await tester.pump();
    expect(portraitAsset('girl'), AssetPaths.charGirlPortrait);
    await tester.drag(list, const Offset(0, -300));
    await tester.pump();
    expect(portraitAsset('hunter'), AssetPaths.charHunterPortrait);
    await tester.drag(list, const Offset(0, 600));
    await tester.pump();
    expect(portraitAsset('boy'), AssetPaths.charBoyPortrait);
    expect(portraitAsset('girl'), AssetPaths.charGirlPortrait);
    expect(find.byKey(const ValueKey('character-girl')), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}

class _OfflineAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw DioException(requestOptions: options);

  @override
  void close({bool force = false}) {}
}

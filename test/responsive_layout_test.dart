// ignore_for_file: deprecated_member_use
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:temple_escape_lost_relic/screens/ai_assistant_screen.dart';
import 'package:temple_escape_lost_relic/screens/menu_screens.dart';
import 'package:temple_escape_lost_relic/services/audio_service.dart';
import 'package:temple_escape_lost_relic/services/dynamic_content_service.dart';
import 'package:temple_escape_lost_relic/services/game_backend_service.dart';
import 'package:temple_escape_lost_relic/services/storage_service.dart';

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

void main() {
  for (final size in [const Size(320, 640), const Size(360, 800)]) {
    testWidgets('key screens no overflow at $size textScaler 1.3', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.load();
      // Big numbers like the screenshot (20778/12000, claimed epic).
      storage.data.bestScore = 20778;
      storage.data.totalCoins = 123456;
      storage.data.totalGems = 789;
      final services = AppServices(storage, AudioService(storage));
      Dio offline() {
        final d = Dio();
        d.httpClientAdapter = _OfflineAdapter();
        return d;
      }

      Future<DynamicContentService> content() async => DynamicContentService(
        dio: offline(),
        baseUrl: 'https://example.test',
        prefs: await SharedPreferences.getInstance(),
      );

      final screens = <String, Widget>{
        'menu': MainMenuScreen(services: services),
        'characters': CharacterSelectScreen(
          services: services,
          content: await content(),
        ),
        'shop': ShopScreen(services: services, content: await content()),
        'missions': MissionsScreen(
          services: services,
          content: await content(),
        ),
        'achievements': AchievementsScreen(
          services: services,
          content: await content(),
        ),
        'leaderboard': LeaderboardScreen(
          services: services,
          backend: GameBackendService(
            storage,
            dio: offline(),
            baseUrl: 'https://example.test',
          ),
          content: await content(),
        ),
        'ai': AiAssistantScreen(services: services),
        'settings': SettingsScreen(services: services),
        'daily': DailyRewardScreen(services: services),
      };

      for (final entry in screens.entries) {
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: entry.value,
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        // Scroll list screens to build lower cards too.
        final lists = find.byType(ListView);
        if (lists.evaluate().isNotEmpty) {
          await tester.drag(lists.first, const Offset(0, -500));
          await tester.pump();
          await tester.drag(lists.first, const Offset(0, -500));
          await tester.pump();
        }
        expect(
          tester.takeException(),
          isNull,
          reason: '${entry.key} overflowed at $size',
        );
      }
    });
  }
}

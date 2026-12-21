import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:temple_escape_lost_relic/screens/ai_assistant_screen.dart';
import 'package:temple_escape_lost_relic/screens/menu_screens.dart';
import 'package:temple_escape_lost_relic/services/ai_assistant_service.dart';
import 'package:temple_escape_lost_relic/services/audio_service.dart';
import 'package:temple_escape_lost_relic/services/game_backend_service.dart';
import 'package:temple_escape_lost_relic/services/storage_service.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Map<String, dynamic> body, [int status = 200]) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('leaderboard entry parsing', () {
    final e = LeaderboardEntry.fromJson({
      'rank': 2,
      'displayName': 'Vibe',
      'highScore': 9000,
      'totalDistanceM': 3000,
      'totalRuns': 12,
    });
    expect(e.rank, 2);
    expect(e.displayName, 'Vibe');
    expect(e.highScore, 9000);
  });

  test('submitRun ensures player then posts run, returns rank', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.load();
    final adapter = _FakeAdapter((options) async {
      if (options.path == '/api/players') {
        return _json({
          'ok': true,
          'player': {'id': 'player-1'},
        });
      }
      return _json({
        'ok': true,
        'rank': 3,
        'player': {'id': 'player-1'},
        'run': {'id': 'run-1'},
      });
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://x:8787'))
      ..httpClientAdapter = adapter;
    final service = GameBackendService(storage, dio: dio);
    final rank = await service.submitRun(
      const RunSubmission(
        score: 100,
        distanceM: 500,
        coins: 10,
        gems: 1,
        character: 'boy',
        environmentReached: 'Ancient Interior',
      ),
    );
    expect(rank, 3);
    expect(storage.data.backendPlayerId, 'player-1');
    expect(adapter.requests.map((r) => r.path), [
      '/api/players',
      '/api/game/runs',
    ]);
    final sent = adapter.requests.last.data as Map;
    expect(sent['environmentReached'], 'Ancient Interior');
    expect(sent['deathReason'], 'guardian_attack');
  });

  test('backend offline: submit/leaderboard degrade to null', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.load();
    final adapter = _FakeAdapter((options) async {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://x:8787'))
      ..httpClientAdapter = adapter;
    final service = GameBackendService(storage, dio: dio);
    expect(await service.fetchLeaderboard(), isNull);
    expect(
      await service.submitRun(
        const RunSubmission(
          score: 1,
          distanceM: 1,
          coins: 0,
          gems: 0,
          character: 'boy',
          environmentReached: 'Jungle Temple',
        ),
      ),
      isNull,
    );
  });

  testWidgets('AI chat renders markdown structured, clear chat empties', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'aiConversationId': 'conv-1'});
    final storage = await StorageService.load();
    final services = AppServices(storage, AudioService(storage));
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'DELETE') return _json({'ok': true});
      return _json({
        'conversationId': 'conv-1',
        'reply':
            '## Dodge him\n\nWhen the **red ring** appears:\n\n'
            '- **Swipe left/right** to change lane\n'
            '- Or **tap** to jump',
        'model': 'deepseek/deepseek-v4-flash',
      });
    });
    final dio = Dio()..httpClientAdapter = adapter;
    final assistant = AiAssistantService(dio: dio, baseUrl: 'http://x:8787');
    await tester.pumpWidget(
      MaterialApp(
        home: AiAssistantScreen(services: services, assistant: assistant),
      ),
    );
    await tester.pump();
    // Empty state with suggestions.
    expect(find.textContaining('Namaste, explorer'), findsOneWidget);

    await tester.tap(find.text('How do I dodge the guardian?'));
    await tester.pumpAndSettle();
    // Markdown rendered: no raw ** or ## in visible text.
    expect(find.textContaining('**'), findsNothing);
    expect(find.textContaining('##'), findsNothing);
    expect(find.textContaining('red ring'), findsWidgets);

    // Clear chat via trash + confirm.
    await tester.tap(find.byTooltip('Clear chat'));
    await tester.pumpAndSettle();
    expect(find.text('Clear chat?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Clear chat'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Namaste, explorer'), findsOneWidget);
    expect(storage.data.aiConversationId, isNull);
    expect(
      adapter.requests.any(
        (r) =>
            r.method == 'DELETE' &&
            r.path == '/api/assistant/conversations/conv-1',
      ),
      isTrue,
    );
  });
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:temple_escape_lost_relic/services/ai_assistant_service.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;
  RequestOptions? lastOptions;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    lastOptions = options;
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
  group('resolveBackendUrl', () {
    test('prefers BACKEND_URL and trims trailing slash', () {
      expect(
        AiAssistantService.resolveBackendUrl({
          'BACKEND_URL': ' https://api.example.com/ ',
          'API_URL': 'https://other.example.com',
        }),
        'https://api.example.com',
      );
    });

    test('falls through aliases', () {
      expect(
        AiAssistantService.resolveBackendUrl({
          'API_BASE_URL': 'http://192.168.1.5:8787',
        }),
        'http://192.168.1.5:8787',
      );
      expect(
        AiAssistantService.resolveBackendUrl({'API_URL': 'https://x.dev'}),
        'https://x.dev',
      );
    });

    test('empty/invalid falls back to emulator default', () {
      expect(
        AiAssistantService.resolveBackendUrl({}),
        AiAssistantService.defaultBackendUrl,
      );
      expect(
        AiAssistantService.resolveBackendUrl({'BACKEND_URL': 'not a url'}),
        AiAssistantService.defaultBackendUrl,
      );
    });
  });

  group('chat', () {
    test('parses reply and sends conversationId via Dio', () async {
      final adapter = _FakeAdapter(
        (_) async => _json({
          'conversationId': 'abc-123',
          'reply': 'Swipe sideways to dodge!',
          'model': 'deepseek/deepseek-v4-flash',
          'resultId': 7,
        }),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final service = AiAssistantService(
        dio: dio,
        baseUrl: 'http://10.0.2.2:8787',
      );

      final result = await service.chat(
        'How do I dodge?',
        conversationId: 'prev-id',
      );

      expect(result.reply, 'Swipe sideways to dodge!');
      expect(result.conversationId, 'abc-123');
      expect(result.model, 'deepseek/deepseek-v4-flash');
      expect(adapter.lastOptions?.path, '/api/assistant/chat');
      expect(adapter.lastOptions?.baseUrl, 'http://10.0.2.2:8787');
      final sent = adapter.lastOptions?.data as Map;
      expect(sent['message'], 'How do I dodge?');
      expect(sent['conversationId'], 'prev-id');
    });

    test('server error maps to backend error message', () async {
      final adapter = _FakeAdapter(
        (_) async => _json({'error': 'AI provider unavailable'}, 502),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final service = AiAssistantService(dio: dio, baseUrl: 'http://x:8787');

      expect(
        () => service.chat('hi'),
        throwsA(
          isA<AiAssistantException>().having(
            (e) => e.message,
            'message',
            'AI provider unavailable',
          ),
        ),
      );
    });

    test('connection error hints at BACKEND_URL / emulator address', () async {
      final adapter = _FakeAdapter((options) async {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      });
      final dio = Dio()..httpClientAdapter = adapter;
      final service = AiAssistantService(
        dio: dio,
        baseUrl: 'http://10.0.2.2:8787',
      );

      expect(
        () => service.chat('hi'),
        throwsA(
          isA<AiAssistantException>().having(
            (e) => e.message,
            'message',
            contains('10.0.2.2:8787'),
          ),
        ),
      );
    });

    test('empty reply is rejected', () {
      expect(
        () => AiChatResult.fromJson({'reply': '  '}),
        throwsA(isA<AiAssistantException>()),
      );
    });
  });
}

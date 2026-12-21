import 'package:dio/dio.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Result of one AI assistant chat exchange.
class AiChatResult {
  const AiChatResult({
    required this.reply,
    required this.conversationId,
    required this.model,
    this.resultId,
  });

  final String reply;
  final String? conversationId;
  final String model;
  final String? resultId;

  factory AiChatResult.fromJson(Map<String, dynamic> json) {
    final reply = (json['reply'] as String?)?.trim() ?? '';
    if (reply.isEmpty) {
      throw const AiAssistantException(
        'The assistant returned an empty reply. Please try again.',
      );
    }
    return AiChatResult(
      reply: reply,
      conversationId: json['conversationId'] as String?,
      model: (json['model'] as String?) ?? '',
      resultId: json['resultId']?.toString(),
    );
  }
}

class AiAssistantException implements Exception {
  const AiAssistantException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Talks to the Temple Escape backend (Hono + Drizzle + OpenRouter)
/// using Dio. The base URL comes from flutter_dotenv
/// (`assets/env/app.env`, BACKEND_URL) — never from the secret root .env.
class AiAssistantService {
  AiAssistantService({Dio? dio, String? baseUrl})
    : baseUrl = resolveBackendUrl(
        baseUrl == null ? _dotenvValues() : {'BACKEND_URL': baseUrl},
      ),
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 60),
              sendTimeout: const Duration(seconds: 15),
              headers: {'Content-Type': 'application/json'},
            ),
          ) {
    _dio.options.baseUrl = this.baseUrl;
  }

  final Dio _dio;
  final String baseUrl;

  /// Android emulator alias for the host PC running `npm run dev:node`.
  static const String defaultBackendUrl = 'http://10.0.2.2:8787';

  static Map<String, String> _dotenvValues() {
    try {
      return dotenv.isInitialized ? dotenv.env : const {};
    } catch (_) {
      return const {};
    }
  }

  /// Pure URL resolution: BACKEND_URL, then API_BASE_URL, then API_URL,
  /// else the emulator default. Trims whitespace and trailing slashes.
  static String resolveBackendUrl(Map<String, String> values) {
    for (final key in const ['BACKEND_URL', 'API_BASE_URL', 'API_URL']) {
      final raw = values[key]?.trim() ?? '';
      if (raw.isEmpty) continue;
      final uri = Uri.tryParse(raw);
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
        continue;
      }
      return raw.replaceAll(RegExp(r'/+$'), '');
    }
    return defaultBackendUrl;
  }

  Future<bool> health() async {
    try {
      final res = await _dio.get<dynamic>('/api/health/db');
      final data = res.data;
      return data is Map && data['ok'] == true;
    } on DioException {
      return false;
    }
  }

  Future<AiChatResult> chat(
    String message, {
    String? conversationId,
    String? playerId,
  }) async {
    try {
      final res = await _dio.post<dynamic>(
        '/api/assistant/chat',
        data: {
          'message': message,
          if (conversationId != null && conversationId.isNotEmpty)
            'conversationId': conversationId,
          if (playerId != null && playerId.isNotEmpty) 'playerId': playerId,
        },
      );
      final data = res.data;
      if (data is! Map) {
        throw const AiAssistantException(
          'Unexpected response from the backend. Please try again.',
        );
      }
      return AiChatResult.fromJson(Map<String, dynamic>.from(data));
    } on DioException catch (e) {
      throw AiAssistantException(friendlyError(e, baseUrl));
    }
  }

  /// Deletes a conversation server-side (messages + AI results cascade).
  /// Best-effort: returns false instead of throwing when offline.
  Future<bool> deleteConversation(String conversationId) async {
    try {
      final res = await _dio.delete<dynamic>(
        '/api/assistant/conversations/$conversationId',
      );
      final data = res.data;
      return data is Map && data['ok'] == true;
    } on DioException {
      return false;
    }
  }

  /// Maps Dio failures to messages a player can act on.
  static String friendlyError(DioException e, String baseUrl) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'The assistant took too long to reply. '
            'Check the backend is running and try again.';
      case DioExceptionType.connectionError:
        return 'Cannot reach the backend at $baseUrl. '
            'Start it with "npm run dev:node" in backend/, and check '
            'BACKEND_URL in assets/env/app.env '
            '(emulator: http://10.0.2.2:8787).';
      case DioExceptionType.badResponse:
        final data = e.response?.data;
        if (data is Map && data['error'] is String) {
          return data['error'] as String;
        }
        return 'Backend error (${e.response?.statusCode ?? 'unknown'}). '
            'Please try again.';
      case DioExceptionType.cancel:
        return 'Request cancelled.';
      default:
        return 'Could not reach the AI assistant. '
            'Check BACKEND_URL in assets/env/app.env and try again.';
    }
  }
}

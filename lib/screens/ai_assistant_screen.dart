import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../game/asset_paths.dart';
import '../services/ai_assistant_service.dart';
import '../widgets/common.dart';
import 'menu_screens.dart' show AppServices;

class _ChatMessage {
  const _ChatMessage(this.text, {required this.fromUser});
  final String text;
  final bool fromUser;
}

/// AI Assistant chat: asks the backend (DeepSeek V4 Flash via OpenRouter);
/// every exchange is stored server-side in Postgres. The conversation id
/// is persisted locally so history continues across app restarts.
class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({super.key, required this.services, this.assistant});

  final AppServices services;

  /// Injectable for tests; defaults to a dotenv/Dio-backed service.
  final AiAssistantService? assistant;

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  late final AiAssistantService _assistant =
      widget.assistant ?? AiAssistantService();
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final List<_ChatMessage> _messages = [];
  static const _welcome =
      'Namaste, explorer! Ask me about the guardian, environments, '
      'power-ups, or how to run further.';
  bool _sending = false;
  String? _error;
  String? _lastFailed;

  static const _suggestions = [
    'How do I dodge the guardian?',
    'How to reach Ancient Interior?',
    'Best power-up?',
  ];

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send(String raw) async {
    final message = raw.trim();
    if (message.isEmpty || _sending) return;
    setState(() {
      _messages.add(_ChatMessage(message, fromUser: true));
      _sending = true;
      _error = null;
      _lastFailed = null;
    });
    _controller.clear();
    _scrollToEnd();
    try {
      final result = await _assistant.chat(
        message,
        conversationId: widget.services.storage.data.aiConversationId,
        playerId: widget.services.storage.data.backendPlayerId,
      );
      if (result.conversationId != null) {
        widget.services.storage.data.aiConversationId = result.conversationId;
        await widget.services.storage.save();
      }
      if (!mounted) return;
      setState(() {
        _messages.add(_ChatMessage(result.reply, fromUser: false));
        _sending = false;
      });
    } on AiAssistantException catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e.message;
        _lastFailed = message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Something went wrong. Please try again.';
        _lastFailed = message;
      });
    }
    _scrollToEnd();
  }

  Future<void> _clearChat({required bool deleteServer}) async {
    final conversationId = widget.services.storage.data.aiConversationId;
    setState(() {
      _messages.clear();
      _error = null;
      _lastFailed = null;
      _sending = false;
    });
    widget.services.storage.data.aiConversationId = null;
    await widget.services.storage.save();
    if (deleteServer && conversationId != null && conversationId.isNotEmpty) {
      // Best-effort: local chat is already empty even if backend is down.
      unawaited(_assistant.deleteConversation(conversationId));
    }
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear chat?'),
        content: const Text(
          'This empties the chat and deletes this conversation '
          'from the backend. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear chat'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) await _clearChat(deleteServer: true);
  }

  @override
  Widget build(BuildContext context) {
    return BackgroundScaffold(
      image: AssetPaths.uiMainMenu,
      title: 'AI Assistant',
      actions: [
        IconButton(
          tooltip: 'New chat',
          icon: const Icon(Icons.add_comment_outlined, color: Colors.white),
          onPressed: _sending ? null : () => _clearChat(deleteServer: false),
        ),
        IconButton(
          tooltip: 'Clear chat',
          icon: const Icon(Icons.delete_outline, color: Colors.white),
          onPressed: _sending ? null : _confirmClear,
        ),
      ],
      child: Column(
        children: [
          Expanded(
            child: _messages.isEmpty && !_sending
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.smart_toy,
                            size: 56,
                            color: Color(0xFFFFD54F),
                          ),
                          SizedBox(height: 14),
                          Text(
                            _welcome,
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white, height: 1.4),
                          ),
                          SizedBox(height: 8),
                          Text(
                            'Tap a suggestion below or type your question.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white60),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                    itemCount: _messages.length + (_sending ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == _messages.length) {
                        return const Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: 8,
                              horizontal: 4,
                            ),
                            child: _TypingDots(),
                          ),
                        );
                      }
                      final m = _messages[i];
                      return Align(
                        alignment: m.fromUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(
                            maxWidth:
                                MediaQuery.of(context).size.width *
                                (m.fromUser ? 0.78 : 0.88),
                          ),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: m.fromUser
                                ? const Color(0xFFEF6C00)
                                : Colors.black.withValues(alpha: 0.62),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(
                                0xFFFFD54F,
                              ).withValues(alpha: 0.55),
                            ),
                          ),
                          child: m.fromUser
                              ? SelectableText(
                                  m.text,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    height: 1.35,
                                  ),
                                )
                              : MarkdownBody(
                                  data: m.text,
                                  selectable: true,
                                  styleSheet: _markdownStyle(context),
                                ),
                        ),
                      );
                    },
                  ),
          ),
          if (_error != null)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 4, 14, 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFB71C1C).withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                    ),
                  ),
                  if (_lastFailed != null)
                    TextButton(
                      onPressed: () {
                        final retry = _lastFailed!;
                        setState(() {
                          _messages.removeWhere(
                            (m) => m.fromUser && m.text == retry,
                          );
                        });
                        _send(retry);
                      },
                      child: const Text(
                        'Retry',
                        style: TextStyle(color: Color(0xFFFFD54F)),
                      ),
                    ),
                ],
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                for (final q in _suggestions)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: Text(q),
                      backgroundColor: Colors.black54,
                      labelStyle: const TextStyle(color: Colors.white),
                      side: const BorderSide(color: Color(0xFFFFD54F)),
                      onPressed: _sending ? null : () => _send(q),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    enabled: !_sending,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _send,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Ask the temple guide…',
                      hintStyle: const TextStyle(color: Colors.white60),
                      filled: true,
                      fillColor: Colors.black54,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: Color(0xFFFFD54F)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(color: Color(0xFFFFD54F)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : () => _send(_controller.text),
                  icon: const Icon(Icons.send),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFEF6C00),
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

MarkdownStyleSheet _markdownStyle(BuildContext context) {
  const base = TextStyle(color: Colors.white, height: 1.4, fontSize: 15);
  return MarkdownStyleSheet(
    p: base,
    h1: base.copyWith(
      fontSize: 20,
      fontWeight: FontWeight.bold,
      color: const Color(0xFFFFD54F),
    ),
    h2: base.copyWith(
      fontSize: 17,
      fontWeight: FontWeight.bold,
      color: const Color(0xFFFFD54F),
    ),
    h3: base.copyWith(fontSize: 15.5, fontWeight: FontWeight.bold),
    strong: base.copyWith(fontWeight: FontWeight.bold),
    em: base.copyWith(fontStyle: FontStyle.italic),
    listBullet: base,
    blockquote: base.copyWith(
      color: Colors.white70,
      fontStyle: FontStyle.italic,
    ),
    blockquoteDecoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.08),
      border: const Border(
        left: BorderSide(color: Color(0xFFFFD54F), width: 3),
      ),
      borderRadius: BorderRadius.circular(6),
    ),
    code: base.copyWith(
      fontFamily: 'monospace',
      backgroundColor: Colors.white.withValues(alpha: 0.14),
    ),
    codeblockDecoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(8),
    ),
    tableHead: base.copyWith(fontWeight: FontWeight.bold),
    tableBody: base,
    tableBorder: TableBorder.all(color: Colors.white38),
    horizontalRuleDecoration: const BoxDecoration(
      border: Border(top: BorderSide(color: Colors.white38)),
    ),
    pPadding: const EdgeInsets.only(bottom: 6),
    listIndent: 20,
  );
}

/// Animated "assistant is typing" dots.
class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final phase = (_c.value * 3).floor();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: const Color(0xFFFFD54F).withValues(alpha: 0.55),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Opacity(
                    opacity: phase == i ? 1 : 0.35,
                    child: const CircleAvatar(
                      radius: 4,
                      backgroundColor: Color(0xFFFFD54F),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

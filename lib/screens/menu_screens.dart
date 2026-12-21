import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/asset_paths.dart';
import '../game/models.dart';
import '../services/audio_service.dart';
import '../services/dynamic_content_service.dart';
import '../services/game_backend_service.dart';
import '../services/storage_service.dart';
import '../widgets/common.dart';
import 'ai_assistant_screen.dart';
import 'game_screen.dart';

/// Shared services passed through the widget tree by constructor
/// (keeps the app dependency-light and easy to test).
class AppServices {
  const AppServices(this.storage, this.audio);
  final StorageService storage;
  final AudioService audio;
}

const String kBuildLabel = 'Build 2026.12.21.5';

void _tap(AppServices s) {
  s.audio.button();
  if (s.storage.data.vibrationOn) HapticFeedback.lightImpact();
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.services});
  final AppServices services;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await widget.services.audio.init();
    for (var i = 1; i <= 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 140));
      if (!mounted) return;
      setState(() => _progress = i / 10);
    }
    await widget.services.audio.startMusic();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => MainMenuScreen(services: widget.services),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BackgroundScaffold(
      image: AssetPaths.uiSplash,
      showBack: false,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          const Text(
            'TEMPLE ESCAPE',
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 40,
              fontWeight: FontWeight.bold,
              shadows: [Shadow(blurRadius: 10, color: Colors.black)],
            ),
          ),
          const Text(
            'Lost Relic',
            style: TextStyle(color: Colors.white, fontSize: 24),
          ),
          const SizedBox(height: 28),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 48),
            child: LinearProgressIndicator(
              value: _progress,
              minHeight: 10,
              backgroundColor: Colors.black54,
              color: const Color(0xFFFFD54F),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Loading the temple… ${(_progress * 100).round()}%',
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: 48),
        ],
      ),
    );
  }
}

class MainMenuScreen extends StatefulWidget {
  const MainMenuScreen({super.key, required this.services});
  final AppServices services;

  @override
  State<MainMenuScreen> createState() => _MainMenuScreenState();
}

class _MainMenuScreenState extends State<MainMenuScreen> {
  AppServices get s => widget.services;

  Future<void> _open(Widget screen) async {
    _tap(s);
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    setState(() {}); // refresh coins/best after returning
  }

  @override
  Widget build(BuildContext context) {
    final d = s.storage.data;
    return BackgroundScaffold(
      image: AssetPaths.uiMainMenu,
      showBack: false,
      child: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(
                AssetPaths.uiAppIcon,
                height: 120,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(height: 120),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'TEMPLE ESCAPE: LOST RELIC',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFFFFD54F),
                fontSize: 26,
                fontWeight: FontWeight.bold,
                shadows: [Shadow(blurRadius: 8, color: Colors.black)],
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                StatChip(icon: Icons.monetization_on, value: '${d.totalCoins}'),
                StatChip(
                  icon: Icons.diamond,
                  value: '${d.totalGems}',
                  color: Colors.lightBlueAccent,
                ),
                StatChip(
                  icon: Icons.emoji_events,
                  value: 'Best ${d.bestScore}',
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Static main-menu buttons (dynamic buttons live at the
            // bottom of the Leaderboard screen instead).
            GameButton(
              label: 'PLAY',
              icon: Icons.play_arrow,
              color: const Color(0xFFEF6C00),
              fontSize: 26,
              onPressed: () => _open(GameScreen(services: s)),
            ),
            GameButton(
              label: 'LEADERBOARD',
              icon: Icons.emoji_events,
              color: const Color(0xFFF9A825),
              onPressed: () => _open(LeaderboardScreen(services: s)),
            ),
            GameButton(
              label: 'SHOP',
              icon: Icons.storefront,
              color: const Color(0xFF2E7D32),
              onPressed: () => _open(ShopScreen(services: s)),
            ),
            GameButton(
              label: 'Characters',
              icon: Icons.person,
              onPressed: () => _open(CharacterSelectScreen(services: s)),
            ),
            GameButton(
              label: 'Missions',
              icon: Icons.flag,
              onPressed: () => _open(MissionsScreen(services: s)),
            ),
            GameButton(
              label: 'Achievements',
              icon: Icons.military_tech,
              onPressed: () => _open(AchievementsScreen(services: s)),
            ),
            GameButton(
              label: s.storage.dailyRewardAvailable
                  ? 'Daily Reward (ready!)'
                  : 'Daily Reward',
              icon: Icons.card_giftcard,
              color: s.storage.dailyRewardAvailable
                  ? const Color(0xFFAD1457)
                  : const Color(0xFF2E7D32),
              onPressed: () => _open(DailyRewardScreen(services: s)),
            ),
            GameButton(
              label: 'AI Assistant',
              icon: Icons.smart_toy,
              color: const Color(0xFF6A1B9A),
              onPressed: () => _open(AiAssistantScreen(services: s)),
            ),
            GameButton(
              label: 'Settings',
              icon: Icons.settings,
              onPressed: () => _open(SettingsScreen(services: s)),
            ),
            const SizedBox(height: 10),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 28),
              child: Text(
                'Swipe ◀ ▶ lanes / TURN at corners · ▲ jump · ▼ slide\n'
                'Double-tap = Boost when power meter is full. '
                'Amber glow = jump, blue = slide, red = change lane.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              kBuildLabel,
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 18),
          ],
        ),
      ),
    );
  }
}

class CharacterSelectScreen extends StatefulWidget {
  const CharacterSelectScreen({
    super.key,
    required this.services,
    this.content,
  });
  final AppServices services;
  final DynamicContentService? content;

  @override
  State<CharacterSelectScreen> createState() => _CharacterSelectScreenState();
}

class _CharacterSelectScreenState extends State<CharacterSelectScreen> {
  AppServices get s => widget.services;
  late final DynamicContentService _content =
      widget.content ?? DynamicContentService();

  /// Unlockable AI character (4th slot, Workers AI sprites).
  static const int aiUnlockCoins = 500;
  static const int aiRegenerateCoins = 200;
  AiCharacter? _aiCharacter;
  bool _aiGenerating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final c in kCharacters) {
      precacheImage(AssetImage(c.portraitImage), context);
    }
  }

  @override
  void initState() {
    super.initState();
    _aiCharacter = AiCharacter.decode(s.storage.data.aiCharacterJson);
    if (s.storage.data.aiCharacterUnlocked && _aiCharacter == null) {
      _content.fetchUnlockedAiCharacter().then((c) {
        if (!mounted || c == null) return;
        s.storage.data.aiCharacterJson = c.encode();
        s.storage.save();
        setState(() => _aiCharacter = c);
      });
    }
  }

  /// Main three characters are STATIC: portrait comes synchronously from
  /// the character definition, keyed by character id so scrolling/swiping
  /// can never reuse another character's image element (girl showing the
  /// male explorer). AI generation is only for the unlockable character.
  Widget _portrait(CharacterDef c) {
    return ClipRRect(
      key: ValueKey('portrait-${c.id}'),
      borderRadius: BorderRadius.circular(14),
      child: Image.asset(
        c.portraitImage,
        key: ValueKey('portrait-image-${c.id}'),
        width: 92,
        height: 112,
        fit: BoxFit.cover,
        gaplessPlayback: false,
        errorBuilder: (_, __, ___) =>
            Container(width: 92, height: 112, color: Colors.brown),
      ),
    );
  }

  Future<void> _unlockAiCharacter({bool regenerate = false}) async {
    final d = s.storage.data;
    final cost = regenerate ? aiRegenerateCoins : aiUnlockCoins;
    if (!regenerate && d.aiCharacterUnlocked && _aiCharacter != null) {
      d.selectedCharacter = 'ai';
      await s.storage.save();
      setState(() {});
      return;
    }
    if (d.totalCoins < cost) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Need $cost coins — you have ${d.totalCoins}.')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          regenerate
              ? 'Generate new AI character?'
              : 'Unlock Mystery Explorer?',
        ),
        content: Text(
          regenerate
              ? 'Workers AI will generate a brand-new character and sprites for $cost coins. This replaces the current AI character.'
              : 'Workers AI will generate a brand-new character with portrait and running sprites for $cost coins. Generation can take a little while.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Generate · $cost coins'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _tap(s);
    // Reuse the pending request id on retry so the backend returns the
    // same generated batch and the player is charged only once.
    var requestId = d.aiCharacterPendingRequestId;
    if (requestId == null || d.aiCharacterChargedRequestId == requestId) {
      requestId = 'req-${DateTime.now().millisecondsSinceEpoch}-${d.totalRuns}';
      d.aiCharacterPendingRequestId = requestId;
      await s.storage.save();
    }
    setState(() => _aiGenerating = true);
    final character = await _content.unlockAiCharacter(requestId);
    if (!mounted) return;
    setState(() => _aiGenerating = false);
    if (character == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Generation failed — no coins charged. Check connection and retry.',
          ),
        ),
      );
      return;
    }
    if (d.aiCharacterChargedRequestId != requestId) {
      d.totalCoins -= cost;
      d.aiCharacterChargedRequestId = requestId;
    }
    d.aiCharacterUnlocked = true;
    d.aiCharacterJson = character.encode();
    d.aiCharacterPendingRequestId = null;
    d.unlockedCharacters.add('ai');
    d.selectedCharacter = 'ai';
    await s.storage.save();
    setState(() => _aiCharacter = character);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${character.name} generated and selected!')),
    );
  }

  Widget _aiCharacterCard() {
    final d = s.storage.data;
    final character = _aiCharacter;
    final unlocked = d.aiCharacterUnlocked && character != null;
    final portraitUrl = character == null
        ? ''
        : _content.absoluteUrl(character.spritePath('portrait'));
    final selected = d.selectedCharacter == 'ai';
    return Panel(
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 92,
              height: 112,
              child: unlocked && portraitUrl.isNotEmpty
                  ? Image.network(
                      portraitUrl,
                      fit: BoxFit.cover,
                      loadingBuilder: (_, child, progress) => progress == null
                          ? child
                          : Container(
                              color: Colors.black45,
                              child: const Center(
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFFFFD54F),
                                ),
                              ),
                            ),
                      errorBuilder: (_, __, ___) => Container(
                        color: Colors.black45,
                        child: const Icon(
                          Icons.auto_awesome,
                          color: Color(0xFFFFD54F),
                          size: 40,
                        ),
                      ),
                    )
                  : Container(
                      color: Colors.black45,
                      child: Icon(
                        unlocked ? Icons.auto_awesome : Icons.lock,
                        color: const Color(0xFFFFD54F),
                        size: 40,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  unlocked ? character.name : 'Mystery Explorer',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  unlocked
                      ? character.description
                      : 'A brand-new character generated by Workers AI — portrait and running sprites, only for you.',
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 8),
                if (_aiGenerating)
                  const Row(
                    children: [
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFFFFD54F),
                        ),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Generating character + sprites…',
                          style: TextStyle(color: Colors.white70),
                        ),
                      ),
                    ],
                  )
                else
                  Wrap(
                    spacing: 8,
                    children: [
                      ElevatedButton(
                        onPressed: () => unlocked
                            ? _unlockAiCharacter()
                            : _unlockAiCharacter(),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: selected
                              ? const Color(0xFFEF6C00)
                              : const Color(0xFF6A1B9A),
                          foregroundColor: Colors.white,
                        ),
                        child: Text(
                          selected
                              ? 'Selected ✓'
                              : unlocked
                              ? 'Select'
                              : 'Unlock · $aiUnlockCoins coins',
                        ),
                      ),
                      if (unlocked)
                        OutlinedButton(
                          onPressed: () => _unlockAiCharacter(regenerate: true),
                          child: const Text(
                            'New AI character · $aiRegenerateCoins',
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _createdCharacterCard(AiCharacter c) {
    final d = s.storage.data;
    final selected = d.selectedCharacter == c.selectionId;
    final url = _content.absoluteUrl(c.spritePath('portrait'));
    return Panel(
      key: ValueKey('created-character-${c.batchId}'),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 92,
              height: 112,
              child: url.isEmpty
                  ? Container(
                      color: Colors.black45,
                      child: const Icon(
                        Icons.auto_awesome,
                        color: Color(0xFFFFD54F),
                        size: 40,
                      ),
                    )
                  : Image.network(
                      url,
                      key: ValueKey('created-portrait-${c.batchId}'),
                      fit: BoxFit.cover,
                      gaplessPlayback: false,
                      errorBuilder: (_, __, ___) => Container(
                        color: Colors.black45,
                        child: const Icon(
                          Icons.auto_awesome,
                          color: Color(0xFFFFD54F),
                          size: 40,
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  c.description,
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ElevatedButton(
                      onPressed: () {
                        _tap(s);
                        d.selectedCharacter = c.selectionId;
                        s.storage.save();
                        setState(() {});
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: selected
                            ? const Color(0xFFEF6C00)
                            : const Color(0xFF2E7D32),
                        foregroundColor: Colors.white,
                      ),
                      child: Text(selected ? 'Selected ✓' : 'Select'),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        final list = AiCharacter.decodeList(
                          d.createdAiCharactersJson,
                        )..removeWhere((e) => e.batchId == c.batchId);
                        d.createdAiCharactersJson = AiCharacter.encodeList(
                          list,
                        );
                        if (selected) d.selectedCharacter = 'boy';
                        s.storage.save();
                        setState(() {});
                      },
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _choose(CharacterDef c) {
    _tap(s);
    final d = s.storage.data;
    if (d.unlockedCharacters.contains(c.id)) {
      d.selectedCharacter = c.id;
      s.storage.save();
      setState(() {});
      return;
    }
    if (d.totalCoins >= c.price) {
      d.totalCoins -= c.price;
      d.unlockedCharacters.add(c.id);
      d.selectedCharacter = c.id;
      s.storage.save();
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${c.name} unlocked and selected!')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Need ${c.price} coins — you have ${d.totalCoins}.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = s.storage.data;
    return BackgroundScaffold(
      image: AssetPaths.uiCharacterSelect,
      title: 'Characters',
      child: ListView(
        children: [
          Center(
            child: StatChip(
              icon: Icons.monetization_on,
              value: '${d.totalCoins} coins',
            ),
          ),
          for (final c in kCharacters)
            Panel(
              key: ValueKey('character-${c.id}'),
              child: Row(
                children: [
                  _portrait(c),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          c.description,
                          style: const TextStyle(color: Colors.white70),
                        ),
                        const SizedBox(height: 8),
                        ElevatedButton(
                          onPressed: () => _choose(c),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: d.selectedCharacter == c.id
                                ? const Color(0xFFEF6C00)
                                : const Color(0xFF2E7D32),
                            foregroundColor: Colors.white,
                          ),
                          child: Text(
                            d.selectedCharacter == c.id
                                ? 'Selected ✓'
                                : d.unlockedCharacters.contains(c.id)
                                ? 'Select'
                                : 'Unlock · ${c.price} coins',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          _aiCharacterCard(),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 14, 24, 4),
            child: Text(
              'My AI Characters',
              style: TextStyle(
                color: Color(0xFFFFD54F),
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
            child: ElevatedButton.icon(
              key: const ValueKey('create-character-ai'),
              onPressed: () async {
                _tap(s);
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CreateCharacterScreen(services: s),
                  ),
                );
                if (mounted) setState(() {});
              },
              icon: const Icon(Icons.auto_awesome),
              label: const Text('Create Character using AI'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6A1B9A),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          for (final c in AiCharacter.decodeList(
            s.storage.data.createdAiCharactersJson,
          ))
            _createdCharacterCard(c),
        ],
      ),
    );
  }
}

Color _rarityColor(String rarity) => switch (rarity) {
  'legendary' => const Color(0xFFFF9800),
  'epic' => const Color(0xFFBA68C8),
  'rare' => const Color(0xFF4FC3F7),
  _ => Colors.white54,
};

Widget _dynamicImage(
  DynamicContentService service,
  DynamicContentItem item,
  IconData fallbackIcon,
) {
  final url = service.absoluteImageUrl(item);
  final fallback = Container(
    width: 56,
    height: 56,
    decoration: BoxDecoration(
      color: Colors.black45,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _rarityColor(item.rarity)),
    ),
    child: Icon(fallbackIcon, color: const Color(0xFFFFD54F), size: 30),
  );
  if (url.isEmpty) return fallback;
  return ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: Image.network(
      url,
      width: 56,
      height: 56,
      fit: BoxFit.cover,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : fallback,
      errorBuilder: (_, __, ___) => fallback,
    ),
  );
}

Widget _dynamicHeader({
  required String label,
  required bool loading,
  required bool aiGenerated,
  required VoidCallback onRefresh,
}) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(24, 14, 16, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        if (loading)
          const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xFFFFD54F),
            ),
          )
        else
          Flexible(
            child: Text(
              aiGenerated ? 'AI generated' : 'Offline list',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ),
        IconButton(
          icon: const Icon(Icons.refresh, color: Colors.white70),
          tooltip: 'Generate fresh AI content',
          onPressed: loading ? null : onRefresh,
        ),
      ],
    ),
  );
}

Widget _rarityChip(DynamicContentItem item) => Container(
  constraints: const BoxConstraints(maxWidth: 92),
  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
  decoration: BoxDecoration(
    borderRadius: BorderRadius.circular(10),
    border: Border.all(color: _rarityColor(item.rarity)),
  ),
  child: Text(
    item.rarity.toUpperCase(),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: _rarityColor(item.rarity),
      fontSize: 10,
      fontWeight: FontWeight.bold,
    ),
  ),
);

mixin _DynamicContentState<T extends StatefulWidget> on State<T> {
  DynamicKind get dynamicKind;
  DynamicContentService get contentService;
  List<DynamicContentItem> items = const [];
  bool loadingContent = true;

  bool get aiGenerated => items.any((i) => i.source == 'ai');

  void initDynamicContent() {
    items = DynamicContentService.seedItems(dynamicKind);
    _load(refresh: false);
  }

  Future<void> _load({required bool refresh}) async {
    if (mounted) setState(() => loadingContent = true);
    final fetched = refresh
        ? await contentService.refresh(dynamicKind)
        : await contentService.fetch(dynamicKind);
    if (!mounted) return;
    setState(() {
      items = fetched;
      loadingContent = false;
    });
  }

  void refreshDynamicContent() => _load(refresh: true);
}

class CreateCharacterScreen extends StatefulWidget {
  const CreateCharacterScreen({
    super.key,
    required this.services,
    this.content,
  });
  final AppServices services;
  final DynamicContentService? content;
  @override
  State<CreateCharacterScreen> createState() => _CreateCharacterScreenState();
}

class _CreateCharacterScreenState extends State<CreateCharacterScreen> {
  static const int createCoins = 300;
  final _prompt = TextEditingController();
  final _name = TextEditingController();
  bool _generating = false;
  String _error = '';

  @override
  void dispose() {
    _prompt.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final s = widget.services;
    final d = s.storage.data;
    final prompt = _prompt.text.trim();
    if (prompt.length < 8) {
      setState(
        () => _error =
            'Describe your character first, e.g. "blue hair pirate girl with red jacket".',
      );
      return;
    }
    if (d.totalCoins < createCoins) {
      setState(
        () => _error = 'Need $createCoins coins — you have ${d.totalCoins}.',
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create Character using AI?'),
        content: const Text(
          'Workers AI will generate portrait + running sprites from your description for $createCoins coins. Takes a little while.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Create · $createCoins coins'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _generating = true;
      _error = '';
    });
    final content = widget.content ?? DynamicContentService();
    final requestId =
        'req-${DateTime.now().millisecondsSinceEpoch}-${d.totalRuns}';
    final character = await content.createAiCharacter(
      prompt: prompt,
      name: _name.text.trim(),
      requestId: requestId,
    );
    if (!mounted) return;
    setState(() => _generating = false);
    if (character == null) {
      setState(
        () => _error =
            'Generation failed — no coins charged. Check connection and retry.',
      );
      return;
    }
    d.totalCoins -= createCoins;
    final list = AiCharacter.decodeList(d.createdAiCharactersJson)
      ..removeWhere((e) => e.batchId == character.batchId)
      ..insert(0, character);
    d.createdAiCharactersJson = AiCharacter.encodeList(list);
    d.selectedCharacter = character.selectionId;
    await s.storage.save();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${character.name} created and selected!')),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.services.storage.data;
    return BackgroundScaffold(
      image: AssetPaths.uiCharacterSelect,
      title: 'Create Character using AI',
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          StatChip(icon: Icons.monetization_on, value: '${d.totalCoins} coins'),
          const SizedBox(height: 16),
          const Text(
            'Describe your character',
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('create-character-prompt'),
            controller: _prompt,
            maxLines: 3,
            maxLength: 240,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              hintText:
                  'blue hair pirate girl with red jacket and gold earrings',
              hintStyle: TextStyle(color: Colors.white54),
              filled: true,
              fillColor: Colors.black54,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('create-character-name'),
            controller: _name,
            maxLength: 40,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              hintText: 'Name (optional)',
              hintStyle: TextStyle(color: Colors.white54),
              filled: true,
              fillColor: Colors.black54,
              border: OutlineInputBorder(),
            ),
          ),
          if (_error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(_error, style: const TextStyle(color: Colors.redAccent)),
          ],
          const SizedBox(height: 18),
          ElevatedButton.icon(
            key: const ValueKey('create-character-submit'),
            onPressed: _generating ? null : _create,
            icon: _generating
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome),
            label: Text(
              _generating
                  ? 'Generating character + sprites…'
                  : 'Create · $createCoins coins',
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF6A1B9A),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
          ),
        ],
      ),
    );
  }
}

class ShopScreen extends StatefulWidget {
  const ShopScreen({super.key, required this.services, this.content});
  final AppServices services;
  final DynamicContentService? content;

  @override
  State<ShopScreen> createState() => _ShopScreenState();
}

class _ShopScreenState extends State<ShopScreen>
    with _DynamicContentState<ShopScreen> {
  AppServices get s => widget.services;
  late final DynamicContentService _content =
      widget.content ?? DynamicContentService();

  @override
  DynamicKind get dynamicKind => DynamicKind.shop;
  @override
  DynamicContentService get contentService => _content;

  @override
  void initState() {
    super.initState();
    initDynamicContent();
  }

  void _buyItem(DynamicContentItem item) {
    _tap(s);
    final d = s.storage.data;
    if (d.purchasedUpgrades.contains(item.localKey)) return;
    if (d.totalCoins < item.priceCoins || d.totalGems < item.priceGems) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Need ${item.priceCoins} coins'
            '${item.priceGems > 0 ? ' + ${item.priceGems} gems' : ''} — '
            'you have ${d.totalCoins} coins, ${d.totalGems} gems.',
          ),
        ),
      );
      return;
    }
    d.totalCoins -= item.priceCoins;
    d.totalGems -= item.priceGems;
    d.purchasedUpgrades.add(item.localKey);
    s.storage.save();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final d = s.storage.data;
    return BackgroundScaffold(
      image: AssetPaths.uiShop,
      title: 'Shop',
      child: ListView(
        children: [
          Center(
            child: Wrap(
              spacing: 8,
              children: [
                StatChip(
                  icon: Icons.monetization_on,
                  value: '${d.totalCoins} coins',
                ),
                StatChip(icon: Icons.diamond, value: '${d.totalGems} gems'),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 14, 24, 4),
            child: Text(
              'Characters',
              style: TextStyle(
                color: Color(0xFFFFD54F),
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          for (final c in kCharacters.where((c) => c.price > 0))
            Panel(
              key: ValueKey('shop-character-${c.id}'),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.asset(
                    c.portraitImage,
                    key: ValueKey('shop-portrait-image-${c.id}'),
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.person, color: Colors.white),
                  ),
                ),
                title: Text(
                  c.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white),
                ),
                subtitle: Text(
                  d.unlockedCharacters.contains(c.id)
                      ? 'Unlocked'
                      : '${c.price} coins',
                  style: const TextStyle(color: Colors.white70),
                ),
                trailing: ElevatedButton(
                  onPressed: d.unlockedCharacters.contains(c.id)
                      ? null
                      : () {
                          _tap(s);
                          if (d.totalCoins >= c.price) {
                            d.totalCoins -= c.price;
                            d.unlockedCharacters.add(c.id);
                            s.storage.save();
                            setState(() {});
                          } else {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Not enough coins.'),
                              ),
                            );
                          }
                        },
                  child: Text(
                    d.unlockedCharacters.contains(c.id) ? 'Owned' : 'Buy',
                  ),
                ),
              ),
            ),
          _dynamicHeader(
            label: 'Upgrades & Treasures',
            loading: loadingContent,
            aiGenerated: aiGenerated,
            onRefresh: refreshDynamicContent,
          ),
          for (final item in items)
            Panel(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _dynamicImage(_content, item, Icons.upgrade),
                title: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Text(
                        item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                    _rarityChip(item),
                  ],
                ),
                subtitle: Text(
                  '${item.description}\n${item.priceCoins} coins'
                  '${item.priceGems > 0 ? ' + ${item.priceGems} gems' : ''}',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70),
                ),
                isThreeLine: true,
                trailing: ElevatedButton(
                  onPressed: d.purchasedUpgrades.contains(item.localKey)
                      ? null
                      : () => _buyItem(item),
                  child: Text(
                    d.purchasedUpgrades.contains(item.localKey)
                        ? 'Owned'
                        : 'Buy',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class MissionsScreen extends StatefulWidget {
  const MissionsScreen({super.key, required this.services, this.content});
  final AppServices services;
  final DynamicContentService? content;

  @override
  State<MissionsScreen> createState() => _MissionsScreenState();
}

class _MissionsScreenState extends State<MissionsScreen>
    with _DynamicContentState<MissionsScreen> {
  AppServices get s => widget.services;
  late final DynamicContentService _content =
      widget.content ?? DynamicContentService();

  @override
  DynamicKind get dynamicKind => DynamicKind.mission;
  @override
  DynamicContentService get contentService => _content;

  @override
  void initState() {
    super.initState();
    initDynamicContent();
  }

  @override
  Widget build(BuildContext context) {
    final d = s.storage.data;
    return BackgroundScaffold(
      image: AssetPaths.uiMissions,
      title: 'Missions',
      child: ListView(
        children: [
          _dynamicHeader(
            label: 'Temple Missions',
            loading: loadingContent,
            aiGenerated: aiGenerated,
            onRefresh: refreshDynamicContent,
          ),
          for (final m in items)
            Builder(
              builder: (context) {
                final progress = m.progressOf(d);
                final done = m.isComplete(d);
                final claimed = d.claimedMissions.contains(m.localKey);
                return Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          _dynamicImage(_content, m, Icons.flag),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  m.description,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                              ],
                            ),
                          ),
                          _rarityChip(m),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: m.targetValue <= 0
                            ? 0
                            : (progress / m.targetValue).clamp(0, 1).toDouble(),
                        backgroundColor: Colors.white24,
                        color: const Color(0xFFFFD54F),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(
                            '$progress / ${m.targetValue}',
                            style: const TextStyle(color: Colors.white70),
                          ),
                          StatChip(
                            icon: Icons.monetization_on,
                            value:
                                '+${m.rewardCoins}${m.rewardGems > 0 ? ' +${m.rewardGems}💎' : ''}',
                          ),
                          ElevatedButton(
                            onPressed: done && !claimed
                                ? () {
                                    _tap(s);
                                    d.claimedMissions.add(m.localKey);
                                    d.totalCoins += m.rewardCoins;
                                    d.totalGems += m.rewardGems;
                                    s.storage.save();
                                    setState(() {});
                                  }
                                : null,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              claimed ? 'Claimed ✓' : 'Claim',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class AchievementsScreen extends StatefulWidget {
  const AchievementsScreen({super.key, required this.services, this.content});
  final AppServices services;
  final DynamicContentService? content;

  @override
  State<AchievementsScreen> createState() => _AchievementsScreenState();
}

class _AchievementsScreenState extends State<AchievementsScreen>
    with _DynamicContentState<AchievementsScreen> {
  AppServices get s => widget.services;
  late final DynamicContentService _content =
      widget.content ?? DynamicContentService();

  @override
  DynamicKind get dynamicKind => DynamicKind.achievement;
  @override
  DynamicContentService get contentService => _content;

  @override
  void initState() {
    super.initState();
    initDynamicContent();
  }

  @override
  Widget build(BuildContext context) {
    final d = s.storage.data;
    return BackgroundScaffold(
      image: AssetPaths.uiAchievements,
      title: 'Achievements',
      child: ListView(
        children: [
          _dynamicHeader(
            label: 'Temple Achievements',
            loading: loadingContent,
            aiGenerated: aiGenerated,
            onRefresh: refreshDynamicContent,
          ),
          for (final a in items)
            Builder(
              builder: (context) {
                final progress = a.progressOf(d);
                final unlocked = a.isComplete(d);
                final claimed = d.claimedAchievements.contains(a.localKey);
                return Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: _dynamicImage(
                          _content,
                          a,
                          unlocked ? Icons.emoji_events : Icons.lock,
                        ),
                        title: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 150),
                              child: Text(
                                a.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                            _rarityChip(a),
                          ],
                        ),
                        subtitle: Text(
                          '${a.description}\n$progress / ${a.targetValue} · ${unlocked ? 'Unlocked' : 'Locked'}',
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70),
                        ),
                        isThreeLine: true,
                      ),
                      LinearProgressIndicator(
                        value: a.targetValue <= 0
                            ? 0
                            : (progress / a.targetValue).clamp(0, 1).toDouble(),
                        backgroundColor: Colors.white24,
                        color: const Color(0xFFFFD54F),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          StatChip(
                            icon: Icons.monetization_on,
                            value:
                                '+${a.rewardCoins}${a.rewardGems > 0 ? ' +${a.rewardGems}💎' : ''}',
                          ),
                          ElevatedButton(
                            onPressed: unlocked && !claimed
                                ? () {
                                    _tap(s);
                                    d.claimedAchievements.add(a.localKey);
                                    d.totalCoins += a.rewardCoins;
                                    d.totalGems += a.rewardGems;
                                    s.storage.save();
                                    setState(() {});
                                  }
                                : null,
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              claimed ? 'Claimed ✓' : 'Claim',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({
    super.key,
    required this.services,
    this.backend,
    this.content,
  });
  final AppServices services;
  final GameBackendService? backend;
  final DynamicContentService? content;
  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  AppServices get s => widget.services;
  late final DynamicContentService _content =
      widget.content ?? DynamicContentService();

  List<LeaderboardEntry>? _remote;
  bool _loading = true;
  bool _refreshing = false;

  // Dynamic bottom buttons: seed shows instantly, the AI-generated
  // batch (label/subtitle/badge/colour/image) swaps in when ready.
  List<DynamicContentItem> _buttons = DynamicContentService.normalizeMenu(
    DynamicContentService.seedItems(DynamicKind.menu),
  );

  @override
  void initState() {
    super.initState();
    _load();
    _loadButtons();
  }

  Future<void> _load() async {
    final backend =
        widget.backend ?? GameBackendService(widget.services.storage);
    final rows = await backend.fetchLeaderboard();
    if (!mounted) return;
    setState(() {
      _remote = (rows != null && rows.isNotEmpty) ? rows : null;
      _loading = false;
    });
  }

  Future<void> _loadButtons() async {
    final items = await _content.fetchMenu();
    if (!mounted) return;
    setState(() => _buttons = items);
  }

  Future<void> _refreshAll() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _loading = true;
    });
    await Future.wait([_load(), _loadButtons()]);
    if (!mounted) return;
    setState(() => _refreshing = false);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    _load(); // scores may have changed after a run / shop visit
  }

  void _onButton(String action) {
    _tap(s);
    switch (action) {
      case 'shop':
        _open(ShopScreen(services: s));
      case 'refresh':
        _refreshAll();
      default: // play
        _open(GameScreen(services: s));
    }
  }

  Color _buttonColor(DynamicContentItem item) {
    final hex = item.themeColor.replaceFirst('#', '');
    final value = int.tryParse(hex, radix: 16);
    if (value != null && hex.length == 6) return Color(0xFF000000 | value);
    return switch (item.action) {
      'shop' => const Color(0xFF2E7D32),
      'refresh' => const Color(0xFF1565C0),
      _ => const Color(0xFFEF6C00),
    };
  }

  Widget _bottomButton(DynamicContentItem item) {
    final fallbackIcon = switch (item.action) {
      'shop' => Icons.storefront,
      'refresh' => Icons.refresh,
      _ => Icons.play_arrow,
    };
    final fallbackAsset = switch (item.action) {
      'shop' => AssetPaths.uiShop,
      'refresh' => AssetPaths.uiLeaderboard,
      _ => AssetPaths.uiAppIcon,
    };
    Widget fallbackThumb() => ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: Image.asset(
        fallbackAsset,
        width: 34,
        height: 34,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: 34,
          height: 34,
          color: Colors.black45,
          child: Icon(fallbackIcon, color: Colors.white, size: 20),
        ),
      ),
    );
    final url = _content.absoluteImageUrl(item);
    final thumb = url.isEmpty
        ? fallbackThumb()
        : ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Image.network(
              url,
              width: 34,
              height: 34,
              fit: BoxFit.cover,
              loadingBuilder: (_, child, progress) =>
                  progress == null ? child : fallbackThumb(),
              errorBuilder: (_, __, ___) => fallbackThumb(),
            ),
          );
    final isRefresh = item.action == 'refresh';
    return Expanded(
      child: SizedBox(
        height: 96,
        child: ElevatedButton(
          onPressed: isRefresh && _refreshing
              ? null
              : () => _onButton(item.action),
          style: ElevatedButton.styleFrom(
            backgroundColor: _buttonColor(item),
            foregroundColor: Colors.white,
            disabledBackgroundColor: _buttonColor(item).withValues(alpha: 0.6),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Color(0xFFFFD54F), width: 1.5),
            ),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isRefresh && _refreshing)
                      const SizedBox(
                        width: 34,
                        height: 34,
                        child: Padding(
                          padding: EdgeInsets.all(7),
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        ),
                      )
                    else
                      thumb,
                    const SizedBox(height: 4),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (item.description.isNotEmpty)
                      Text(
                        item.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Colors.white70,
                        ),
                      ),
                  ],
                ),
              ),
              if (item.badge.isNotEmpty)
                Positioned(
                  top: -2,
                  right: -2,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 64),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: const Color(0xFFFFD54F)),
                      ),
                      child: Text(
                        item.badge.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFFFD54F),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Pinned dynamic button bar — always visible at the bottom of the
  /// Leaderboard screen, never scrolls away with the scores.
  Widget _bottomBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        border: const Border(
          top: BorderSide(color: Color(0xFFFFD54F), width: 1),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _buttons.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            _bottomButton(_buttons[i]),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final local = widget.services.storage.data.topScores;
    final remote = _remote;
    return BackgroundScaffold(
      image: AssetPaths.uiLeaderboard,
      title: 'Leaderboard',
      child: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: Color(0xFFFFD54F)),
                  )
                : ListView(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          remote != null
                              ? 'Global leaderboard (backend)'
                              : 'Your top scores on this device (backend offline)',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ),
                      if (remote != null)
                        for (final e in remote)
                          Panel(
                            child: Row(
                              children: [
                                Text(
                                  '#${e.rank}',
                                  style: const TextStyle(
                                    color: Color(0xFFFFD54F),
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                const Icon(
                                  Icons.emoji_events,
                                  color: Colors.amber,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    e.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                    ),
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    '${e.highScore} points',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.end,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                      else if (local.isEmpty)
                        const Panel(
                          child: Text(
                            'No runs yet — play your first run to set a score!',
                            style: TextStyle(color: Colors.white),
                          ),
                        )
                      else
                        for (var i = 0; i < local.length; i++)
                          Panel(
                            child: Row(
                              children: [
                                Text(
                                  '#${i + 1}',
                                  style: const TextStyle(
                                    color: Color(0xFFFFD54F),
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                const Icon(
                                  Icons.emoji_events,
                                  color: Colors.amber,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${local[i]} points',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
          ),
          _bottomBar(),
        ],
      ),
    );
  }
}

class DailyRewardScreen extends StatefulWidget {
  const DailyRewardScreen({super.key, required this.services});
  final AppServices services;

  @override
  State<DailyRewardScreen> createState() => _DailyRewardScreenState();
}

class _DailyRewardScreenState extends State<DailyRewardScreen> {
  AppServices get s => widget.services;
  String _message = '';

  @override
  Widget build(BuildContext context) {
    final d = s.storage.data;
    final available = s.storage.dailyRewardAvailable;
    return BackgroundScaffold(
      image: AssetPaths.uiDailyReward,
      title: 'Daily Reward',
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Panel(
            child: Column(
              children: [
                const Icon(
                  Icons.card_giftcard,
                  size: 72,
                  color: Color(0xFFFFD54F),
                ),
                const SizedBox(height: 12),
                Text(
                  'Streak: ${d.dailyStreak} day(s)',
                  style: const TextStyle(color: Colors.white, fontSize: 18),
                ),
                const SizedBox(height: 6),
                Text(
                  available
                      ? 'Your daily treasure is ready!'
                      : 'Already claimed today. Come back tomorrow!',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
                if (_message.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    _message,
                    style: const TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 17,
                    ),
                  ),
                ],
              ],
            ),
          ),
          GameButton(
            label: available ? 'Claim Reward' : 'Claimed ✓',
            icon: Icons.redeem,
            onPressed: available
                ? () async {
                    _tap(s);
                    final reward = await s.storage.claimDailyReward();
                    if (mounted) {
                      setState(() => _message = '+$reward coins added!');
                    }
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.services});
  final AppServices services;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppServices get s => widget.services;

  Widget _toggle(
    String title,
    IconData icon,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return Panel(
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: Icon(icon, color: const Color(0xFFFFD54F)),
        title: Text(
          title,
          style: const TextStyle(color: Colors.white, fontSize: 17),
        ),
        value: value,
        onChanged: (v) {
          onChanged(v);
          s.storage.save();
          setState(() {});
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = s.storage.data;
    return BackgroundScaffold(
      image: AssetPaths.uiSettings,
      title: 'Settings',
      child: ListView(
        children: [
          _toggle(
            'Sound Effects',
            Icons.volume_up,
            d.soundOn,
            (v) => d.soundOn = v,
          ),
          _toggle('Music', Icons.music_note, d.musicOn, (v) {
            d.musicOn = v;
            s.audio.applyMusicSetting();
          }),
          _toggle(
            'Vibration',
            Icons.vibration,
            d.vibrationOn,
            (v) => d.vibrationOn = v,
          ),
          const Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'How to play',
                  style: TextStyle(
                    color: Color(0xFFFFD54F),
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 8),
                Text(
                  '• Swipe left/right: change lane — and TURN at corners! '
                  'The path bends; swipe the arrow way. Missing a turn '
                  'or a gap drops you to a lower ledge (never death). '
                  'Forks accept either way.\n'
                  '• Swipe up / tap: jump (amber glow, gaps, zipline rope)\n'
                  '• Swipe down: slide (blue glow, mine-cart beams)\n'
                  '• Red glow obstacles: change lane!\n'
                  '• Double-tap: Boost when the power meter is full '
                  '(invincible surge, smashes obstacles). Keyboard B.\n'
                  '• Coins fill the bonus meter: full = bonus points and '
                  'score multiplier up (x1 to x10).\n'
                  '• The guardian is the MAIN enemy — only his attack '
                  'kills. Stumbling never kills: it brings him close '
                  'behind you, then he telegraphs a sudden attack at '
                  'your lane. Change lane or jump to dodge it! Shield, '
                  'invincibility or Boost blocks him.\n'
                  '• Enemy guardians in the Interior/Night scenes only '
                  'make you stumble — dodge or jump over them.\n'
                  '• Special sections: zipline (jump to grab), water slide '
                  '(steer around rocks), mine cart (duck beams, lean at '
                  'forks).\n'
                  '• Keyboard: arrows/WASD, Space jump, B boost, P/Esc pause.',
                  style: TextStyle(color: Colors.white70, height: 1.45),
                ),
              ],
            ),
          ),
          Panel(
            child: Text(
              'Temple Escape: Lost Relic · $kBuildLabel\nBest score ${d.bestScore} · Runs ${d.totalRuns} · '
              'Obstacles dodged ${d.totalObstaclesDodged}',
              style: const TextStyle(color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}

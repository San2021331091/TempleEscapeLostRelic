import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../game/asset_paths.dart';
import '../game/swipe_detector.dart';
import '../game/temple_game.dart';
import '../services/game_backend_service.dart';
import '../widgets/common.dart';
import 'menu_screens.dart';

/// Gameplay screen: Flame canvas + Flutter HUD, pause and game-over
/// overlays, swipe + keyboard input, and app-lifecycle pausing.
class GameScreen extends StatefulWidget {
  const GameScreen({super.key, required this.services});
  final AppServices services;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late final TempleGame _game;
  final FocusNode _focusNode = FocusNode();
  bool _paused = false;
  RunResult? _pendingResult; // recorded only when the run truly ends
  bool _isNewBest = false;
  final SwipeDetector _swipes = SwipeDetector();
  Offset _pointerDownPos = Offset.zero;

  AppServices get s => widget.services;
  static const int reviveCost = 50;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _game = TempleGame(
      storage: s.storage,
      audio: s.audio,
      onGameOver: (result) {
        if (s.storage.data.vibrationOn) HapticFeedback.heavyImpact();
        setState(() {
          _pendingResult = result;
          _isNewBest = result.score > s.storage.data.bestScore;
        });
      },
    );
    s.audio.startMusic();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      if (_pendingResult == null && !_paused) _setPaused(true);
      s.audio.pauseMusic();
    } else if (state == AppLifecycleState.resumed) {
      // Always re-ensure music on return to foreground. The old
      // `if (!_paused)` gate meant lifecycle auto-pause (which sets
      // _paused) permanently silenced the music.
      s.audio.resumeMusic();
    }
  }

  void _setPaused(bool paused) {
    _swipes.reset();
    setState(() => _paused = paused);
    _game.setPaused(paused);
    if (paused) {
      s.audio.pauseMusic();
    } else {
      s.audio.resumeMusic();
      _focusNode.requestFocus();
    }
  }

  void _recordPending() {
    final r = _pendingResult;
    if (r == null) return;
    s.storage.recordRun(
      score: r.score,
      distance: r.distance,
      coins: r.coins,
      gems: r.gems,
      obstaclesDodged: r.obstaclesDodged,
    );
    // Best-effort backend sync (Hono/Drizzle); local record above is
    // already saved, so offline play is unaffected.
    final backend = GameBackendService(s.storage);
    backend
        .submitRun(
          RunSubmission(
            score: r.score,
            distanceM: r.distance,
            coins: r.coins,
            gems: r.gems,
            character: r.character,
            environmentReached: r.environmentReached,
            deathReason: r.deathReason,
            multiplierMax: r.multiplierMax,
            durationSec: r.durationSec,
          ),
        )
        .then((_) => backend.syncProgress())
        .catchError((_) => false);
    _pendingResult = null;
  }

  void _restart() {
    s.audio.button();
    _recordPending();
    setState(() {
      _paused = false;
      _isNewBest = false;
    });
    _game.startRun();
    s.audio.resumeMusic();
    _focusNode.requestFocus();
  }

  void _toMenu() {
    s.audio.button();
    _recordPending();
    Navigator.of(context).pop();
  }

  void _revive() {
    final d = s.storage.data;
    if (!_game.canRevive) return;
    if (d.totalCoins < reviveCost) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Revive costs $reviveCost coins — you have ${d.totalCoins}.',
          ),
        ),
      );
      return;
    }
    d.totalCoins -= reviveCost;
    s.storage.save();
    s.audio.powerUp();
    s.audio.resumeMusic();
    setState(() => _pendingResult = null);
    _game.revive();
    _focusNode.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.keyA) {
      _game.swipeLeft();
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.keyD) {
      _game.swipeRight();
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.keyW ||
        key == LogicalKeyboardKey.space) {
      _game.swipeUp();
    } else if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.keyS) {
      _game.swipeDown();
    } else if (key == LogicalKeyboardKey.keyB) {
      _game.tryActivateBoost();
    } else if (key == LogicalKeyboardKey.keyP ||
        key == LogicalKeyboardKey.escape) {
      if (_pendingResult == null) _setPaused(!_paused);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // Raw pointer input (no gesture arena): a Listener sees every pointer
  // event even over the Flame canvas/HUD, so swipes can't be eaten by a
  // competing recognizer. Pause button and overlays keep working because
  // the Listener is translucent and we guard their areas/state here.
  bool get _inputBlocked => _paused || _pendingResult != null;

  bool _inPauseArea(Offset pos) {
    final width = MediaQuery.sizeOf(context).width;
    return pos.dx > width - 84 && pos.dy < 110;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_inputBlocked || _inPauseArea(event.localPosition)) return;
    _pointerDownPos = event.localPosition;
    _swipes.pointerDown(
      event.pointer,
      event.localPosition.dx,
      event.localPosition.dy,
      event.timeStamp.inMilliseconds,
    );
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_inputBlocked) return;
    final direction = _swipes.pointerMove(
      event.pointer,
      event.localPosition.dx,
      event.localPosition.dy,
    );
    switch (direction) {
      case SwipeDirection.left:
        _game.swipeLeft();
      case SwipeDirection.right:
        _game.swipeRight();
      case SwipeDirection.up:
        _game.swipeUp();
      case SwipeDirection.down:
        _game.swipeDown();
      case null:
        break;
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    final result = _swipes.pointerUpResult(
      event.pointer,
      event.localPosition.dx,
      event.localPosition.dy,
      event.timeStamp.inMilliseconds,
    );
    if (_inputBlocked || _pointerDownPos.dy < 110) return;
    switch (result) {
      case TapResult.tap:
        // Tap = jump fallback (fires immediately, no double-tap delay).
        _game.swipeUp();
      case TapResult.doubleTap:
        // Second tap spends a full power meter on Boost; if the meter
        // is not full it simply jumps again.
        if (!_game.tryActivateBoost()) _game.swipeUp();
      case TapResult.none:
        break;
    }
  }

  void _onPointerCancel(PointerCancelEvent event) {
    _swipes.pointerCancel(event.pointer);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GameWidget(game: _game),
              _buildHud(),
              if (_paused && _pendingResult == null) _buildPauseOverlay(),
              if (_pendingResult != null) _buildGameOverOverlay(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHud() {
    return SafeArea(
      child: ValueListenableBuilder<HudState>(
        valueListenable: _game.hud,
        builder: (context, hud, _) {
          return Stack(
            children: [
              Positioned(
                top: 8,
                left: 10,
                right: 10,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${hud.score}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.bold,
                              shadows: [
                                Shadow(blurRadius: 6, color: Colors.black),
                              ],
                            ),
                          ),
                          Text(
                            '${hud.distance} m · ${hud.environmentName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 6),
                          // Guardian proximity meter (main enemy: only his attack kills)
                          Row(
                            children: [
                              const Icon(
                                Icons.pets,
                                color: Colors.orangeAccent,
                                size: 18,
                              ),
                              const SizedBox(width: 4),
                              SizedBox(
                                width: 72,
                                child: LinearProgressIndicator(
                                  value: (hud.monkeyDistance / 3)
                                      .clamp(0, 1)
                                      .toDouble(),
                                  backgroundColor: Colors.white24,
                                  color: hud.chaseClose
                                      ? Colors.redAccent
                                      : Colors.greenAccent,
                                ),
                              ),
                              if (hud.chaseClose)
                                Padding(
                                  padding: const EdgeInsets.only(left: 4),
                                  child: Text(
                                    hud.guardianTelegraph ? 'DODGE!' : 'CLOSE!',
                                    style: const TextStyle(
                                      color: Colors.redAccent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          // Bonus meter + multiplier
                          Row(
                            children: [
                              const Icon(
                                Icons.star,
                                color: Color(0xFFFFD54F),
                                size: 18,
                              ),
                              const SizedBox(width: 4),
                              SizedBox(
                                width: 72,
                                child: LinearProgressIndicator(
                                  value: (hud.bonusMeter / 100)
                                      .clamp(0, 1)
                                      .toDouble(),
                                  backgroundColor: Colors.white24,
                                  color: const Color(0xFFFFD54F),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(left: 4),
                                child: Text(
                                  'x${hud.multiplier}',
                                  style: const TextStyle(
                                    color: Color(0xFFFFD54F),
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          // Power meter (double-tap Boost)
                          Row(
                            children: [
                              const Icon(
                                Icons.bolt,
                                color: Colors.cyanAccent,
                                size: 18,
                              ),
                              const SizedBox(width: 4),
                              SizedBox(
                                width: 72,
                                child: LinearProgressIndicator(
                                  value: (hud.powerMeter / 100)
                                      .clamp(0, 1)
                                      .toDouble(),
                                  backgroundColor: Colors.white24,
                                  color: hud.boostReady
                                      ? Colors.greenAccent
                                      : Colors.cyanAccent,
                                ),
                              ),
                              if (hud.boostActive)
                                const Padding(
                                  padding: EdgeInsets.only(left: 4),
                                  child: Text(
                                    'BOOST!',
                                    style: TextStyle(
                                      color: Colors.greenAccent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatChip(
                              icon: Icons.monetization_on,
                              value: '${hud.coins}',
                            ),
                            const SizedBox(width: 6),
                            StatChip(
                              icon: Icons.diamond,
                              value: '${hud.gems}',
                              color: Colors.lightBlueAccent,
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              icon: const Icon(
                                Icons.pause_circle_filled,
                                color: Colors.white,
                                size: 34,
                              ),
                              onPressed: _pendingResult == null
                                  ? () => _setPaused(true)
                                  : null,
                            ),
                          ],
                        ),
                        for (final e in hud.activePowerUps.entries)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: StatChip(
                              icon: Icons.bolt,
                              value: e.value > 0
                                  ? '${e.key} ${e.value.toStringAsFixed(0)}s'
                                  : e.key,
                              color: Colors.greenAccent,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (hud.turnDirection != 0)
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        hud.turnIsFork
                            ? Icons.call_split
                            : hud.turnDirection < 0
                            ? Icons.keyboard_double_arrow_left
                            : Icons.keyboard_double_arrow_right,
                        color: const Color(0xFFFFD54F),
                        size: 96,
                      ),
                      Text(
                        hud.turnIsFork ? 'FORK! Either way!' : 'TURN!',
                        style: const TextStyle(
                          color: Color(0xFFFFD54F),
                          fontSize: 30,
                          fontWeight: FontWeight.bold,
                          shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                        ),
                      ),
                    ],
                  ),
                ),
              if (hud.boostReady && !hud.boostActive)
                const Positioned(
                  bottom: 64,
                  left: 16,
                  right: 16,
                  child: Text(
                    'Double-tap: BOOST READY!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.greenAccent,
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                    ),
                  ),
                ),
              if (hud.sectionName.isNotEmpty)
                Positioned(
                  top: 110,
                  left: 16,
                  right: 16,
                  child: Text(
                    hud.sectionName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.cyanAccent,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                    ),
                  ),
                ),
              if (hud.message.isNotEmpty)
                Positioned(
                  bottom: 28,
                  left: 16,
                  right: 16,
                  child: Text(
                    hud.message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _overlayShell({required String image, required Widget child}) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          image,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(color: Colors.black87),
        ),
        Container(color: Colors.black.withValues(alpha: 0.55)),
        SafeArea(child: SingleChildScrollView(child: child)),
      ],
    );
  }

  Widget _buildPauseOverlay() {
    return _overlayShell(
      image: AssetPaths.uiPauseMenu,
      child: Column(
        children: [
          const SizedBox(height: 60),
          const Text(
            'PAUSED',
            style: TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 38,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 24),
          GameButton(
            label: 'Resume',
            icon: Icons.play_arrow,
            onPressed: () => _setPaused(false),
          ),
          GameButton(
            label: 'Restart',
            icon: Icons.refresh,
            onPressed: _restart,
          ),
          GameButton(
            label: 'Settings',
            icon: Icons.settings,
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => SettingsScreen(services: s)),
              );
              if (mounted) setState(() {});
            },
          ),
          GameButton(label: 'Main Menu', icon: Icons.home, onPressed: _toMenu),
        ],
      ),
    );
  }

  Widget _buildGameOverOverlay() {
    final r = _pendingResult!;
    final d = s.storage.data;
    return _overlayShell(
      image: _isNewBest ? AssetPaths.uiHighScore : AssetPaths.uiGameOver,
      child: Column(
        children: [
          const SizedBox(height: 40),
          Text(
            _isNewBest ? 'NEW HIGH SCORE!' : 'CAUGHT!',
            style: const TextStyle(
              color: Color(0xFFFFD54F),
              fontSize: 36,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Panel(
            child: Column(
              children: [
                _resultRow('Score', '${r.score}'),
                _resultRow('Distance', '${r.distance} m'),
                _resultRow('Coins', '${r.coins}'),
                _resultRow('Gems', '${r.gems}'),
                _resultRow('Obstacles dodged', '${r.obstaclesDodged}'),
                _resultRow(
                  'Best score',
                  '${_isNewBest ? r.score : d.bestScore}',
                ),
                _resultRow('Your coins', '${d.totalCoins}'),
              ],
            ),
          ),
          if (_game.canRevive)
            GameButton(
              label: 'Revive · $reviveCost coins',
              icon: Icons.favorite,
              color: const Color(0xFFAD1457),
              onPressed: _revive,
            ),
          GameButton(
            label: 'Run Again',
            icon: Icons.refresh,
            color: const Color(0xFFEF6C00),
            onPressed: _restart,
          ),
          GameButton(label: 'Main Menu', icon: Icons.home, onPressed: _toMenu),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _resultRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 16),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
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
    );
  }
}

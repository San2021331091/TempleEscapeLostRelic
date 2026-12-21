/// Asset catalog. The 101 provided JPGs live flat in assets/images/
/// (identical filenames on the PC project and the VM test mirror).
/// Isolated-subject JPGs also have transparent PNG cut-outs (edge
/// flood-fill background removal) in assets/images/sprites/ for gameplay,
/// so no white/beige card backgrounds appear in the runner.
/// Note: 38-game-logo.jpg reads 'TEMPLE RUN', so it is not used
/// as this game's logo.
class AssetPaths {
  static const String charBoyRun = 'assets/images/sprites/03-boy-explorer.png';
  static const String charBoyJump = 'assets/images/sprites/11-boy-jumping.png';
  static const String charBoySlide = 'assets/images/sprites/12-boy-sliding.png';
  static const String charBoyPortrait =
      'assets/images/sprites/03-boy-explorer.png';
  static const String charGirlRun =
      'assets/images/sprites/04-girl-explorer.png';
  static const String charGirlJump =
      'assets/images/sprites/16-girl-jumping.png';
  static const String charGirlSlide =
      'assets/images/sprites/50-girl-sliding.png';
  static const String charGirlPortrait =
      'assets/images/sprites/04-girl-explorer.png';
  static const String charHunterRun =
      'assets/images/sprites/20-older-hunter-idle.png';
  static const String charHunterJump =
      'assets/images/sprites/55-older-hunter-jumping.png';
  static const String charHunterSlide =
      'assets/images/sprites/59-older-hunter-sliding.png';
  static const String charHunterPortrait =
      'assets/images/sprites/06-older-treasure-hunter.png';
  // Back-view gameplay sprites (generated sheets, sliced + cut out):
  // the runner is seen from behind, running away from the camera into
  // the screen. Front-facing sprites above remain menu/shop portraits.
  static const String backBoyRunA = 'assets/images/sprites/back-boy-run-a.png';
  static const String backBoyRunB = 'assets/images/sprites/back-boy-run-b.png';
  static const String backBoyJump = 'assets/images/sprites/back-boy-jump.png';
  static const String backBoySlide = 'assets/images/sprites/back-boy-slide.png';
  static const String backGirlRunA =
      'assets/images/sprites/back-girl-run-a.png';
  static const String backGirlRunB =
      'assets/images/sprites/back-girl-run-b.png';
  static const String backGirlJump = 'assets/images/sprites/back-girl-jump.png';
  static const String backGirlSlide =
      'assets/images/sprites/back-girl-slide.png';
  static const String backHunterRunA =
      'assets/images/sprites/back-hunter-run-a.png';
  static const String backHunterRunB =
      'assets/images/sprites/back-hunter-run-b.png';
  static const String backHunterJump =
      'assets/images/sprites/back-hunter-jump.png';
  static const String backHunterSlide =
      'assets/images/sprites/back-hunter-slide.png';
  // Oncoming enemy (front view, runs toward the camera/player) and the
  // chasing guardian from behind (same direction as the player).
  static const String enemyRunA = 'assets/images/sprites/enemy-front-run-a.png';
  static const String enemyRunB = 'assets/images/sprites/enemy-front-run-b.png';
  static const String enemyAttack =
      'assets/images/sprites/enemy-front-attack.png';
  static const String enemyStagger =
      'assets/images/sprites/enemy-front-stagger.png';
  static const String monkeyBackRunA =
      'assets/images/sprites/monkey-back-run-a.png';
  static const String monkeyBackRunB =
      'assets/images/sprites/monkey-back-run-b.png';
  static const String monkeyBackAttack =
      'assets/images/sprites/monkey-back-attack.png';
  static const String monkeyBackLeap =
      'assets/images/sprites/monkey-back-leap.png';
  static const String monkeyChase =
      'assets/images/sprites/05-temple-guardian-monkey.png';
  static const String monkeyAlt =
      'assets/images/sprites/19-monkey-attacking.png';
  // Side-view running cut-outs. These depict different outfits/characters
  // than the main sprites, so they are not alternated as run frames
  // (that would flicker between two characters); not used in gameplay.
  static const String charBoyRunSide =
      'assets/images/sprites/98-boy-running-side-view.png';
  static const String charGirlRunSide =
      'assets/images/sprites/99-girl-running-side-view.png';
  static const String monkeyRunSide =
      'assets/images/sprites/100-monkey-running-side-view.png';
  static const String charHunterRunSide =
      'assets/images/sprites/101-older-hunter-running-side-view.png';
  static const String envJungle =
      'assets/images/07-temple-track-background.jpg';
  static const String envInterior = 'assets/images/25-temple-interior.jpg';
  static const String envDesert = 'assets/images/53-desert-temple-track.jpg';
  static const String envSnow = 'assets/images/54-snow-temple-track.jpg';
  static const String envLava = 'assets/images/57-lava-temple-track.jpg';
  static const String envRiver = 'assets/images/58-river-temple-track.jpg';
  static const String envNight = 'assets/images/26-night-temple-track.jpg';
  static const String obstacleLog = 'assets/images/sprites/13-fallen-log.png';
  static const String obstacleSpikes =
      'assets/images/sprites/14-spike-trap.png';
  static const String obstacleFire = 'assets/images/sprites/18-fire-trap.png';
  static const String obstacleBrokenBridge =
      'assets/images/sprites/17-broken-bridge.png';
  static const String obstacleLowBranch =
      'assets/images/sprites/23-low-branch.png';
  static const String obstacleBlade =
      'assets/images/sprites/21-swinging-blade.png';
  static const String obstacleDart =
      'assets/images/sprites/63-poison-dart-trap.png';
  static const String obstacleStoneWall =
      'assets/images/sprites/22-stone-wall.png';
  static const String obstacleBoulder =
      'assets/images/sprites/08-rolling-boulder-obstacle.png';
  static const String obstacleSpikeBall =
      'assets/images/sprites/61-rolling-spike-ball.png';
  static const String obstacleFallingRocks =
      'assets/images/sprites/62-falling-rocks.png';
  static const String collectGoldCoin =
      'assets/images/sprites/29-gold-coin-single.png';
  static const String collectSilverCoin =
      'assets/images/sprites/69-silver-coin-single.png';
  static const String collectBronzeCoin =
      'assets/images/sprites/70-bronze-coin-single.png';
  static const String collectBlueGem =
      'assets/images/sprites/30-blue-gem-single.png';
  static const String collectRedGem =
      'assets/images/sprites/65-red-gem-single.png';
  static const String collectGreenGem =
      'assets/images/sprites/66-green-gem-single.png';
  static const String collectPurpleGem =
      'assets/images/sprites/67-purple-gem-single.png';
  static const String collectStar = 'assets/images/sprites/32-star-bonus.png';
  static const String collectIdol =
      'assets/images/sprites/31-golden-idol-single.png';
  static const String collectChest =
      'assets/images/sprites/33-treasure-chest.png';
  static const String powerMagnet =
      'assets/images/sprites/34-magnet-single.png';
  static const String powerShield =
      'assets/images/sprites/35-shield-single.png';
  static const String powerSpeedBoots =
      'assets/images/sprites/36-speed-boots-single.png';
  static const String powerDoubleCoins =
      'assets/images/sprites/37-double-coins.png';
  static const String powerInvincibility =
      'assets/images/sprites/71-invincibility-star.png';
  static const String powerExtraLife =
      'assets/images/sprites/72-extra-life-heart.png';
  static const String uiSplash = 'assets/images/44-splash-screen.jpg';
  static const String uiMainMenu = 'assets/images/02-main-menu-and-assets.jpg';
  static const String uiAppIcon = 'assets/images/43-app-icon.jpg';
  // NOTE: 83-character-select-screen.jpg has Boy/Girl cards baked into
  // the artwork; as a backdrop the baked-in Boy Explorer showed through
  // the translucent panels while scrolling (girl card looked male).
  // Use a character-free temple backdrop instead.
  static const String uiCharacterSelect =
      'assets/images/07-temple-track-background.jpg';
  static const String uiShop = 'assets/images/24-jungle-trees-pillars.jpg';
  static const String uiMissions = 'assets/images/25-temple-interior.jpg';
  // Screen-mockup JPGs (85-96) have baked-in cards/nav bars that show
  // through translucent panels and look clipped/overflowing; use plain
  // temple backdrops for list screens instead.
  static const String uiAchievements =
      'assets/images/26-night-temple-track.jpg';
  static const String uiLeaderboard =
      'assets/images/07-temple-track-background.jpg';
  static const String uiDailyReward =
      'assets/images/53-desert-temple-track.jpg';
  static const String uiSettings = 'assets/images/24-jungle-trees-pillars.jpg';
  static const String uiPauseMenu = 'assets/images/91-pause-menu-screen.jpg';
  static const String uiGameOver = 'assets/images/41-game-over-screen.jpg';
  static const String uiHighScore =
      'assets/images/92-new-high-score-screen.jpg';

  /// Flame's image cache is rooted at assets/images/.
  static String flamePath(String assetPath) =>
      assetPath.replaceFirst('assets/images/', '');

  /// Images preloaded by the Flame game.
  static const List<String> allGameImages = [
    charBoyRun,
    charBoyJump,
    charBoySlide,
    charBoyPortrait,
    charGirlRun,
    charGirlJump,
    charGirlSlide,
    charGirlPortrait,
    charHunterRun,
    charHunterJump,
    charHunterSlide,
    charHunterPortrait,
    backBoyRunA,
    backBoyRunB,
    backBoyJump,
    backBoySlide,
    backGirlRunA,
    backGirlRunB,
    backGirlJump,
    backGirlSlide,
    backHunterRunA,
    backHunterRunB,
    backHunterJump,
    backHunterSlide,
    enemyRunA,
    enemyRunB,
    enemyAttack,
    enemyStagger,
    monkeyBackRunA,
    monkeyBackRunB,
    monkeyBackAttack,
    monkeyBackLeap,
    monkeyChase,
    monkeyAlt,
    charBoyRunSide,
    charGirlRunSide,
    monkeyRunSide,
    charHunterRunSide,
    envJungle,
    envInterior,
    envDesert,
    envSnow,
    envLava,
    envRiver,
    envNight,
    obstacleLog,
    obstacleSpikes,
    obstacleFire,
    obstacleBrokenBridge,
    obstacleLowBranch,
    obstacleBlade,
    obstacleDart,
    obstacleStoneWall,
    obstacleBoulder,
    obstacleSpikeBall,
    obstacleFallingRocks,
    collectGoldCoin,
    collectSilverCoin,
    collectBronzeCoin,
    collectBlueGem,
    collectRedGem,
    collectGreenGem,
    collectPurpleGem,
    collectStar,
    collectIdol,
    collectChest,
    powerMagnet,
    powerShield,
    powerSpeedBoots,
    powerDoubleCoins,
    powerInvincibility,
    powerExtraLife,
  ];
}

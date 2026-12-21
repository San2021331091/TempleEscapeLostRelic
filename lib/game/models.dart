import 'asset_paths.dart';

/// A playable character. Image fields are full Flutter asset paths; the
/// Flame layer strips the `assets/images/` prefix. [portraitImage] (and
/// the front-facing run/jump/slide stills) are for menus/shop; gameplay
/// uses the back-view sprites so the runner faces away from the camera,
/// into the screen.
class CharacterDef {
  const CharacterDef({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.runImage,
    required this.jumpImage,
    required this.slideImage,
    required this.portraitImage,
    required this.backRunAImage,
    required this.backRunBImage,
    required this.backJumpImage,
    required this.backSlideImage,
  });

  final String id;
  final String name;
  final String description;

  /// Coin price in the shop; 0 means unlocked from the start.
  final int price;
  final String runImage;
  final String jumpImage;
  final String slideImage;
  final String portraitImage;

  /// Back-view gameplay frames: two alternating run strides, jump, slide.
  final String backRunAImage;
  final String backRunBImage;
  final String backJumpImage;
  final String backSlideImage;
}

const List<CharacterDef> kCharacters = [
  CharacterDef(
    id: 'boy',
    name: 'Male Explorer',
    description: 'Fast feet, quicker reflexes. The classic temple runner.',
    price: 0,
    runImage: AssetPaths.charBoyRun,
    jumpImage: AssetPaths.charBoyJump,
    slideImage: AssetPaths.charBoySlide,
    portraitImage: AssetPaths.charBoyPortrait,
    backRunAImage: AssetPaths.backBoyRunA,
    backRunBImage: AssetPaths.backBoyRunB,
    backJumpImage: AssetPaths.backBoyJump,
    backSlideImage: AssetPaths.backBoySlide,
  ),
  CharacterDef(
    id: 'girl',
    name: 'Female Explorer',
    description: 'Agile and fearless. Slides under anything.',
    price: 300,
    runImage: AssetPaths.charGirlRun,
    jumpImage: AssetPaths.charGirlJump,
    slideImage: AssetPaths.charGirlSlide,
    portraitImage: AssetPaths.charGirlPortrait,
    backRunAImage: AssetPaths.backGirlRunA,
    backRunBImage: AssetPaths.backGirlRunB,
    backJumpImage: AssetPaths.backGirlJump,
    backSlideImage: AssetPaths.backGirlSlide,
  ),
  CharacterDef(
    id: 'hunter',
    name: 'Older Treasure Hunter',
    description: 'Decades of relic hunting. Slow to scare, hard to catch.',
    price: 800,
    runImage: AssetPaths.charHunterRun,
    jumpImage: AssetPaths.charHunterJump,
    slideImage: AssetPaths.charHunterSlide,
    portraitImage: AssetPaths.charHunterPortrait,
    backRunAImage: AssetPaths.backHunterRunA,
    backRunBImage: AssetPaths.backHunterRunB,
    backJumpImage: AssetPaths.backHunterJump,
    backSlideImage: AssetPaths.backHunterSlide,
  ),
];

CharacterDef characterById(String id) =>
    kCharacters.firstWhere((c) => c.id == id, orElse: () => kCharacters.first);

/// How an obstacle must be avoided.
enum AvoidAction { jump, slide, laneChange }

enum ObstacleType {
  log(AvoidAction.jump, AssetPaths.obstacleLog, 'Fallen Log'),
  spikes(AvoidAction.jump, AssetPaths.obstacleSpikes, 'Spike Trap'),
  fire(AvoidAction.jump, AssetPaths.obstacleFire, 'Fire Trap'),
  brokenBridge(
    AvoidAction.jump,
    AssetPaths.obstacleBrokenBridge,
    'Broken Bridge',
  ),
  lowBranch(AvoidAction.slide, AssetPaths.obstacleLowBranch, 'Low Branch'),
  swingingBlade(AvoidAction.slide, AssetPaths.obstacleBlade, 'Swinging Blade'),
  dartTrap(AvoidAction.slide, AssetPaths.obstacleDart, 'Poison Darts'),
  stoneWall(AvoidAction.laneChange, AssetPaths.obstacleStoneWall, 'Stone Wall'),
  boulder(
    AvoidAction.laneChange,
    AssetPaths.obstacleBoulder,
    'Rolling Boulder',
  ),
  spikeBall(AvoidAction.laneChange, AssetPaths.obstacleSpikeBall, 'Spike Ball'),
  fallingRocks(
    AvoidAction.laneChange,
    AssetPaths.obstacleFallingRocks,
    'Falling Rocks',
  );

  const ObstacleType(this.avoid, this.image, this.label);
  final AvoidAction avoid;
  final String image;
  final String label;

  /// Boulders and spike balls roll toward the player, so they close faster.
  bool get rollsTowardPlayer =>
      this == ObstacleType.boulder || this == ObstacleType.spikeBall;
}

enum CollectibleType {
  // score, coins, bonus/power meter value, image, label. Coin colours
  // are worth different amounts, Temple Run style: bronze < silver <
  // gold, and a chest fills a quarter of the bonus meter at once.
  goldCoin(10, 1, 5, AssetPaths.collectGoldCoin, 'Gold Coin'),
  silverCoin(5, 1, 3, AssetPaths.collectSilverCoin, 'Silver Coin'),
  bronzeCoin(2, 1, 2, AssetPaths.collectBronzeCoin, 'Bronze Coin'),
  blueGem(50, 0, 5, AssetPaths.collectBlueGem, 'Blue Gem'),
  redGem(60, 0, 5, AssetPaths.collectRedGem, 'Red Gem'),
  greenGem(55, 0, 5, AssetPaths.collectGreenGem, 'Green Gem'),
  purpleGem(75, 0, 5, AssetPaths.collectPurpleGem, 'Purple Gem'),
  star(100, 0, 10, AssetPaths.collectStar, 'Star'),
  idol(250, 0, 15, AssetPaths.collectIdol, 'Golden Idol'),
  chest(150, 25, 25, AssetPaths.collectChest, 'Treasure Chest');

  const CollectibleType(
    this.scoreValue,
    this.coinValue,
    this.meterValue,
    this.image,
    this.label,
  );
  final int scoreValue;
  final int coinValue;

  /// How much this fills the bonus meter (100 = full) when collected.
  final int meterValue;
  final String image;
  final String label;
  bool get isGem => coinValue == 0 && scoreValue >= 50;
  bool get isCoin => coinValue > 0;
}

enum PowerUpType {
  magnet(8, AssetPaths.powerMagnet, 'Coin Magnet'),
  shield(0, AssetPaths.powerShield, 'Shield'),
  speedBoost(6, AssetPaths.powerSpeedBoots, 'Speed Boost'),
  doubleCoins(10, AssetPaths.powerDoubleCoins, 'Double Coins'),
  invincibility(7, AssetPaths.powerInvincibility, 'Invincibility'),
  extraLife(0, AssetPaths.powerExtraLife, 'Extra Life');

  const PowerUpType(this.durationSeconds, this.image, this.label);

  /// 0 = instant / until consumed (shield, extra life).
  final double durationSeconds;
  final String image;
  final String label;
}

class EnvironmentDef {
  const EnvironmentDef(
    this.name,
    this.backgroundImage,
    this.trackColor,
    this.accentColor, {
    this.hasEnemies = false,
  });
  final String name;
  final String backgroundImage;

  /// ARGB colors for the perspective track so each zone feels different
  /// even though the backdrop photo changes too.
  final int trackColor;
  final int accentColor;

  /// Oncoming guardian enemies only haunt specific scenes (the temple
  /// interior and the night temple), not every environment.
  final bool hasEnemies;
}

const List<EnvironmentDef> kEnvironments = [
  EnvironmentDef('Jungle Temple', AssetPaths.envJungle, 0xFF6D5A43, 0xFF2E7D32),
  EnvironmentDef(
    'Ancient Interior',
    AssetPaths.envInterior,
    0xFF5D4A36,
    0xFFFFB300,
    hasEnemies: true,
  ),
  EnvironmentDef('Desert Temple', AssetPaths.envDesert, 0xFFB08954, 0xFFFF8F00),
  EnvironmentDef('Snow Temple', AssetPaths.envSnow, 0xFF8FA3B0, 0xFF4FC3F7),
  EnvironmentDef('Lava Temple', AssetPaths.envLava, 0xFF4A2C2A, 0xFFFF5722),
  EnvironmentDef('River Temple', AssetPaths.envRiver, 0xFF546E5A, 0xFF26A69A),
  EnvironmentDef(
    'Night Temple',
    AssetPaths.envNight,
    0xFF3B3F5C,
    0xFF9575CD,
    hasEnemies: true,
  ),
];

/// Distance (metres) spent in each environment before cycling.
const double kEnvironmentLength = 500;

/// Achievements in the cloud (docs/design/achievements.md in
/// just_cloud_services).
library;

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth.dart';
import 'just_cloud_economy.dart';

/// One of the game's achievements, as its developer made it in the
/// dashboard, with the signed-in player's progress on it.
class CloudAchievement {
  const CloudAchievement({
    required this.id,
    required this.name,
    this.description = '',
    this.goal = 1,
    this.points = 0,
    this.icon,
    this.reward,
    this.hidden = false,
    this.progress = 0,
    this.unlockedAt,
  });

  factory CloudAchievement.fromJson(Map<String, Object?> json) {
    final goal = intOf(json, 'goal', 1);
    return CloudAchievement(
      id: stringOf(json, 'id'),
      name: stringOf(json, 'name'),
      description: stringOf(json, 'description'),
      goal: goal < 1 ? 1 : goal,
      points: intOf(json, 'points'),
      icon: json['icon'] is String ? json['icon'] as String : null,
      reward: json['reward'] is Map<String, Object?>
          ? CloudGrants.fromJson(objectOf(json, 'reward'))
          : null,
      hidden: json['hidden'] == true,
      progress: intOf(json, 'progress'),
      unlockedAt: timeOf(json, 'unlockedAt'),
    );
  }

  /// Its ID, as the developer gave it in the dashboard: what [progress]
  /// and [JustCloudAchievements.unlock] are sent to.
  final String id;
  final String name;
  final String description;

  /// Steps to unlock it: 1 for one that unlocks at once.
  final int goal;

  /// What it's worth, for the game to add up and show.
  final int points;

  /// One of the game's files, by its path, for `JustCloudFiles`; null for
  /// none.
  final String? icon;

  /// What unlocking it gives, once, from the game's economy; null for
  /// nothing, and while the project doesn't have Economy.
  final CloudGrants? reward;

  /// It's hidden until unlocked. Hidden ones the player hasn't unlocked
  /// aren't listed: [AchievementList.hidden] counts them.
  final bool hidden;

  /// The player's progress, 0 to [goal].
  final int progress;

  /// When the player unlocked it; null while they haven't.
  final DateTime? unlockedAt;

  bool get unlocked => unlockedAt != null;

  /// How far the player is, 0 to 1.
  double get fraction => unlocked ? 1 : (progress / goal).clamp(0, 1);
}

/// The game's achievements, for the signed-in player.
class AchievementList {
  const AchievementList({required this.achievements, required this.hidden});

  /// In the order the developer gave them. A hidden one is here once the
  /// player has unlocked it.
  final List<CloudAchievement> achievements;

  /// Hidden achievements the player hasn't unlocked yet: to say "and 2
  /// more to find".
  final int hidden;

  /// Those the player has unlocked.
  List<CloudAchievement> get unlocked => [
    for (final a in achievements)
      if (a.unlocked) a,
  ];

  /// Their points together.
  int get points => unlocked.fold(0, (sum, a) => sum + a.points);
}

/// What unlocking an achievement gave the player.
class CloudReward extends CloudWalletChange {
  const CloudReward({
    required super.balances,
    required super.items,
    required this.granted,
  });

  factory CloudReward.fromJson(Map<String, Object?> json) {
    final change = CloudWalletChange.fromJson(json);
    return CloudReward(
      balances: change.balances,
      items: change.items,
      granted: CloudGrants.fromJson(objectOf(json, 'granted')),
    );
  }

  /// What it added: less than the achievement's [CloudAchievement.reward]
  /// where the player reached a max.
  final CloudGrants granted;
}

/// What sending progress did.
class AchievementProgress {
  const AchievementProgress({
    required this.achievement,
    required this.unlockedNow,
    this.reward,
  });

  factory AchievementProgress.fromJson(Map<String, Object?> json) =>
      AchievementProgress(
        achievement: CloudAchievement.fromJson(objectOf(json, 'achievement')),
        unlockedNow: json['unlockedNow'] == true,
        reward: json['reward'] is Map<String, Object?>
            ? CloudReward.fromJson(objectOf(json, 'reward'))
            : null,
      );

  /// The achievement, with the player's progress now.
  final CloudAchievement achievement;

  /// Whether this call unlocked it: show the player, once.
  final bool unlockedNow;

  /// What the unlock paid, with the player's new balances: null unless this
  /// call unlocked an achievement with a reward. If an unlock's answer is
  /// lost, the next one says it's unlocked already, without this: read
  /// [JustCloudEconomy.wallet] again.
  final CloudReward? reward;
}

/// A game's achievements in Just Cloud Services, for its signed-in player:
///
/// ```dart
/// final achievements = JustCloudAchievements(auth);
/// await achievements.unlock('first-win');
/// final step = await achievements.progress('collector', coins);
/// if (step.unlockedNow) showUnlocked(step.achievement);
/// final list = await achievements.all();
/// ```
///
/// The developer makes the achievements in the dashboard; an ID is
/// lowercase letters, digits, `_` and `-`. The server keeps each player's
/// progress: it only rises, never past the goal, and the achievement
/// unlocks at the goal. Sending less than the player has, or progress on an
/// achievement they've unlocked, changes nothing. One achievement's progress
/// takes one call a second at most. An achievement may pay a reward from
/// the game's economy, once, as it unlocks. There is no built-in screen: draw what
/// [all] returns. Calls throw [DataException].
///
/// Just Game Engine games give it to just_game_services'
/// `JustCloudAchievementProvider`, for the engine's `AchievementManager`.
class JustCloudAchievements {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudAchievements(
    JustCloudAuth auth, {
    String? apiUrl,
    http.Client? client,
  }) : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudAchievements.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The sign-in whose player's achievements these are.
  JustCloudAuth get auth => _api.auth;

  /// Lets go of the HTTP client it made; a client it was given stays open.
  Future<void> dispose() async => _api.close();

  /// The game's achievements, each with the player's progress.
  Future<AchievementList> all() async {
    final answer = await _api.call('GET', 'achievements');
    return AchievementList(
      achievements: [
        for (final a in listOf(answer, 'achievements'))
          CloudAchievement.fromJson(a),
      ],
      hidden: intOf(answer, 'hidden'),
    );
  }

  /// Those the player has unlocked.
  Future<List<CloudAchievement>> mine() async => (await all()).unlocked;

  /// Raises the player's progress on [achievement] to [progress] steps (no
  /// further than its goal), unlocking it at the goal. Send the total so
  /// far, not the steps since the last call: sending 40 then 60 makes 60.
  /// A [DataException] says why one isn't taken: not a whole number from 0
  /// (400), no such achievement (404), sooner than a second after the last
  /// (429).
  Future<AchievementProgress> progress(String achievement, int progress) =>
      _send(achievement, {'progress': progress});

  /// Unlocks [achievement] for the player, whatever its goal.
  Future<AchievementProgress> unlock(String achievement) =>
      _send(achievement, {'unlock': true});

  Future<AchievementProgress> _send(
    String achievement,
    Map<String, Object?> body,
  ) async => AchievementProgress.fromJson(
    await _api.call(
      'POST',
      'achievements/${Uri.encodeComponent(achievement)}',
      body: body,
    ),
  );
}

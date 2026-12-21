/// Just Cloud Services for Flutter apps and games: player accounts
/// (docs/design/player-accounts.md in just_cloud_services), and with the
/// same sign-in, cloud data, names and leaderboards
/// (docs/design/cloud-data-leaderboards.md), achievements
/// (docs/design/achievements.md), the economy and store purchases
/// (docs/design/economy.md), push notifications, a trial
/// (docs/design/push.md), game files, player files,
/// shared files and analytics (docs/design/storage-analytics.md), games
/// players make (docs/design/community.md), comments on games
/// (docs/design/comments.md), friends, follows and blocks
/// (docs/design/social.md) and remote config (docs/design/remote-config.md).
/// Its settings come from the project's config file, with an API key for
/// each app (docs/design/apps-app-check.md).
///
/// It needs no game engine. Just Game Engine games connect it to the
/// engine's services with just_game_services: `JustCloudAuthProvider`,
/// `JustCloudLeaderboardProvider`, `JustCloudAchievementProvider`,
/// `JustCloudAnalyticsService`, and `JustCloudSync`, which keeps currencies
/// and the inventory in the cloud.
library;

export 'src/config.dart'
    show
        apiKey,
        appleLoopbackPort,
        appleReturnUrl,
        appleServicesId,
        cloudEnvironment,
        cloudRoot,
        dataApiUrl,
        googleLoopbackPort,
        googleReturnUrl,
        playRoot,
        playersApiUrl,
        playersGoogleClientId;
export 'src/config_file.dart' show JustCloudPlatform;
export 'src/data_api.dart' show DataApi, DataException;
export 'src/apple/apple.dart';
export 'src/google/google.dart';
export 'src/just_cloud_achievements.dart';
export 'src/just_cloud_analytics.dart';
export 'src/just_cloud_auth.dart';
export 'src/just_cloud_comments.dart';
export 'src/just_cloud_community.dart';
export 'src/just_cloud_economy.dart';
export 'src/just_cloud_data.dart' hide changeValues, readValues;
export 'src/just_cloud_files.dart';
export 'src/just_cloud_friends.dart';
export 'src/just_cloud_leaderboards.dart';
export 'src/just_cloud_names.dart';
export 'src/just_cloud_player_files.dart';
export 'src/just_cloud_push.dart';
export 'src/just_cloud_remote_config.dart';
export 'src/just_cloud_shared_files.dart';
export 'src/options.dart' show JustCloud, JustCloudOptions;
export 'src/players_api.dart' hide codeOf;
export 'src/session_store.dart';

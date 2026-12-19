/// Just Cloud Services for just_game_engine games: player accounts, through
/// the engine's `AuthManager` (docs/design/player-accounts.md in
/// just_cloud_services), and with the same sign-in, cloud data, names,
/// leaderboards and keeping the engine's services in the cloud
/// (docs/design/cloud-data-leaderboards.md), game files, player files,
/// shared files and analytics (docs/design/storage-analytics.md), games
/// players make (docs/design/community.md), comments on games
/// (docs/design/comments.md), friends, follows and blocks
/// (docs/design/social.md) and remote config (docs/design/remote-config.md).
/// Its settings come from the project's config file, with an API key for
/// each app (docs/design/apps-app-check.md).
library;

export 'src/config.dart'
    show
        apiKey,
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
export 'src/google/google.dart';
export 'src/just_cloud_analytics.dart';
export 'src/just_cloud_auth_provider.dart';
export 'src/just_cloud_comments.dart';
export 'src/just_cloud_community.dart';
export 'src/just_cloud_data.dart' hide changeValues, readValues;
export 'src/just_cloud_files.dart';
export 'src/just_cloud_friends.dart';
export 'src/just_cloud_leaderboards.dart';
export 'src/just_cloud_names.dart';
export 'src/just_cloud_player_files.dart';
export 'src/just_cloud_remote_config.dart';
export 'src/just_cloud_shared_files.dart';
export 'src/just_cloud_sync.dart';
export 'src/options.dart' show JustCloud, JustCloudOptions;
export 'src/players_api.dart' hide codeOf;
export 'src/session_store.dart';

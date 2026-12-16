/// Just Cloud Services for just_game_engine games: player accounts, through
/// the engine's `AuthManager` (docs/design/player-accounts.md in
/// just_cloud_services), and with the same sign-in, cloud data, names,
/// leaderboards and keeping the engine's services in the cloud
/// (docs/design/cloud-data-leaderboards.md), and game files, player files,
/// shared files and analytics (docs/design/storage-analytics.md).
library;

export 'src/config.dart'
    show
        cloudRoot,
        dataApiUrl,
        googleLoopbackPort,
        googleReturnUrl,
        playRoot,
        playersApiUrl,
        playersGoogleClientId;
export 'src/data_api.dart' show DataApi, DataException;
export 'src/google/google.dart';
export 'src/just_cloud_analytics.dart';
export 'src/just_cloud_auth_provider.dart';
export 'src/just_cloud_data.dart';
export 'src/just_cloud_files.dart';
export 'src/just_cloud_leaderboards.dart';
export 'src/just_cloud_names.dart';
export 'src/just_cloud_player_files.dart';
export 'src/just_cloud_shared_files.dart';
export 'src/just_cloud_sync.dart';
export 'src/players_api.dart' hide codeOf;
export 'src/session_store.dart';

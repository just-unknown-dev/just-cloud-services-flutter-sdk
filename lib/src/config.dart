/// Where Just Cloud Services is, for games.
library;

/// Just Cloud Services' own host: the page Google sends web games' players
/// back through is on it.
const cloudRoot = 'cloudservices.justunknown.com';

/// The players API's address, the players function's URL. Set it with
/// `--dart-define=JUST_CLOUD_PLAYERS_API=https://…/`, or give it to
/// `JustCloudAuth(apiUrl: …)`. `JustCloud.initialize`'s options
/// take its place.
const playersApiUrl = String.fromEnvironment('JUST_CLOUD_PLAYERS_API');

/// The data API's address, the data function's URL: cloud data, names and
/// leaderboards (docs/design/cloud-data-leaderboards.md). Set it with
/// `--dart-define=JUST_CLOUD_DATA_API=https://…/`, or give it to each class
/// (`JustCloudData(players, apiUrl: …)`). `JustCloud.initialize`'s options
/// take its place.
const dataApiUrl = String.fromEnvironment('JUST_CLOUD_DATA_API');

/// The players' Google OAuth client ID (not the Studio's), for Google
/// sign-in. Set it with
/// `--dart-define=JUST_CLOUD_PLAYERS_GOOGLE_CLIENT_ID=…`, or give it to
/// `JustCloudAuth(googleClientId: …)`. `JustCloud.initialize`'s
/// options take its place.
const playersGoogleClientId = String.fromEnvironment(
  'JUST_CLOUD_PLAYERS_GOOGLE_CLIENT_ID',
);

/// The game's Apple Services ID, for Sign in with Apple through Apple's
/// web page: on the web, Android, Windows and Linux (iOS and macOS use the
/// app's bundle ID). Set it with
/// `--dart-define=JUST_CLOUD_APPLE_SERVICES_ID=…`, or give it to
/// `JustCloudAuth(appleServicesId: …)`. `JustCloud.initialize`'s options
/// take its place.
const appleServicesId = String.fromEnvironment('JUST_CLOUD_APPLE_SERVICES_ID');

/// The app's API key, for a build without a config
/// (docs/design/apps-app-check.md, "API keys"). Set it with
/// `--dart-define=JUST_CLOUD_API_KEY=jcs_…`, or give it to
/// `JustCloudAuth(apiKey: …)`. `JustCloud.initialize`'s options
/// take its place. It isn't a secret: it ships in the game.
const apiKey = String.fromEnvironment('JUST_CLOUD_API_KEY');

/// The environment the game is built for, as
/// `--dart-define=JUST_CLOUD_ENV=dev` names it (docs/design/environments.md,
/// "Choosing an environment in a game"); empty without it.
/// `DefaultJustCloudOptions.currentPlatform`, in the file `configure`
/// writes, takes that environment's options: production's when it's empty,
/// or the only environment the file has when it has no production. The
/// options say which it took (`JustCloudOptions.environment`).
const cloudEnvironment = String.fromEnvironment('JUST_CLOUD_ENV');

/// Play's host: each game is at `https://{game}.{playRoot}/`, and its game
/// files at `/files/{path}` there, listed in `/files.json`
/// (docs/design/storage-analytics.md, "Game files").
const playRoot = 'play.justunknown.com';

/// Where Google sends a web game's player back to: a page that hands the
/// sign-in on to the game's own site, and to no other.
const googleReturnUrl = 'https://$cloudRoot/players/google/';

/// Where Apple sends a player back to after signing in on Apple's page:
/// each game's Services ID lists it as its return URL. Like
/// [googleReturnUrl], it hands the sign-in on to the game's own site, or
/// to the game waiting on this device ([appleLoopbackPort]), and to no
/// other.
const appleReturnUrl = 'https://$cloudRoot/players/apple/';

/// Android, Windows and Linux games: [appleReturnUrl] sends the browser on
/// to a page the game serves on 127.0.0.1 at this port while it waits, as
/// for Google ([googleLoopbackPort]).
const appleLoopbackPort = 47127;

/// iOS and desktop games: Google sends the browser to [googleReturnUrl]
/// too, which asks the player to confirm the game, then sends the browser on
/// to a page the game serves on 127.0.0.1 at this port while it waits. The
/// players' OAuth client lists only [googleReturnUrl].
const googleLoopbackPort = 47126;

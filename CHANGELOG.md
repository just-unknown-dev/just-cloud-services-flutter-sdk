# Changelog

## 1.1.0

Apps, the config file and API keys.

- `JustCloudOptions`: the game, the players and data APIs' addresses, the
  players' Google client ID, and the app's ID and API key, from the
  dashboard's `just_cloud_services.json` with `JustCloudOptions.fromConfig`.
  `JustCloud.initialize(options)` makes them every class's default, so
  `JustCloudAuthProvider()` and `JustCloudFiles()` no longer need `game:`.
  What a class is given still comes first, and the `--dart-define`s still
  work, after the options.
- `dart run just_cloud_services_flutter_sdk:configure` writes the config as
  `lib/just_cloud_options.dart`, with
  `DefaultJustCloudOptions.currentPlatform`. `--android`, `--ios`, `--macos`,
  `--web`, `--windows` and `--linux` choose among a platform's apps;
  `--config` and `--out` read and write elsewhere.
- API keys: with one, every call to the players API and the data API sends it
  (`x-just-key`), with an Android build's package and signing certificate's
  SHA-256 fingerprint (`x-just-android-package`, `x-just-android-cert`), or an
  iOS or macOS build's bundle ID (`x-just-bundle`), read once with
  `package_info_plus`. `--dart-define=JUST_CLOUD_API_KEY=…` or
  `JustCloudAuthProvider(apiKey: …)` sets a key without a config. The file
  storage's signed addresses and Play's game files never get one.
- A 403 with the code `api-key-invalid` is a `PlayersException` or
  `DataException` with the server's words. It's never tried again and renews
  no session; `JustCloudAnalytics` stops sending for the run but keeps
  queueing events.
- Depends on `package_info_plus`.

## 1.0.0

Just Cloud Services for games made with Just Game Engine.

- Player accounts through the engine's `AuthManager`
  (`JustCloudAuthProvider`): anonymous, Google (on the web, and natively
  through the return page) and username and password sign-in; linking
  Google or a username to a player, changing a password, deleting the
  account, signing out and signing out everywhere.
- Cloud data (`JustCloudData`): the player's own and public values, and the
  game's, with versions for changes made only if no other device has.
  `JustCloudSync` keeps the engine's achievements, currency and inventory in
  the cloud.
- Display names (`JustCloudNames`) and leaderboards
  (`JustCloudLeaderboardProvider`): submitting scores, the top scores of a
  period, last period's winners and the player's rank.
- Storage: the game's files (`JustCloudFiles`, no sign-in needed), the
  player's private files (`JustCloudPlayerFiles`) and files players share
  (`JustCloudSharedFiles`), with reports.
- Analytics (`JustCloudAnalytics`): the game's events and sessions, queued
  on the device and sent in batches.
- Errors: `PlayersException` and `DataException`, with a `code` for
  refusals a game may handle differently. A busy service is tried again a
  few times; every client checks the server's rules before calling.

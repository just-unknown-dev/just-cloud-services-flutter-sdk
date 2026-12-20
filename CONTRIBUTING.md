# Contributing to the Just Cloud Services Flutter SDK

Thank you for your interest in contributing to the **Just Cloud Services Flutter SDK** (`just_cloud_services_flutter_sdk`), the package Flutter apps and games use to reach Just Cloud Services. Bug fixes, features, tests and documentation are all welcome.

---

## Table of Contents

- [Code of Conduct](#code-of-conduct)
- [Reporting Bugs and Suggesting Features](#reporting-bugs-and-suggesting-features)
- [Reporting a Security Problem](#reporting-a-security-problem)
- [Development Setup](#development-setup)
- [What the Package Depends On](#what-the-package-depends-on)
- [How the Package Fits Together](#how-the-package-fits-together)
- [Running the Tests](#running-the-tests)
- [Coding Guidelines](#coding-guidelines)
- [Submitting a Pull Request](#submitting-a-pull-request)
- [Commit Messages](#commit-messages)
- [License](#license)

---

## Code of Conduct

This project follows our [Code of Conduct](CODE_OF_CONDUCT.md). By taking part you agree to its terms. Please report unacceptable behaviour to the maintainers.

---

## Reporting Bugs and Suggesting Features

Before opening an issue, search the [existing issues](https://github.com/just-unknown-dev/just-cloud-services-flutter-sdk/issues) and check that the problem happens on the latest version.

A bug report should have:

- a clear title;
- steps to reproduce, and what you expected instead of what happened;
- the SDK's version (`version` in its `pubspec.yaml`), the output of `flutter --version`, and the platform (Android, iOS, Linux, macOS, Windows, web; for the web, the browser);
- the class and method that failed, and what it threw: for a `PlayersException` or `DataException`, its `status`, `code` and `message`; for anything else, the error and its stack trace;
- how the game gets its settings (the `just_cloud_options.dart` that `configure` wrote, `JustCloudOptions.fromConfig`, the `--dart-define`s, or the constructor) and which environment it runs in (`JustCloudOptions.environment`);
- for an `api-key-invalid` refusal, the app's platform, and for Android, whether the SHA-256 fingerprint registered in the dashboard is the build's signing certificate's (Play App Signing's key for a build from Play);
- for a Google sign-in bug, on the web the game's `googleError`; elsewhere, whether the browser reached the "Sign in to {game} on this computer?" page, and whether anything else on the machine uses port 47126;
- for a player signed out when they shouldn't be, whether the game gives `JustCloudAuth` a `SessionStore` of its own, and whether the SDK was updated since they signed in;
- the `debugPrint` lines the SDK wrote: they start with the class name (`JustCloudAnalytics: events not sent (503).`).

Never put passwords, session tokens, access tokens, Google ID tokens or players' names in an issue. A game's ID and its API key aren't secret (the key ships in every build), but a report doesn't need the key.

Some bugs belong elsewhere:

- The engine connection belongs to [just_game_services](https://github.com/just-unknown-dev/just-game-services/issues): `JustCloudAuthProvider`, `JustCloudLeaderboardProvider`, `JustCloudAnalyticsService` and `JustCloudSync`, as do `AuthManager`, `LeaderboardManager` and the engine's achievements, currency and inventory.
- The server's answers come through as they are: a status, `code` or message that is wrong in itself is the server's. Report it here anyway, with the call and the answer, and the maintainers will move it.
- A bug in setting up apps, downloading the config or managing environments is the dashboard's. Report it here too, say it's the dashboard's, and the maintainers will move it.

For a feature, open an issue labelled **`enhancement`** that describes the problem it solves and how it should behave. The package's scope is the Flutter side of Just Cloud Services, for any Flutter app, with no game engine: player accounts, the player's data, names and leaderboards, game, player and shared files, community games, comments, friends, remote config, analytics, and the `configure` command. The services themselves run on the Just Cloud Services platform, so a feature that needs the server to do something new needs a change there first. Games not made with Flutter call the [game HTTP API](https://cloudservices.justunknown.com/docs/api/) directly. A change to what the SDK keeps on players' devices, or to what `configure` writes into games, reaches every game that updates, so open the issue first and agree the approach before you write it.

---

## Reporting a Security Problem

If you find a way to read or change another player's data, to sign in as someone else, to get past a project's API keys, or a place where the SDK leaks a token, don't open a public issue. Report it privately to the maintainers through the repository's contact options, with the steps to reproduce it, and give them time to fix it before you tell anyone else.

---

## Development Setup

| Tool | Minimum version |
|------|-----------------|
| Dart | 3.11.0 |
| Flutter | 3.47.1, which `just_storage` needs |

There is no app to run here: you work on the package and its tests.

The package depends on one of the Just Game Engine workspace's checkouts, `just_storage`, through a relative path (see [What the Package Depends On](#what-the-package-depends-on)), so the repositories must sit like this:

```text
<any folder>/
├── JustCloudServices/
│   └── just_cloud_services_flutter_sdk/    this repository
└── JustGameEngine/
    └── just_game_engine_workspace/         just-game-engine-workspace
        └── packages/
            └── just_storage/
```

Each folder under `packages/` is a repository of its own (`just_storage` is `just-storage` on GitHub), and only `just_storage` is needed here:

```bash
git clone https://github.com/just-unknown-dev/just-cloud-services-flutter-sdk.git JustCloudServices/just_cloud_services_flutter_sdk
git clone https://github.com/just-unknown-dev/just-storage.git JustGameEngine/just_game_engine_workspace/packages/just_storage

cd JustCloudServices/just_cloud_services_flutter_sdk
flutter pub get
flutter test
```

Each class's library comment names the design it follows (`docs/design/social.md`, say). The designs are in the Just Cloud Services platform repository, `just_cloud_services`. Check it out beside this repository, in `JustCloudServices/`, and the README's links to them work. The public docs are at <https://cloudservices.justunknown.com/docs/>, and the HTTP API the fakes in `test/` copy at <https://cloudservices.justunknown.com/docs/api/>.

To try a change in an app or game, add the SDK to it as a path dependency. If the change also needs the workspace's `just_storage`, give the app the same override as this package's `pubspec_overrides.yaml`, with the path from the app's folder: pub reads overrides only from the package you run it in.

---

## What the Package Depends On

**The engine workspace.** `pubspec.yaml` takes `just_storage` from pub.dev; it keeps the player's session on phones. `pubspec_overrides.yaml` points it at the workspace's checkout. Unlike the engine packages' own override files, this one is committed; pub leaves it out of the published package. If a change here needs a change in `just_storage`, that change goes in first, and the pull request says which commit it needs.

The SDK needs no game engine. Just Game Engine games connect it to the engine through [just_game_services](https://github.com/just-unknown-dev/just-game-services), which depends on this package: its `JustCloudAuthProvider` wraps `JustCloudAuth` for the engine's `AuthManager`, `JustCloudLeaderboardProvider` wraps `JustCloudLeaderboards`, `JustCloudAnalyticsService` starts and stops `JustCloudAnalytics` with the engine, and `JustCloudSync` keeps the engine's achievements, currencies and inventory in the cloud with `JustCloudData`. A change to the public API of those four classes, or of `JustCloudData`, can need a change there; each just_game_services release says which SDK versions it supports.

**The platform.** The SDK is a client of the players API and the data API, which run on the Just Cloud Services platform (`just_cloud_services`). A change in what they answer needs a change here and in the fakes. If your change needs a server change that isn't deployed yet, say so in the pull request: the SDK version can only ship after it. The public docs describe the SDK (`docs/site/sdk/` in the platform repository) and the HTTP API (`docs/site/api/`). If you change the public API or the refusal codes, say in the pull request what those pages need.

**pub.dev.** The rest comes from pub.dev: `http`, `package_info_plus`, `path_provider`, `shared_preferences`, `url_launcher` and `web`.

---

## How the Package Fits Together

`lib/src/` has one file per area, in layers. A file imports its own layer or the ones below it, never above.

| Layer | Files | Contents |
|-------|-------|----------|
| 1 | `address.dart`, `config.dart`, `config_file.dart` | Which addresses may carry players' passwords, tokens and files; Just Cloud's addresses and the `--dart-define`s; reading and checking `just_cloud_services.json` and each environment's config. `config_file.dart` is pure Dart, with no Flutter, so the `configure` command can read it |
| 1 | `configure.dart` | The `configure` command (`bin/configure.dart` runs it): writes `lib/just_cloud_options.dart` from the configs. Pure Dart with `dart:io`; the library doesn't export it |
| 1 | `app_info_io.dart`, `app_info_web.dart`, `session_folder_io.dart`, `session_folder_web.dart` | Each platform's half, behind a conditional import; the library doesn't export them. Off the web: the app's package and signing certificate, read with `package_info_plus`, and the encrypted sessions' folder, `<application support>/just_cloud_services/`. On the web: nothing to read, and the page's encrypted storage |
| 2 | `options.dart`, `app_identity.dart` | `JustCloud.initialize` and `JustCloudOptions`, the defaults every class takes; the API key's header, and the package and signing certificate (Android) or bundle ID (iOS, macOS) sent with it |
| 3 | `players_api.dart`, `session_store.dart`, `google/` | The players API call by call, `Player` and `PlayersException`; where the session is kept: `defaultSessionStore()` gives an `EncryptedSessionStore` on Android and iOS and a `SharedPreferencesSessionStore` elsewhere; Google sign-in. `google.dart` picks `google_native.dart` (the browser comes back to a page the app serves on 127.0.0.1) or, on the web, `google_web.dart` (the page leaves for Google's and comes back) |
| 4 | `just_cloud_auth.dart` | `JustCloudAuth`: signing in, the session, and the access token every data call sends |
| 5 | `data_api.dart`, `storage.dart`, `player_text.dart` | `DataApi` and `DataException`: every data call, with the player's access token and the API key, renewing the token and trying a busy service again; the storage's rules and its signed uploads and downloads; the rules for the text players write |
| 6 | `just_cloud_data.dart`, `just_cloud_names.dart`, `just_cloud_leaderboards.dart`, `just_cloud_player_files.dart`, `just_cloud_shared_files.dart`, `just_cloud_community.dart`, `just_cloud_comments.dart`, `just_cloud_friends.dart`, `just_cloud_analytics.dart`, `just_cloud_remote_config.dart`, `just_cloud_files.dart` | One class per service. `JustCloudRemoteConfig` sends the API key alone, with no player; `JustCloudFiles` downloads the game's files from its host, with neither |
| | `lib/just_cloud_services_flutter_sdk.dart` | The public library. It exports `lib/src/` with `show` and `hide`, so helpers the files share (`readValues`, `codeOf`) stay out of games' reach |
| | `test/` | One `*_test.dart` per area; `fake_*.dart`, the servers in memory; `configured/`, the config fixtures and what `configure` writes from them |

A few rules hold the package together. Keep them:

- **Settings come in one order.** First what a class is given, then `JustCloud.initialize`'s options, then the `--dart-define`s. The options' API key goes only to the options' own game. A new setting follows the same order.
- **The key and the token go to the APIs only.** The players API and the data API get the API key (`x-just-key`) and the app's identity, and the data API the player's access token. The storage's signed addresses and the game's files on Play get neither: they aren't the APIs' addresses.
- **Players' secrets go over https.** Every API address, and every signed upload and download link, passes `isSafeAddress` (`address.dart`): https, or plain http only to this computer (`localHosts`), for a server run locally. A new address is checked the same way, through `apiAddress` or `isSafeAddress`.
- **Downloads stop at their size.** A download is read as it arrives and stops at the file's listed size, or at `maxBytes` (413 before downloading a file that's bigger). Game files stop at 100 MB (`maxGameFileBytes`) and `files.json` at 32 MB (`JustCloudFiles.maxListBytes`). A new download does the same, so no answer can fill the device's memory.
- **Refusal codes never change.** A refusal is a `PlayersException` (players API) or a `DataException` (data API). Its `message` is written for players, and a game may show it as it is. Its `code` is for the game's own code to tell refusals apart. Never rename or reuse a code. A new code goes in [CHANGELOG.md](CHANGELOG.md), and the pull request says it for the public docs' list of error codes.
- **Only a busy service is tried again.** `PlayersApi` and `DataApi` try a 503 that has a `Retry-After` again, up to three tries in all (their `tries`), with the pause it gives. A busy file storage (500 or 503) is tried again too, a second or more apart. A Google sign-in or link (its token works once) and a password change (its tries are counted) are sent once. A 429 is a limit, and its message says how long to wait: it is never tried again, and neither is `api-key-invalid`. `DataApi` also renews a refused access token once, then sends the call again.
- **Check before calling, with the server's rules.** `storage.dart` (paths, types and sizes), `player_text.dart` (titles, descriptions, comments and report notes), and the checks on community games and analytics events refuse what the server would, so a game learns what's wrong without a call. When the server's rules change, change these, and the fakes, in the same version.
- **What the device keeps must keep loading.** The SDK keeps the session under `just_cloud.{game}.session`: on Android and iOS encrypted by `just_storage` (`EncryptedSessionStore`, in `<application support>/just_cloud_services/`), and elsewhere in `shared_preferences`. The queued analytics events and the remote config values are in `shared_preferences`, under `just_cloud.{game}.events` and `.remote_config`. Players update the app and keep what is there, so never rename a key or the folder, and read what an earlier version wrote: `EncryptedSessionStore` moves in a session an older SDK kept in `shared_preferences` the first time it reads it, and falls back to `shared_preferences` while its file can't be used. Kept events or values that can't be read are dropped with a `debugPrint` line, never thrown. `{game}` is the environment's game (`skyline-sprint--dev`), so environments never share what is kept.
- **Generated options keep compiling.** Games commit the `just_cloud_options.dart` that `configure` wrote, and may update the SDK without running it again. A new version must still compile a file an earlier one wrote: add to `JustCloudOptions` (a new parameter has a default) and `JustCloudPlatform`, and never rename or remove what the file uses.
- **`configure` needs no Flutter.** `bin/configure.dart` imports only `src/configure.dart`, never the package's library, which brings Flutter in, and `configure.dart` and `config_file.dart` import no Flutter.
- **Web and WASM builds never reach `dart:io`.** pub.dev scores a package that does as not WASM-compatible. Code that needs `dart:io`, `dart:ffi` or `package_info_plus` goes in an `*_io.dart` file behind a conditional import (`if (dart.library.io)`), with a `*_web.dart` twin, as `app_info_*` and `session_folder_*` do. Google sign-in swaps `google_native.dart` for `google_web.dart` (`if (dart.library.js_interop)`), and only `google_web.dart` imports `package:web`. `test/web_imports_test.dart` follows the library's imports as a WASM build resolves them, and fails if one reaches `dart:io`, `dart:ffi`, `dart:html` or `package_info_plus`.
- **Time comes from the class.** A class that needs the time takes `now` (`DateTime.now` unless given), and `DataApi` takes `wait`, the pause between tries. Read the time through them, never with `DateTime.now()`, so tests move the clock and never wait.
- **No process-wide state** except `JustCloud.initialize`'s options and the app's identity, read once (`AppIdentity.current`). Everything else belongs to an instance.

---

## Running the Tests

Run every command from the repository root: `test/configure_test.dart` reads its fixtures from `test/configured/`, and `test/web_imports_test.dart` reads `lib/`.

```bash
# The whole suite.
flutter test

# One file.
flutter test test/friends_test.dart
```

**No test reaches the network.** The servers are in memory, in `test/fake_*.dart`, and answer through `http`'s `MockClient` as the real ones do: `FakePlayers` is the players API; `FakeData` is the data API, with its community games (`FakeCommunity`), comments (`FakeComments`), friends (`FakeSocial`) and file storage (`FakeStorage`) in their own files; `FakeRemoteConfig` is remote config. When the server's behaviour changes, change its fake in the same pull request.

**Writing tests.** Make the `JustCloudAuth` with a `MemorySessionStore` and the fake's `client`, and a service on a `DataApi` with `.using` (`JustCloudFriends.using(api)`). Pass `wait: (_) async {}` to the `DataApi`, so tries don't pause, and `now:` to the class you test, to move its clock. For Google, pass a fake `GoogleSignIn` as `google:`.

**What `configure` writes.** `test/configure_test.dart` compares the command's output with the files in `test/configured/`, which the suite compiles and `flutter analyze` checks. When you mean to change the output, write them again and check the diff:

```bash
JUST_CLOUD_UPDATE_GOLDENS=1 flutter test test/configure_test.dart
```

In PowerShell: `$env:JUST_CLOUD_UPDATE_GOLDENS='1'; flutter test test/configure_test.dart`, then `Remove-Item Env:JUST_CLOUD_UPDATE_GOLDENS`.

The fixtures are a made-up project, `skyline-sprint`, with `example` addresses. Never put a real project's config, keys or addresses in a test.

---

## Coding Guidelines

- **Formatting.** Code is formatted with `dart format`. This must report no changes:

  ```bash
  dart format --output=none --set-exit-if-changed lib test bin
  ```
- **Analysis.** `flutter analyze` must report no issues at all: no errors, warnings or infos. The rules are `flutter_lints`, in `analysis_options.yaml`.
- **Words.** A `message` a game may show is written for players: plain words that say what happened and what to do. What's for the developer (a missing setting, a config that doesn't fit the build) is a `StateError`, `ArgumentError`, `FormatException` or `UnsupportedError` that names the fix.
- **Logging.** Report a failure that doesn't throw with `debugPrint`, starting with the class name. Never log a token, a password or a player's name.
- **Documentation.** Give every public API you add a `///` doc comment, and a new file a library comment naming the design it follows. Describe user-visible changes in [CHANGELOG.md](CHANGELOG.md), under the version the release branch is for. Update [README.md](README.md) if the public API changes.
- **Tests.** Add or update tests for any behaviour you change. A bug fix comes with a test that fails without it.
- **Dependencies.** Do not add a dependency without discussing it in an issue first: every one ships in every game that uses the SDK.
- **Structure.** A new service is `lib/src/just_cloud_<name>.dart`, with a `.using(DataApi)` constructor for tests, exported from `lib/just_cloud_services_flutter_sdk.dart`. Its tests go in `test/<name>_test.dart`, and its part of the server in a fake. Other code imports the package's library, not files under `lib/src/`; only the tests and `bin/configure.dart` reach into `src/`.

---

## Submitting a Pull Request

Each version is built on its own branch, `release/x.y.z`, cut from `main` and merged into `main` when it ships. A fix goes in a patch version (x.y.Z) and a feature in a minor one (x.Y.0). If there's no release branch for the version your change belongs in, ask in the issue.

1. Create a topic branch from the release branch:
   ```bash
   git checkout -b fix/remote-config-stale-values release/x.y.z
   ```
   Name a feature's branch after its version: `feat/x.y.z-<topic>`.
2. Make your change, following the [Coding Guidelines](#coding-guidelines).
3. Check that everything passes:
   ```bash
   dart format --output=none --set-exit-if-changed lib test bin
   flutter analyze
   flutter test
   ```
4. Commit, as in [Commit Messages](#commit-messages).
5. Push to your fork and open a pull request against the release branch, not `main`. Say what changed and why. List any server change it needs, any `just_storage` change, and any change `just_game_services` will need. Say what it changes for games: the public API, the refusal codes, what the SDK keeps on the device, or what `configure` writes.
6. Answer review feedback.

Small pull requests are easier to review.

---

## Commit Messages

Write a one-line summary of what the commit does, naming the class or area it changes. Add a blank line and a body when the reason isn't plain from the summary.

**Examples:**
```
Add JustCloudFriends: follows, friends, blocks, feed and friends board
Fix EncryptedSessionStore losing a session written while its file failed
JustCloudAnalytics: drop a kept queue it can't read
```

---

## License

By contributing to the Just Cloud Services Flutter SDK you agree that your contributions will be licensed under the [BSD-3-Clause License](LICENSE).

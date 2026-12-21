# Changelog

## 1.4.0 (unreleased)

Needs Just Cloud Services 1.4.0, where each game sets up its own ways in
(docs/design/sign-in-methods.md in just_cloud_services).

- **Sign in with Apple:** `signInWithApple()` and `linkApple()`. iOS and
  macOS use Apple's own sheet, through aboutyou.com's `sign_in_with_apple`
  (now a dependency, reached only through its platform interface, so the
  SDK stays on every platform); the web, Android, Windows and Linux use
  Apple's page with the game's Services ID, through the return page
  `/players/apple/`, as Google's. The sign-in's code goes to the players
  API, which revokes the player's Apple tokens when they're deleted.
  `SignInMethod.apple` is new: a `switch` over `SignInMethod` needs a case
  for it.
- **Emails and password resets:** `addEmail`, `verifyEmail`,
  `signInWithEmail`, `requestPasswordReset` and `resetPassword`, for
  players with a username. `Player.email` is their confirmed email.
  `addEmail` takes the player's password, since an email can reset it.
- `changePassword` keeps the new access token the server answers with:
  after a new password, or signing out everywhere, an access token from
  before can't link an account or confirm an email (401
  `token-outdated`). `PlayersApi.changePassword` returns it.
- The config's and options' `appleServicesId`
  (`--dart-define=JUST_CLOUD_APPLE_SERVICES_ID`), written by `configure`.
  The Google client ID is now each game's own, in its config once Google
  sign-in is on.
- New refusal codes: `method-off` (a way in the game hasn't turned on),
  `code-wrong` and `email-limit`.
- **Economy and store purchases:** `JustCloudEconomy`, with `wallet()`,
  `buy`, `use`, `earn`, `redeemPlay` and `redeemAppStore`. The developer
  makes the currencies, items, earn rules and store products in the
  dashboard; the server keeps each player's balances and items, checks
  Google Play and App Store purchases with the store, grants each once,
  and takes back refunds. `CloudWallet.account` is what the game passes
  in_app_purchase as `applicationUserName`. New refusal codes:
  `not-enough`, `held-max`, `not-for-sale`, `not-consumable`,
  `earn-limit`, `purchase-pending`, `purchase-refused`, `purchase-taken`
  and `store-off`.
- `DataApi.call(retryBusy: false)`: a 503 comes back at once.
- **Push notifications (trial, Android):** `JustCloudPush`, with
  `register(token)`, `registerInstallation(fid)`, `unregister(id)` and
  `topic`. The game gets the registration from firebase_messaging with its
  own Firebase project; the developer sends from the dashboard.
- **Achievements:** `JustCloudAchievements`, with `all()`, `mine()`,
  `progress(id, n)` and `unlock(id)`. The developer makes them in the
  dashboard; the server keeps each player's progress, which only rises,
  and says which call unlocked one (`unlockedNow`).
- **A player's data as a file:** `JustCloudAuth.requestDataExport()` and
  `dataExport()`. The server makes one JSON file of everything the game
  keeps about the player and gives a link to download it, for 24 hours. New
  refusal code: `exports-daily-limit`.
- **Achievement rewards:** `CloudAchievement.reward` is what unlocking it
  gives from the game's economy, and `AchievementProgress.reward` (a
  `CloudReward`) what this unlock paid, with the player's new balances.
- **Extra boards for community games:** `publish` and `update` take
  `boards`, up to two of `CommunityBoardKind.levels`, `survival` and
  `fastest`, beside the game's own `board`; `CommunityGame.boards` lists
  them, each a `CommunityBoard` with its `kind`.
- Google and Apple share the page a game serves on 127.0.0.1 while a
  sign-in runs in a browser; Apple's waits on port 47127, Google's on
  47126.

## Unreleased

- **Google sign-in on Android uses Google's own account sheet**, in the
  game (Credential Manager, through flutter.dev's `google_sign_in_android`,
  now a dependency), instead of a browser. Behind a browser, Android 15 and
  later froze the waiting game and cut its network, so the sign-in never
  came back. Each sign-in asks for a token for the players' web client with
  a nonce of its own, as before, and sign-ins run one at a time.
  - Android games now need an Android OAuth client in the players' Google
    Cloud project for each key that signs them (debug, upload, Play App
    Signing's), with the package name and the key's SHA-1. Without one the
    sign-in throws "Google sign-in isn't set up for this app on Android: …".
  - `AndroidGoogleSignIn` is the Android flow; give it
    `platform: GoogleSignInAndroid.new` when the game uses
    `google_sign_in` itself. `createGoogleSignIn` takes `android:` to choose.
  - iOS, macOS, Windows and Linux keep the browser and the return page; the
    web is unchanged. The return page now asks "Sign in to {game} on this
    device?" (it said "computer", on phones too).

## 1.3.0

Friends, follows and blocks (docs/design/social.md in just_cloud_services),
remote config (docs/design/remote-config.md), and versioned game files. And
the SDK now works in any Flutter app: it needs no game engine.

- **Breaking: no engine.** The package no longer depends on
  `just_game_engine` or `just_game_services`. Just Game Engine games connect
  it to the engine with just_game_services 0.1.0, which depends on this
  package: its `JustCloudAuthProvider`, `JustCloudLeaderboardProvider`,
  `JustCloudAnalyticsService` and `JustCloudSync`.
- **Breaking: renames.** `JustCloudAuthProvider` is now `JustCloudAuth`, and
  `JustCloudLeaderboardProvider` is `JustCloudLeaderboards`; every class
  that took the first takes the second. `JustCloudAuth.signIn()` returns the
  `Player`, and `currentUser` is gone: `player.value` has the player, and
  the new `Player.defaultName` the "Player ABC234" name. `JustCloudLeaderboards`
  drops the engine's `submitScore`, `getTopScores` and `showLeaderboard`;
  `submit`, `top` and `myScore` are as before.
- **Breaking: moved.** `JustCloudSync` is in just_game_services.
  `JustCloudAnalytics` is no longer an engine service: call `start()` and
  `stop()` yourself, or give it to just_game_services'
  `JustCloudAnalyticsService`.
- `JustCloudFriends`: one-way follows (`follow`, `unfollow`, `following`,
  `followers`), friends by request (`request`, `cancelRequest`, `accept`,
  `decline`, `requests`, `friends`, `unfriend`), and blocks (`block`,
  `unblock`, `blocks`, `loadBlocks`, `blockedIds`, `isBlocked`). `counts`
  and `player(id)` say where the player stands. `feed` pages the newest
  community games by the creators the player follows; `friendsBoard` ranks
  a board's scores among the player and their friends. Only players with a
  username or Google use it (`canUse`). Blocking takes away any follow,
  friendship and request both ways and stops new ones, and the server
  leaves the blocked player's comments and community games out of the
  blocker's lists. Types: `SocialCounts`, `PlayerRelation`, `SocialPlayer`,
  `SocialPage`, `FriendsBoard`, and the enum `FriendRequestDirection`.
- `JustCloudRemoteConfig`: values the developer sets in the dashboard, per
  environment, read as the game runs. `defaults` in code, typed getters
  (`getBool`, `getInt`, `getDouble`, `getString`, `getJson`, `has`, `all`),
  `start` (the values kept on the device, then a fetch once they're older
  than `minimumFetchInterval`, an hour by default), `fetch`, and `changes`,
  the keys each fetch changed. It sends the app's API key alone: no player
  is needed, and it never throws from `start` for the network.
- `JustCloudFiles.url(path, etag:)` and `download(path, etag:)`: a game
  file's version by its etag, from its own address (`/files/_v/{etag}/…`),
  which Play keeps a day: no `files.json` read. A download is kept only if
  its `ETag` is the one asked for; otherwise the file as it is now.
- The players and data APIs may be behind CloudFront at
  `https://cloudservices.justunknown.com/api/players/` and `/api/data/`:
  the config file the dashboard and `configure` write gives those
  addresses. The old addresses keep working until the operator closes them
  (403 `address-closed`).
- New refusal codes: `blocked`, `self`, `no-player`, `follow-limit`,
  `request-limit`, `requests-full`, `friend-limit`, `friends-full`,
  `address-closed`, and 429 `too-many-requests` from the firewall (with
  `Retry-After`).
- On Android and iOS, the player's session is kept encrypted
  (`EncryptedSessionStore`: AES-256-GCM, by `just_storage`) in a folder of
  the SDK's own, `just_cloud_services` in the app's support directory. A
  session an older SDK kept in `shared_preferences` is moved in the first
  time it's read, so players stay signed in. `defaultSessionStore()` picks
  the store; desktop and the web keep `shared_preferences`.
- API addresses are https: the config file, `apiUrl:`, the
  `--dart-define`s and `PlayersApi` refuse any other, except http to this
  computer (`localhost`, `127.0.0.1`, `::1`, or the Android emulator's
  `10.0.2.2`) for a server run locally. Signed upload and download links
  are https too.
- Downloads are read as they arrive and stop at the file's listed size.
  `JustCloudPlayerFiles.download` and `JustCloudSharedFiles.download` take
  `maxBytes`, refusing (413) a bigger file before downloading it. Game
  files stop at 100 MB, and `files.json` at 32 MB.
- Web builds no longer load `package_info_plus` (the web sends the API key
  alone), so the SDK can be compiled to WASM.
- On pub.dev, under the BSD 3-Clause License.

## 1.2.0

Community games: games players make with a game and share with its other
players (docs/design/community.md in just_cloud_services); and comments on
the games a game shows (docs/design/comments.md).

- `JustCloudCommunity`: the feed (`list`, newest first, 50 a page; `mine`,
  `creator`), `get`, `content` (the game with its levels, from a signed
  download), `publish`, `update` (from its revision: a 409 says the
  revision now, in the new `DataException.rev`), `delete` and `report`
  (`offensive`, `spam`, `broken`, `cheating` or `other`, with a note).
  `canPublish` says whether the signed-in player has a username or Google:
  guests play and report games, and only players with an account publish.
  Titles, descriptions, cards, modes, level counts and sizes are checked
  before calling, with the server's rules. Types: `CommunityGame`,
  `CommunityPage`, `CommunityBoard`, `CommunityContent`,
  `CommunitySavedGame`, and the enums `CommunityGameState`,
  `CommunityHiddenBy`, `CommunityBoardOrder` and `CommunityReportReason`.
- A game published with a board gets one at once, `u-{id}`: its scores go
  through `JustCloudLeaderboardProvider.submit` as any board's.
- `JustCloudCommunity.saves(id)`: a `CommunitySaves`, the player's saves for
  one community game (10 keys, 16 KB), with `JustCloudData`'s keys, values
  and versions, kept apart from the player's own data; `savedGames()` lists
  the games they have saves for (up to 100) and `deleteAll()` frees one.
- Linking Google or a username keeps the new access token the players API
  answers with (from Just Cloud Services 1.2.0), so the player publishes at
  once. `PlayersApi.linkGoogle` and `linkUsername` answer a `LinkedPlayer`,
  a `Player` with that token.
- The data API's classes renew the access token once, as for a 401, when the
  server answers `account-required` (403) while the player here has an
  account: a token from before they linked one. A 401 `token-outdated` (a
  token from before community games) is renewed as any 401.
- `JustCloudComments`: a comment thread under each game a game shows, its
  own games' by an ID the game picks and each community game's
  (`communityThread(id)`, `u-{id}`): `list` (20 a page, newest or most
  liked first, with about how many comments and replies the thread has),
  `replies` (one level under a comment, oldest first), `write`, `reply`,
  `delete` (the writer's own, with its replies; a community game's creator
  removes others' under their game, hidden and kept for the developer),
  `like`, `unlike`, `report` (`offensive`, `spam`, `harassment` or `other`,
  with a note) and `counts` (up to 50 threads at once, for a feed). Only
  players with a username or Google write, reply and like; guests read and
  report. Threads, comment IDs, text (1 to 500 characters, on up to 10
  lines) and notes are checked before calling, with the server's rules.
  Types: `GameComment`, `CommentPage`, `CommentLike`, and the enums
  `CommentSort`, `CommentReportReason` and `CommentDeletion`.
- New refusal codes: `token-outdated`, `account-required`,
  `publishing-banned`, `terms-required`, `text-refused`, `creator-limit` and
  `community-full`; and for comments, `commenting-banned`, `comments-closed`,
  `thread-full`, `replies-full` and `comment-hidden`.

## 1.1.0

Apps, the config file, API keys and environments.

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
- Environments: a project's production and up to four more (`dev`, `uat`),
  each its own game `{project}--{name}` with its own config,
  `just_cloud_services.{name}.json`. The config reader takes its new
  `project` and `environment` fields (no `environment`: production) and
  checks the game is the environment's. `JustCloudOptions.environment` says
  which it is (`production` by default), and counts in equality.
- `configure` reads every `just_cloud_services.json` and
  `just_cloud_services.*.json` beside `pubspec.yaml`, or each `--config`
  given (as many as wanted), refuses configs of more than one project or two
  of one environment, and writes them all in one `just_cloud_options.dart`.
  `DefaultJustCloudOptions.currentPlatform` takes the environment
  `--dart-define=JUST_CLOUD_ENV=dev` names, production without it (or the
  only environment when there's no production config), and throws an
  `UnsupportedError` naming those it has for any other.
  `DefaultJustCloudOptions.forEnvironment(name)` and `.environments` are
  new; another environment's apps are `devAndroid`, `uatIos` and so on.
  `--android` and the others take an app ID once for each environment, the
  app ID saying which. `cloudEnvironment` is the `JUST_CLOUD_ENV` define.
- With one production config, `just_cloud_options.dart` keeps every app's
  options as they were, and `currentPlatform` now goes through
  `forEnvironment`, so that a build for another environment never takes
  production's.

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

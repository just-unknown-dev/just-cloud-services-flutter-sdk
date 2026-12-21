# Just Cloud Services Flutter SDK

Just Cloud Services for Flutter apps and games: player accounts (a game
signs its players in, and gets a player ID to keep their progress under),
and with the same sign-in, the player's data in the cloud, display names,
leaderboards, achievements, a wallet with store purchases, player files,
shared files, games players make (community games), comments on games, friends, follows and blocks, remote config and
analytics; and the game's own files, which need no sign-in. It needs no game
engine.

Each service is explained in the
[Just Cloud Services docs](https://cloudservices.justunknown.com/docs/).
Games not made with Flutter call the
[game HTTP API](https://cloudservices.justunknown.com/docs/api/) directly.

## Install

```text
flutter pub add just_cloud_services_flutter_sdk
```

It needs Flutter 3.47.1 or newer.

### Just Game Engine games

[just_game_services](https://pub.dev/packages/just_game_services) connects
this package to the engine's services: `JustCloudAuthProvider` for its
`AuthManager`, `JustCloudLeaderboardProvider` for its `LeaderboardManager`,
`JustCloudAchievementProvider` for its `AchievementManager`,
`JustCloudAnalyticsService`, which the engine starts and stops, and
`JustCloudSync`, which keeps the engine's currency and inventory in the
cloud (and its achievements, for a game without the Achievements service). Its README says which versions of this package each
of its releases supports.

## Before a game can sign players in

In the dashboard, the game has a project (its ID is the game's name, as in
`https://{game}.play.justunknown.com/`) with Player accounts added. The
public docs, at `https://cloudservices.justunknown.com/docs/`, cover setting
up each service.

## Configure your game

Each build of the game is one of its project's apps, with an API key that the
players API and the data API ask for. The project's Owner adds the apps in the
project's settings in the dashboard: an Android app's package and the SHA-256
fingerprints of its signing certificates, an iOS or macOS app's bundle ID, a
web app's addresses. Then:

1. **Download config** in the project's settings, and put
   `just_cloud_services.json` in the game's folder, beside its `pubspec.yaml`
   (and each other environment's config you build with, such as
   `just_cloud_services.dev.json`: see "Environments").
2. In that folder, run:

   ```text
   dart run just_cloud_services_flutter_sdk:configure
   ```

   It writes `lib/just_cloud_options.dart`, with each platform's app. When a
   platform has several apps (two Android packages, say), say which this game
   is, with its app ID: `--android skyline-sprint:android:7f3k2m9q1x` (or
   `--ios`, `--macos`, `--web`, `--windows`, `--linux`). `--config` and
   `--out` read and write elsewhere; `--help` says more.
3. As the game starts, before it makes anything of this package's:

   ```dart
   import 'just_cloud_options.dart';

   void main() {
     JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);
     runApp(const MyGame());
   }
   ```

   Every class takes the game, the APIs' addresses, the Google client ID and
   the API key from it, so `JustCloudAuth()` and `JustCloudFiles()`
   need no `game:`. On a platform the project has no app for,
   `currentPlatform` throws an `UnsupportedError` that says so.

The API key isn't a secret, as Firebase's aren't: it ships in every build, and
anyone can take it out of one. It keeps out someone who knows only the
project's ID, not someone with a copy of the build. Commit the config and
`just_cloud_options.dart` with the game. When the project's apps change,
download the config again and run `configure` again.

Every call to the players API and the data API sends the key (`x-just-key`).
Android builds send their package name and their signing certificate's
SHA-256 fingerprint with it, and iOS and macOS builds their bundle ID, read
from the running app with `package_info_plus`; web, Windows and Linux builds
send the key alone (a browser sends its own `Origin`). So register an Android
app's **SHA-256** fingerprints, not SHA-1: Play App Signing's key (in Play
Console, under App integrity), and the upload or debug key for test builds.
The file storage's signed addresses and Play's game files never get the key:
they aren't the APIs'.

When the project requires keys and the build has none, another project's, or
one whose app doesn't match (its package, certificate or bundle), calls are a
403 with the `code` `api-key-invalid`, and words that say what to fix. It's
never tried again, and doesn't end the session kept on the device. Signing
out and deleting the account need no key.

To read the config at run time instead (from an asset, say),
`JustCloudOptions.fromConfig(json)` gives the running platform's app, or the
`appId` given. Without a config, `--dart-define=JUST_CLOUD_API_KEY=jcs_…` sets
the key, beside the addresses' `--dart-define`s (see "Settings").

### Environments

A project has production and up to four more environments its team names,
such as `dev` and `uat`. Each is its own game, `{project}--{name}`
(`skyline-sprint--dev`), with its own players, data, files, analytics, apps and
API keys, so a dev build never reaches production's players or data, and the
device keeps each one's session, queued events and sync state apart. Each has
its own config: with the environment chosen in the dashboard, **Download
config** gives `just_cloud_services.dev.json`; production's is still
`just_cloud_services.json`.

Put every config you build with beside `pubspec.yaml`, and run `configure` as
before. It reads `just_cloud_services.json` and every
`just_cloud_services.*.json` there (or only the `--config`s given: give it once
for each), checks they're all one project's with no environment twice, and
writes one `lib/just_cloud_options.dart`:

- `DefaultJustCloudOptions.currentPlatform` takes the environment the build
  names with `--dart-define=JUST_CLOUD_ENV=dev`, and production without it.
  With no production config and no define, it takes the only environment
  there is, or throws an `UnsupportedError` naming those there are. A
  `JUST_CLOUD_ENV` it has no config for throws too: a dev build never falls
  back to production.
- `DefaultJustCloudOptions.forEnvironment('uat')` gives an environment's
  options for the platform the game runs on, and
  `DefaultJustCloudOptions.environments` the environments it has.
- Production's apps are `DefaultJustCloudOptions.android` and the others, as
  with one config; another environment's are `devAndroid`, `uatIos` and so on.
- `JustCloudOptions.environment` says which the options are for (`production`
  unless the config names another), for a debug overlay, say.

```text
flutter run                                    # production
flutter run --dart-define=JUST_CLOUD_ENV=dev   # dev
```

Each environment has its own apps, so `--android` and the others choose an
app in each. An app ID starts with its environment's game, so the option says
which environment it's for: give it once for each environment with several
apps on that platform.

```text
dart run just_cloud_services_flutter_sdk:configure \
  --android skyline-sprint:android:7f3k2m9q1x \
  --android skyline-sprint--dev:android:d3v8k2m9q1
```

With Flutter flavors, build each flavor with its environment:

```text
flutter run --flavor dev --dart-define=JUST_CLOUD_ENV=dev
flutter build appbundle --flavor production
```

A flavor with its own package or bundle ID (`com.example.skylinesprint.dev`)
is an app of its environment: add it to that environment in the dashboard,
and download its config again.

## Use

```dart
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';

import 'just_cloud_options.dart';

JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);
final auth = JustCloudAuth(); // or JustCloudAuth(game: 'dustline')
await auth.initialize(); // on the web, finishes a Google sign-in

// The player kept on this device, or a new anonymous one.
final player = await auth.signIn();
print(player.id); // the player ID
```

Its methods throw `PlayersException`, whose `message` is written for
players. Refusals a game may handle differently carry a `code` too (`taken`,
`locked`, `sign-up-limit`, `accounts-off`, `api-key-invalid` and others),
which, unlike the words, never changes. A player's `defaultName` is "Player"
and the start of their ID ("Player ABC234"), never the username:
`JustCloudNames` has the name the player chose.

| Method | Does |
|---|---|
| `signIn()` | Resumes the kept player, or makes an anonymous one |
| `signInWithGoogle()`, `signInWithApple()` | Signs in as a Google or Apple account's player in this game, or makes one |
| `signUpWithUsername(u, p)`, `signInWithUsername(u, p)` | Usernames: 3–20 letters, digits, `_`, `.`, `-`; passwords 8–128 characters |
| `linkGoogle()`, `linkApple()`, `linkUsername(u, p)` | Adds a way in to the signed-in player; their ID stays |
| `addEmail(email, password: p)`, `verifyEmail(code)` | Adds an email to a username, confirmed with a 6-digit code emailed to it |
| `signInWithEmail(email, p)` | Signs in with a confirmed email and the username's password |
| `requestPasswordReset(email)`, `resetPassword(email, code, p)` | A forgotten password: a code by email, then a new password; every session ends |
| `changePassword(current, next)` | Signs the player's other devices out; this one stays signed in |
| `requestDataExport()`, `dataExport()` | Has a file made of everything the game keeps about the player, and says when it's ready, with a link to open in the browser. Kept 24 hours |
| `deleteAccount()` | Deletes the player for good (app stores require it). It goes with the session kept on the device, so it works while the game has player accounts off |
| `signOut()` | Ends this device's session. Never throws: the device is signed out either way |
| `signOutEverywhere()` | Ends every device's session, this one's too: for a lost phone |
| `accessToken()` | An hour's proof of who the player is, for later services |
| `player` | A `ValueNotifier<Player?>` to follow sign-ins |

The game's developer turns each way in on in the dashboard (Player accounts ›
Sign-in methods): anonymous and usernames are on to start with; email, Google
and Apple are set up there first, and a call for one that's off is a 403 with
code `method-off`.

An anonymous player is only on this device: offer `linkGoogle()`,
`linkApple()` or `linkUsername()` before they'd lose it. A username's
forgotten password loses the account unless the player added an email
(`addEmail`), or linked Google or Apple too. A 409 from a link means that
account already has a player in the game; the game may offer to sign in as
that player instead (its progress replaces this one's).

A 429 is a limit, and its message says how long to wait: too many wrong
passwords for a username (a quarter of an hour), too many new players from
one network (an hour) or for the game today, or too many calls a minute.
Wrong current passwords in `changePassword` count towards the same lock as
signing in. A busy service (503) is tried again a few times, a second or
more apart, except a Google or Apple sign-in or link, a password change, and
the calls that send or check an emailed code.

### Google on the web

The page leaves for Google's and comes back through
`https://cloudservices.justunknown.com/players/google/`, which sends it on to
the game's own site and to no other. `signInWithGoogle()` never completes
there: the next `initialize()` (when the game starts) finishes it, and puts
any problem in `auth.googleError` for the game to show. Running locally
with `flutter run -d chrome`, it comes back to `http://localhost:{port}/`.

### Google on Android

Android games show Google's own account sheet, in the game (Credential
Manager, through flutter.dev's `google_sign_in_android`). No browser opens.
Google gives the game a token only if the game's Google Cloud project has
an Android OAuth client for it, one per signing key: the package name and
the SHA-1 of the debug key, the upload key, and Play App Signing's key once
the game is on Google Play. The dashboard lists them, with the steps
(Player accounts › Sign-in methods › Google › Set up): see
[On Android](https://cloudservices.justunknown.com/docs/sdk/accounts/#on-android).
The device needs Google Play services, and the app Android 7.0 (API 24) or
later, Flutter's default.

A game that also uses `google_sign_in` itself gives `JustCloudAuth` a
sign-in of its own, so the two don't share settings:
`JustCloudAuth(google: AndroidGoogleSignIn(game: …, clientId: …, platform: GoogleSignInAndroid.new))`.

### Google on iOS and desktops

iOS and desktop games open Google in the browser (in the game on iOS),
which comes back through the same return page. Since anything on the device
could ask for a sign-in to any game, that page asks the player "Sign in to
{game} on this device?" before sending the browser on to
`http://127.0.0.1:47126/`, where the game waits. The game takes only the
answer to its own sign-in there.

### Apple

iOS and macOS games show Apple's own sheet (through aboutyou.com's
`sign_in_with_apple`, which the SDK brings), for the app's bundle ID: turn on
the Sign in with Apple capability in Xcode. Everywhere else Apple's page
opens, for the game's Services ID: in the browser on Windows and Linux, in
the game on Android, and in place of the page on the web. It comes back
through `https://cloudservices.justunknown.com/players/apple/`, which, like
Google's, checks the sign-in was made for this game, then sends it on to the
game's own site, or, after asking the player, to `http://127.0.0.1:47127/`,
where the game waits. On the web, `initialize()` finishes it, and puts any
problem in `auth.appleError`.

Only the account's ID is kept, never its email or name. The sign-in's code
goes to the players API, which keeps a token to revoke the player's Apple
sign-in when they delete their account, as Apple requires.

### Email and password reset

A player with a username adds an email with `addEmail(email, password: p)`:
a 6-digit code goes to it, and `verifyEmail(code)` confirms it. It takes
their password, since an email can reset it. They can then sign in
with `signInWithEmail(email, password)`, and reset a forgotten password with
`requestPasswordReset(email)` and `resetPassword(email, code, newPassword)`.
Codes last 15 minutes and take 5 tries (code `code-wrong`); an address gets 5
emails an hour and 10 a day, a network asks for 10 an hour, and a game sends
1,000 a day (a 429 with code `email-limit`).
`requestPasswordReset` answers the same whether or not anyone has the email.
Emails come from `no-reply@justunknown.com` in the game's name, or from the
developer's own domain once it's verified.

### Settings

Without a config, the players API's address, the game's Google client ID,
its Apple Services ID and the API key are given at build time, or to the
constructor:

```text
flutter run --dart-define=JUST_CLOUD_PLAYERS_API=https://…/ \
            --dart-define=JUST_CLOUD_PLAYERS_GOOGLE_CLIENT_ID=….apps.googleusercontent.com \
            --dart-define=JUST_CLOUD_APPLE_SERVICES_ID=com.mygame.signin \
            --dart-define=JUST_CLOUD_API_KEY=jcs_…
```

```dart
JustCloudAuth(game: 'dustline', apiUrl: '…', googleClientId: '…', appleServicesId: '…', apiKey: 'jcs_…');
```

What a class is given comes first, then `JustCloud.initialize`'s options, then
the `--dart-define`s. The options' key goes only to their own game.

`--dart-define=JUST_CLOUD_ENV=dev` chooses the environment in
`just_cloud_options.dart` (see "Environments"). The game can read it as
`cloudEnvironment`, empty without it; `JustCloudOptions.environment` says
which environment's options it took.

The session is kept on the device, by `defaultSessionStore()`:

- **Android and iOS:** encrypted (AES-256-GCM, by `just_storage`) in a folder
  of the SDK's own, `just_cloud_services` in the app's support directory. A
  game's own `JustStorage.encrypted().clear()` leaves it alone. A session an
  older SDK kept in `shared_preferences` is moved in when it's first read.
  The key is kept beside the values, so the phone's backup still signs a
  player back in after a reinstall or on a new phone. It doesn't stop
  anyone who can read the app's whole folder, like a rooted phone.
- **Web:** `shared_preferences`, in the game's own site's storage.
- **Desktop:** `shared_preferences`, a file in the user's folder. Any program
  the user runs can read it; encrypting it wouldn't change that.

Pass your own `SessionStore` to keep it elsewhere, such as the OS keychain or
keystore. Android's keystore keys never leave the phone, so there a guest
player starts over after a reinstall or on a new phone.

## Cloud data, names, leaderboards and achievements

These call the data API with the signed-in player's access token, and
`JustCloudAuth`'s API key: sign in first. Its address comes from
`JustCloud.initialize`'s options; without them, give it at build time, or to
each class:

```text
flutter run --dart-define=JUST_CLOUD_DATA_API=https://…/
```

Their calls throw `DataException`, a `PlayersException`: one `catch` takes
both, `code` too. A token the API refuses is renewed once, and a busy service
(503) is tried again a few times; a 429 is a limit, never tried again, and
its message says how long to wait.

### The player's data

```dart
final data = JustCloudData(auth);
final version = await data.set('progress', {'level': 3});
final progress = await data.get('progress'); // value, version, updated
```

| Method | Does |
|---|---|
| `get(key)`, `getAll(keys:)` | The player's values; all of them without `keys` |
| `set(key, value)`, `setMany(values, delete:)`, `delete(key)` | Up to 10 changes, all or none |
| `getPublic(player)`, `setPublic(key, value)`, `deletePublic(key)` | Public data: any player of the game may read it (`me`, or a player ID) |
| `gameData(keys:)` | The game's values, which its developer sets in the dashboard |

Keys are 1–64 letters, digits, `_`, `.` or `-`. A value is any JSON up to
16 KB, and one call changes up to 32 KB of values; a player keeps up to 200
keys and 256 KB in a game. Give `ifVersion` (0: not there yet) to change a
key only if no other device has since: if one has, the 409's `versions` say
what they are now.

Each player, network and game has a budget of reads and writes a minute,
shares of what the cloud allows every game together. Saving a few KB every
few seconds is well within it; past it, calls are a 429 for the rest of the
minute. A busy cloud is a 503, which the SDK tries again on its own.

### Names

`JustCloudNames(auth)`: `name()` and `setName('Ana')`. A name is 3–20
letters, digits, spaces, `_`, `.` or `-`, in any script; rude ones are
refused, it changes at most once a minute, and until the player chooses one
it's "Player" and the start of their ID (so names like "Player ABC234" are
kept for that). Leaderboards show it.

### Leaderboards

The developer makes boards in the dashboard (an id like `high-scores`, which
is higher or lower better, best or latest score, when it resets, the range
of scores and how often a player may send one).

```dart
final boards = JustCloudLeaderboards(auth);
await boards.submit('high-scores', 1200);
final top = await boards.top('high-scores');
```

There's no built-in screen: the game draws what these return.

| Method | Does |
|---|---|
| `boards()` | The game's boards, with their current period and when it ends |
| `submit(board, score)` | Whether it improved the player's score, and their best |
| `top(board, period:, limit:)` | The top 1–100 of `current`, `previous`, `all` or a period like `2026-W50` |
| `previousTop(board)` | Yesterday's, last week's or last month's winners |
| `myScore(board, around:)` | The player's rank (up to 1,000; past that, none), with up to 10 scores either side |

### Achievements

The developer makes achievements in the dashboard (an id like `first-win`,
a name and description, a goal of steps, points, an icon from the game's
files, and whether it's hidden until unlocked), and turns on the
Achievements service.

```dart
final achievements = JustCloudAchievements(auth);
await achievements.unlock('first-win');
final step = await achievements.progress('collector', coins);
if (step.unlockedNow) showUnlocked(step.achievement);
if (step.reward case final reward?) showCoins(reward.balances['coins']);
```

| Method | Does |
|---|---|
| `all()` | The game's achievements in the developer's order, each with the player's progress; `hidden` counts the hidden ones not unlocked yet |
| `mine()` | Those the player has unlocked |
| `progress(id, n)` | Raises the player's progress to `n` steps, unlocking at the goal |
| `unlock(id)` | Unlocks it, whatever its goal |

Send the total so far, not the steps since the last call. Progress only
rises and stops at the goal; sending less, or to an unlocked achievement,
changes nothing. `unlockedNow` is true only for the call that unlocked it.
One achievement takes one call a second at most (a 429). The server checks
the number, not how the player got it, as with scores.

With Economy on, an achievement may have a `reward` of currencies and items:
the server pays it once, as the achievement unlocks, and the answer's
`reward` says what was granted and the new balances.

## Economy and store purchases

The developer makes the game's catalog in the dashboard: currencies, items
with their prices, earn rules (a daily bonus, a reward), and store
products, and turns on the Economy service. The server keeps each player's
balances and items, and changes them only by the catalog: the game never
sets a balance.

```dart
final economy = JustCloudEconomy(auth);
final wallet = await economy.wallet();
print(wallet.balance('coins'));
await economy.buy('potion', quantity: 2);
await economy.use('potion');
final bonus = await economy.earn('daily');
```

| Method | Does |
|---|---|
| `wallet()` | The catalog in the developer's order, with the player's balances, held items, earn rules' uses today, store products, and `account` for the stores |
| `buy(item, quantity:)` | Buys with the item's prices: `not-enough`, `held-max` or `not-for-sale` when it can't |
| `use(item, quantity:)` | Uses up a consumable the player holds |
| `earn(rule)` | Earns by an earn rule: `too-soon` or `earn-limit` (429) past its caps |
| `redeemPlay(packageName:, token:)` | Redeems a Google Play purchase |
| `redeemAppStore(transaction)` | Redeems an App Store purchase |

Store purchases are made with flutter.dev's
[in_app_purchase](https://pub.dev/packages/in_app_purchase), then redeemed:

```dart
final wallet = await economy.wallet();
final products = await InAppPurchase.instance.queryProductDetails(
  wallet.skus(Platform.isIOS ? CloudStore.appStore : CloudStore.play),
);
// Buying: the account makes the purchase this player's alone.
InAppPurchase.instance.buyConsumable(
  purchaseParam: PurchaseParam(
    productDetails: products.productDetails.first,
    applicationUserName: wallet.account,
  ),
  autoConsume: false, // The server consumes it once it's granted.
);
// In the purchase stream:
if (purchase.status == PurchaseStatus.purchased ||
    purchase.status == PurchaseStatus.restored) {
  final proof = purchase.verificationData.serverVerificationData;
  if (Platform.isIOS) {
    await economy.redeemAppStore(proof);
    await InAppPurchase.instance.completePurchase(purchase);
  } else {
    await economy.redeemPlay(packageName: 'com.example.mygame', token: proof);
  }
}
```

Each purchase grants once: sent again, it answers `already` and changes
nothing. On Google Play the server consumes or acknowledges the purchase
after granting it, so don't complete it in the game. A purchase that wasn't
redeemed (no connection, a 503, `purchase-pending`) stays with the store:
send it again later. A send isn't retried on its own, since the server takes
one purchase every 2 seconds a player. Refunded purchases are taken back by
the server.

## Push notifications (trial)

A trial, for Android. The developer adds Push to the game's project in the
dashboard, with the game's own Firebase project's service account, and sends
notifications from there: to everyone, to one player, or a test to one
device. The game gets the device's registration from
[firebase_messaging](https://pub.dev/packages/firebase_messaging) and
registers it for the signed-in player:

```dart
final push = JustCloudPush(auth);
final messaging = FirebaseMessaging.instance;
await messaging.requestPermission();
final token = await messaging.getToken();
if (token != null) await push.register(token);
messaging.onTokenRefresh.listen(push.register);
await messaging.subscribeToTopic(push.topic); // Sends to everyone.
```

| Member | Does |
|---|---|
| `register(token)` | Registers this device's FCM registration token for the player |
| `registerInstallation(fid)` | Registers it by its Firebase Installation ID instead, for a game that turned on firebase_messaging's FID registration |
| `unregister(id)` | The player's device gone: their notifications stop on it. Call it before signing out |
| `topic` | `jcs-{game}`, the topic sends to everyone go to |

A player has at most 5 devices: a sixth drops the one seen longest ago. A
device another player registers becomes theirs alone. A device registers at
most every 2 seconds (`too-soon`, 429).

## Storage and analytics

The developer adds Storage and Analytics to the game's project in the
dashboard. Player files, shared files and analytics need Player accounts too,
and call the data API (`JUST_CLOUD_DATA_API`, as above) with the signed-in
player's token; game files need neither. Every class checks paths, names,
parameters and sizes with the server's rules before calling, and refuses with
the `DataException` the server would give (400, or 413 for a size). A 403
means the service, or its part (player files, shared files), is off.

Paths, for game and player files, are 1–200 characters of letters, digits,
`.`, `_`, `-` and `/`, in parts separated by `/` that aren't empty and don't
start with `.`: `levels/1.json`, `saves/slot1.bin`. A content type is like
`image/png`, without parameters, up to 64 characters on each side of the `/`
(sent lowercase, as the server keeps it); by default it comes from the extension
(`.png`, `.jpg`, `.gif`, `.webp`, `.json`, `.txt`), or is
`application/octet-stream`.

### Game files

Files the developer uploads in the dashboard (up to 100 MB each, 1 GB a
game): levels, tuning, art added after release. They're public, served from
`https://{game}.play.justunknown.com/files/{path}` and listed in `/files.json`
there, and may be a minute old after a change.

```dart
final files = JustCloudFiles(game: 'dustline');
for (final file in await files.list()) print('${file.path} ${file.size}');
final level = await files.download('levels/1.json'); // kept in memory by etag
final art = files.url('art/sky.png'); // for anything that loads by URL
```

`download` keeps up to `maxCachedBytes` (32 MB) of files in memory, under
the etag each came with, and downloads a file again only when the list (read
again after a minute) has another etag for it. If the list can't be read, it
downloads the file anyway; and offline, it gives the copy it kept, however
old, unless the list it last read says the file has changed. Downloads of one
file at once share one request. A game without Storage, or without files
yet, is a 404.

### Player files

The signed-in player's private files: saves, replays, screenshots. Only they
can read them. Each player has a quota the developer sets (1–100 MB, 10 MB by
default) and up to 1,000 files, both shared with the files they share. When
the project's players' files together reach 20 GB, uploads are a 507 until
the developer lowers the quota or deletes some.

```dart
final files = JustCloudPlayerFiles(auth);
await files.upload('saves/slot1.bin', bytes); // replaces any file there
final save = await files.download('saves/slot1.bin');
final usage = await files.usage(); // bytes, quotaBytes, left
```

| Method | Does |
|---|---|
| `list()` | The player's files: path, size, type, updated |
| `upload(path, bytes, type:)` | The data API signs an upload, the bytes go straight to the file storage, then the data API commits them. Over the quota or the 1,000 files is a 413; past about 60 uploads an hour, a 429; a commit that clashes with another change, a 409 (upload it again); the project's 20 GB reached, a 507. None is retried by itself |
| `download(path)` | Its bytes, through a download the data API signs for 10 minutes |
| `delete(path)` | Deletes it |
| `usage()` | Bytes used (private and shared files) against the quota, and how many private files |

### Shared files

Files players share with every player of the game, newest first, with a name
(1–100 characters, on one line), an optional description (up to 500, which
may break lines) and the owner's display name. Neither may hold tabs, `\r` or
other control characters. They count against the owner's quota.

```dart
final shared = JustCloudSharedFiles(auth);
await shared.upload('Canyon run', levelBytes, description: 'Fast and narrow');
final page = await shared.list(); // 50 at a time
final more = await shared.list(cursor: page.next);
final level = await shared.download(page.files.first.id);
await shared.report(page.files.first.id, ReportReason.offensive);
```

| Method | Does |
|---|---|
| `list(mine:, cursor:)` | Visible files and the player's own hidden ones, or with `mine` only the player's own. Their own come with their `state` and `reports` |
| `upload(name, bytes, type:, description:)` | Signs, uploads and commits, as for player files |
| `download(id)` | Its bytes. A hidden file is a 404, except to its owner |
| `delete(id)` | Only its owner can |
| `report(id, reason)` | `spam`, `offensive`, `cheating` or `other`; once a player. At 5 reports a file is hidden until the developer looks at it in the dashboard |

### Analytics

`JustCloudAnalytics` sends the game's own events, and sessions by itself:
`session_start` when the game starts (or comes back after 30 minutes in the
background) and `session_end` with `seconds` (time in the foreground) when it
goes to the background or stops. Start it when the game starts, and stop it
when it closes:

```dart
final analytics = JustCloudAnalytics(auth);
await analytics.start();
analytics.logEvent('level_complete', {'level': 3, 'stars': 2, 'perfect': true});
// …
await analytics.stop();
```

- Event and parameter names are 1–40 lowercase letters, digits and `_`,
  starting with a letter; `session_start` and `session_end` are the client's
  own. An event has up to 10 parameters, each a string (up to 100
  characters, with no control characters such as line breaks or tabs, and no
  half of a character), a finite number or a bool. An event that breaks these
  is refused when it's logged, so it can't cost the rest of a request.
- **Never put personal data in parameters**: no names, emails, usernames,
  player IDs or text a player typed. The dashboard keeps each parameter's
  values as counts by value, so a name sent as a value would be kept. Use a
  small, fixed set of values (a level, a weapon), numbers and bools.
- Events are queued on the device (up to 1,000; the oldest go first) and sent
  up to 100, and 32 KB, a request: every 60 seconds, once 50 are waiting,
  when the game goes to the background, and on `flush()`. Events not sent go
  with the next start. They're sent only while a player is signed in; they
  carry no player ID past the data API. An event counts on the UTC day it was
  logged if that's today or yesterday when it arrives; events kept on the
  device longer count on the day they're sent.
- If the data API says Analytics is off (403), it stops for the rest of the
  run and drops new events; `stopped` says so. When a day's limit is reached
  (429: the player's or the network's events today, or the game's for a day),
  it keeps the queue and sends nothing more until the next UTC day. After any
  other 429 it waits a minute, then twice as long each time, up to half an
  hour. `retryAt` says when it sends again; `error` holds the last failure.
- Counts are approximate: the server can count a retried batch twice, and
  copies of the game on one device share one kept queue
  (`just_cloud.{game}.events`), so two tabs of a web game each save their
  queue over the other's and an event can be sent twice or never.

## Community games

Games players make with the game and share with its other players: levels
in the game's own format, a title, a description and a card for the feed,
and boards of its own. The developer turns community games on in the
dashboard's Storage settings (Storage and Player accounts must be on).

Any player reads the feed, plays the games and reports them. Only players
signed in with a username or Google publish (`canPublish`): a guest's
publish is a 403 `account-required`, so ask them to sign up or link an
account first. Show the player the game's community terms before they
publish, and send the version they accepted (`JustCloudCommunity.terms`).

```dart
final community = JustCloudCommunity(auth);
final game = await community.publish(
  title: 'Canyon run',
  description: 'Three jumps, then a fourth.',
  content: {'format': 1, 'levels': [level]},
  board: CommunityBoardOrder.high, // or .low: fastest win, in milliseconds
  boards: {CommunityBoardKind.levels}, // up to 2 more: levels won here
  terms: JustCloudCommunity.terms,
);
final page = await community.list(); // 50 at a time, newest first
final played = await community.content(page.games.first.id);
await boards.submit(game.board!.id, score); // a JustCloudLeaderboards
for (final extra in game.boards) {
  if (extra.open && extra.kind == CommunityBoardKind.levels) {
    await boards.submit(extra.id, levelsWon);
  }
}
final saves = community.saves(game.id);
await saves.set('level', 3);
```

| Method | Does |
|---|---|
| `list(cursor:, mine:, creator:)` | Live games and the player's own hidden ones, newest first; with `mine` only the player's own, with `creator` one player's. Their own come with `hiddenBy`, `reports` and `guestReports` |
| `get(id)`, `content(id)` | The game; with its levels, from a download signed for 10 minutes. A hidden game is a 404, except to its creator |
| `publish(title:, description:, card:, mode:, content:, board:, boards:, terms:)` | Its title is 1–40 characters on one line, the description up to 300, the card up to 2 KB as JSON, and `content` a JSON object with 1–10 `levels`, up to 256 KB. Every word is checked (`text-refused`) |
| `update(id, rev:, …, board:, closeBoard:, boards:)` | In place, from its revision: the ID, boards, scores and saves stay. `boards` says which extra ones are open; left out, they stay as they are. A 409 says its `rev` now |
| `delete(id)` | Only its creator can; its boards and saves go too |
| `report(id, reason, note:)` | `offensive`, `spam`, `broken`, `cheating` or `other`, once a player. Reports by players with an account from five places (addresses) hide it until the developer looks; guests' are counted but never hide one |
| `saves(id)` | A `CommunitySaves`: 10 keys and 16 KB for that game, as `JustCloudData` (`get`, `getAll`, `set`, `setMany`, `delete`), and `deleteAll` |
| `savedGames()` | The games the player has saves for, up to 100 |

A player publishes up to 20 games (hidden ones count) and 10 publishes or
updates an hour, from 30 tries (refused ones count); a project holds 100,000. A board ranks the best score
(`high`, 0–1,000,000,000) or the fastest win (`low`, 500–3,600,000 ms),
keeps each player's best, never resets, and takes a score every 2 seconds.

A game may have up to two extra boards beside its own, of three kinds:

| `CommunityBoardKind` | Ranks |
|---|---|
| `levels` | Levels won, the most first (0–1,000) |
| `survival` | The longest survival, in milliseconds (up to a day) |
| `fastest` | The fastest win, in milliseconds (500–3,600,000) |

`game.boards` lists them with their IDs, which `JustCloudLeaderboards` reads
and scores as any board's. Extra boards need Just Cloud Services 1.4.0.

A player blocks a creator with `JustCloudFriends.block`.

## Comments

A comment thread under each game the game shows: its own games, by an ID the
game picks (1–48 of `a-z`, `0-9`, `_` and `-`, not starting `u-`, such as
`moss_run`), and each community game, `u-{id}`
(`JustCloudComments.communityThread(id)`). Comments newest or most liked
first, one level of replies under a comment, likes on both, and reports to
the developer. The project's Owner turns comments on in the dashboard's
Storage settings (Storage and Player accounts must be on; a community game's
thread needs community games on too).

Any player reads comments and reports them. Only players signed in with a
username or Google write, reply and like (those
`JustCloudCommunity.canPublish` lets publish): a guest's is a 403
`account-required`, so ask them to sign up or link an account first. There's
no editing, and nothing is pushed: read a thread when the game shows it, and
`counts` for a feed.

```dart
final comments = JustCloudComments(auth);
final page = await comments.list('moss_run'); // 20 at a time, newest first
final liked = await comments.list('moss_run', sort: CommentSort.top);
await comments.write('moss_run', 'Level 3 took me an hour.');
await comments.reply('moss_run', page.comments.first.id, 'Same here.');
await comments.like('moss_run', page.comments.first.id);
final thread = JustCloudComments.communityThread(game.id); // u-{id}
final counts = await comments.counts(['moss_run', 'canyon', thread]);
```

| Method | Does |
|---|---|
| `list(thread, sort:, after:)` | Live comments and the player's own hidden ones (`hidden`), newest first, or with `CommentSort.top` most liked first (live ones only). `total` is about how many comments and replies players see. A page may hold fewer than 20 with more after it: go on while `next` isn't null |
| `replies(thread, commentId, after:)` | The comment's replies, oldest first |
| `write(thread, text)`, `reply(thread, commentId, text)` | Text is 1–500 characters after trimming, on up to 10 lines, with no control or hidden characters. Every word is checked (`text-refused`). Replies are one level deep, up to 200 under a comment, and none under a hidden one |
| `delete(thread, commentId)` | The player's own, a comment with its replies: `CommentDeletion.deleted`. Under the player's own community game, another player's: `removed`, hidden from players and kept for the developer |
| `like(thread, commentId)`, `unlike(thread, commentId)` | Whether the player likes it, and its likes, now. Not their own |
| `report(thread, commentId, reason, note:)` | `offensive`, `spam`, `harassment` or `other`, once a player. Reports by players with an account from five places (addresses) hide it until the developer looks; guests' are counted but never hide one |
| `counts(threads)` | About how many comments and replies players see in each of up to 50 threads |

A player writes 20 comments and replies an hour, from 60 tries (refused ones
count), and likes or unlikes 300 and reports 30; a thread holds 5,000
comments. A player the developer banned from commenting gets a 403
`commenting-banned`; a community game's thread is closed while the game is
hidden (409 `comments-closed`) and goes with it.

## Friends, follows and blocks

Players follow each other one way, become friends both ways by a request the
other accepts, and block players they don't want to hear from. The Following
feed shows community games by the creators a player follows, and a friends
board a leaderboard's scores among a player and their friends. It needs
Player accounts (the feed needs community games on, the board
Leaderboards). Only players signed in with a username or Google use it
(`canUse`): a guest's call is a 403 `account-required`. Nothing is pushed:
read a list when the game shows it.

```dart
final friends = JustCloudFriends(auth);
await friends.follow(game.creator);
final atOnce = await friends.request(otherId); // true: they'd asked too
final waiting = await friends.requests(); // received, 50 at a time
await friends.accept(waiting.players.first.player);
final feed = await friends.feed(); // a CommunityPage, newest first
final board = await friends.friendsBoard('high-scores');
await friends.loadBlocks(); // then friends.isBlocked(id)
```

| Method | Does |
|---|---|
| `counts()` | The player's `following`, `followers`, `friends`, `requestsIn`, `requestsOut` and `blocks`, and the server's `limits` |
| `player(id)` | Another player's counts, and what's between the two: `following`, `followedBy`, `friend`, `request` (`incoming`, `outgoing` or null) and `blocked` |
| `follow(id)`, `unfollow(id)` | Whether the player follows them now. Again, or undoing what isn't there, changes nothing |
| `request(id)`, `cancelRequest(id)` | Asks them to be friends: true when they're friends at once, because `id` had asked the player too |
| `accept(id)`, `decline(id)` | `id`'s request: friends both ways, or declined (`id` isn't told). Accepting none is a 404 |
| `unfriend(id)` | No longer friends, both sides |
| `block(id)`, `unblock(id)` | Blocking removes any follow, friendship and request between the two, both ways, and stops new ones (403 `blocked`); unblocking brings none back |
| `following()`, `followers()`, `requests(incoming:)`, `friends()`, `blocks()` | A page of up to 50 players by ID (`player`, `name`, `at`): go on with `after:` while `next` isn't null |
| `feed(cursor:)` | Community games by the 100 creators the player followed most recently, newest first, as `JustCloudCommunity.list` answers |
| `friendsBoard(board, period:)` | The board's scores of the player and their friends, best first, ranked 1 to n among them |
| `loadBlocks()`, `blockedIds`, `isBlocked(id)` | The IDs the player blocks, read page by page and kept up by `block` and `unblock` |

The server leaves the players a player blocks out of the comments and
community games it answers them; a list the game holds from a cache isn't,
so leave out `blockedIds` from it. A player follows up to 2,000 players
(409 `follow-limit`), has 50 requests waiting sent (`request-limit`) and 500
received (`requests-full` for the sender), 500 friends (`friend-limit`, or
`friends-full` for the other's), and blocks 1,000 (`block-limit`); 300
changes an hour, and 60 friend requests (429 `too-many-requests`). The
player's own ID is a 400 `self`, an ID that isn't a player's a 404
`no-player`.

## Develop

`pubspec_overrides.yaml` points `just_storage` at the engine's workspace,
next to this folder (`../../JustGameEngine/just_game_engine_workspace`), so a
change there can be tried here before it's released. The published package
leaves it out.

```text
flutter pub get
flutter analyze
flutter test
```

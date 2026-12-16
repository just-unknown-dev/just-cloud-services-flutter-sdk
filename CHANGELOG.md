# Changelog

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

/// Friends, follows and blocks between a game's players: one-way follows,
/// friends both ways by a request the other accepts, blocks, the Following
/// feed and a board's scores among friends (docs/design/social.md).
library;

import 'dart:collection';

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth_provider.dart';
import 'just_cloud_community.dart';
import 'just_cloud_leaderboards.dart';

/// Which way a friend request waits between the player and another.
enum FriendRequestDirection {
  /// The other player asked the player (`in`): they accept or decline it.
  incoming,

  /// The player asked the other (`out`): they take it back, or wait.
  outgoing,
}

/// The player's own counts, and the server's limits.
class SocialCounts {
  /// Counts with these numbers.
  const SocialCounts({
    required this.following,
    required this.followers,
    required this.friends,
    required this.requestsIn,
    required this.requestsOut,
    required this.blocks,
    this.limits = const {},
  });

  /// [json] as `GET social` answers: `{following, followers, friends,
  /// requestsIn, requestsOut, blocks, limits}`.
  factory SocialCounts.fromJson(Map<String, Object?> json) => SocialCounts(
    following: intOf(json, 'following'),
    followers: intOf(json, 'followers'),
    friends: intOf(json, 'friends'),
    requestsIn: intOf(json, 'requestsIn'),
    requestsOut: intOf(json, 'requestsOut'),
    blocks: intOf(json, 'blocks'),
    limits: {
      for (final MapEntry(:key, :value) in objectOf(json, 'limits').entries)
        if (value is num) key: value.toInt(),
    },
  );

  /// How many players the player follows, and how many follow them.
  final int following;
  final int followers;

  /// How many friends they have.
  final int friends;

  /// Friend requests waiting: received, and sent.
  final int requestsIn;
  final int requestsOut;

  /// How many players they block.
  final int blocks;

  /// The server's limits, by name, as it sends them: the numbers, not
  /// what's left.
  final Map<String, int> limits;
}

/// Another player as the player sees them: their counts, and what's
/// between the two.
class PlayerRelation {
  /// A player with these details.
  const PlayerRelation({
    required this.player,
    required this.name,
    required this.followerCount,
    required this.followingCount,
    required this.friendCount,
    required this.following,
    required this.followedBy,
    required this.friend,
    this.request,
    required this.blocked,
  });

  /// [json] as `GET social/players/{id}` answers: `{player, name,
  /// followers, following, friends, relation: {following, followedBy,
  /// friend, request, blocked}}`.
  factory PlayerRelation.fromJson(Map<String, Object?> json) {
    final relation = objectOf(json, 'relation');
    return PlayerRelation(
      player: stringOf(json, 'player'),
      name: stringOf(json, 'name'),
      followerCount: intOf(json, 'followers'),
      followingCount: intOf(json, 'following'),
      friendCount: intOf(json, 'friends'),
      following: relation['following'] == true,
      followedBy: relation['followedBy'] == true,
      friend: relation['friend'] == true,
      request: switch (relation['request']) {
        'in' => FriendRequestDirection.incoming,
        'out' => FriendRequestDirection.outgoing,
        _ => null,
      },
      blocked: relation['blocked'] == true,
    );
  }

  /// Their ID, and the name they go by now.
  final String player;
  final String name;

  /// How many players follow them, how many they follow, and how many
  /// friends they have.
  final int followerCount;
  final int followingCount;
  final int friendCount;

  /// Whether the player follows them, and they the player.
  final bool following;
  final bool followedBy;

  /// Whether the two are friends.
  final bool friend;

  /// A friend request waiting between the two, and which way; null for
  /// none.
  final FriendRequestDirection? request;

  /// Whether the player blocks them.
  final bool blocked;
}

/// A player in one of the player's lists: someone they follow, a follower,
/// a friend, a request, or someone they block.
class SocialPlayer {
  /// A player with these details.
  const SocialPlayer({
    required this.player,
    required this.name,
    required this.at,
  });

  /// [json] as the lists send it: `{player, name, at}`.
  factory SocialPlayer.fromJson(Map<String, Object?> json) => SocialPlayer(
    player: stringOf(json, 'player'),
    name: stringOf(json, 'name'),
    at:
        timeOf(json, 'at') ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );

  /// Their ID, and the name they go by now: "Player XXXXXX" for one who
  /// never chose one, or whose name is gone.
  final String player;
  final String name;

  /// When it began: the follow, the friendship, the request or the block.
  final DateTime at;
}

/// A page of one of the player's lists, by ID.
class SocialPage {
  /// [players], and the [next] page's cursor.
  const SocialPage({required this.players, this.next});

  /// [json] as the lists answer: `{players, next}`.
  factory SocialPage.fromJson(Map<String, Object?> json) => SocialPage(
    players: [
      for (final player in listOf(json, 'players'))
        SocialPlayer.fromJson(player),
    ],
    next: json['next'] is String && (json['next'] as String).isNotEmpty
        ? json['next'] as String
        : null,
  );

  /// Up to 50 players, by ID.
  final List<SocialPlayer> players;

  /// Give it back as `after` for the next page; null on the last.
  final String? next;
}

/// A board's scores among the player and their friends.
class FriendsBoard {
  /// The [scores] of [board]'s [period] among the player's [friends].
  const FriendsBoard({
    required this.board,
    required this.period,
    required this.friends,
    required this.scores,
  });

  /// [json] as `GET boards/{board}/friends` answers: `{board, period,
  /// friends, scores}`; [board] stands in for an answer without the
  /// board's ID.
  factory FriendsBoard.fromJson(
    Map<String, Object?> json, {
    String board = '',
  }) => FriendsBoard(
    board: json['board'] is Map<String, Object?>
        ? stringOf(json['board'] as Map<String, Object?>, 'id', board)
        : stringOf(json, 'board', board),
    period: stringOf(json, 'period'),
    friends: intOf(json, 'friends'),
    scores: [for (final row in listOf(json, 'scores')) ScoreRow.fromJson(row)],
  );

  /// The board's ID.
  final String board;

  /// The period the scores are from: `all`, or like `2026-12-11`,
  /// `2026-W50`, `2026-12`.
  final String period;

  /// How many friends the player has: [scores] holds those with a score in
  /// the period.
  final int friends;

  /// The player's score and their friends', best first, ranked 1 to n
  /// among them ([ScoreRow.rank]).
  final List<ScoreRow> scores;
}

/// Friends, follows and blocks between the game's players. A player follows
/// others one way, and becomes friends with one both ways by a request the
/// other accepts; they block players they don't want to hear from. The
/// [feed] shows community games by the creators the player follows, and
/// [friendsBoard] a board's scores among their friends. Nothing is pushed:
/// read a list when the game shows it.
///
/// ```dart
/// final friends = JustCloudFriends(players);
/// await friends.follow(game.creator);
/// if (await friends.request(otherId)) print('Friends at once');
/// final waiting = await friends.requests(); // received, 50 at a time
/// await friends.accept(waiting.players.first.player);
/// final board = await friends.friendsBoard('high-scores');
/// await friends.loadBlocks(); // then friends.isBlocked(id) for cached lists
/// ```
///
/// It needs Player accounts; [feed] needs the game's Storage with community
/// games on, and [friendsBoard] its Leaderboards. Only players signed in
/// with a username or Google ([canUse]) use it: a guest's call is a 403
/// `account-required`, so ask them to sign up or link an account first.
///
/// Blocking a player removes any follow, friendship and request between the
/// two, both ways, and stops new ones; unblocking brings none back. The
/// server leaves the players the player blocks out of the comments and
/// community games it answers them. A list the game holds from a cache
/// isn't: leave out the players in [blockedIds] ([loadBlocks] once at the
/// start, then [block] and [unblock] keep it).
///
/// Calls throw [DataException]:
///
/// - Every call: 401 `player-deleted` for a deleted player (a token from
///   before friends, 401 `token-outdated`, is renewed once, and so is a
///   403 `account-required` from before the player linked an account); 403
///   `account-required` for a guest.
/// - Calls on another player (`id`): 404 `no-player` for an ID that isn't
///   a player's shape (an empty one checked), and for [follow], [request],
///   [accept] and [block] a deleted player's; 400 `self` for the player's
///   own.
/// - [follow], [request] and [accept]: 403 `blocked` while either player
///   blocks the other.
/// - [follow]: 409 `follow-limit` at 2,000 follows.
/// - [request]: 409 `request-limit` at 50 requests waiting sent, and
///   `requests-full` at 500 waiting for the other player.
/// - [request] (when it makes friends at once) and [accept]: 409
///   `friend-limit` at the player's 500 friends, and `friends-full` at the
///   other's.
/// - [accept]: 404 when there's no request to accept.
/// - [block]: 409 `block-limit` at 1,000 blocks.
/// - Changes ([follow], [unfollow], [request], [cancelRequest], [accept],
///   [decline], [unfriend], [block], [unblock]): 429 `too-many-requests`
///   past 300 an hour, or 60 friend requests.
/// - [feed]: 403 `service-off` when community games are off.
/// - [friendsBoard]: 404 for no such board.
/// - Lists: 400 for an `after` or `cursor` that isn't a page's `next`.
class JustCloudFriends {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudFriends(
    JustCloudAuthProvider auth, {
    String? apiUrl,
    http.Client? client,
  }) : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudFriends.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The most players a player follows.
  static const maxFollows = 2000;

  /// The most friend requests a player has waiting: sent, and received.
  static const maxRequestsOut = 50;
  static const maxRequestsIn = 500;

  /// The most friends a player has.
  static const maxFriends = 500;

  /// The most players a player blocks.
  static const maxBlocks = 1000;

  /// The most players a list's page holds.
  static const pageSize = 50;

  /// The IDs the player blocks, as this knows them.
  final _blocked = <String>{};

  /// The player [_blocked] is for.
  String? _blocksOf;

  /// How many [loadBlocks] are running, and the blocks and unblocks made
  /// meanwhile, which their answers may be from before.
  var _loads = 0;
  final _changedWhileLoading = <String, bool>{};

  /// Whether the signed-in player may use friends: they have a username or
  /// Google. Guests sign up or link an account first.
  bool get canUse {
    final player = _api.auth.player.value;
    return player != null && !player.isAnonymous;
  }

  /// The IDs of the players the signed-in player blocks, as [loadBlocks]
  /// read them and [block] and [unblock] changed them since: empty until
  /// then, and for another player than the one they're for. Leave these
  /// players out of lists the game holds from caches.
  Set<String> get blockedIds => _blocksOf != null && _blocksOf == _me
      ? UnmodifiableSetView(_blocked)
      : const {};

  /// Whether the signed-in player blocks the player [id], by [blockedIds].
  bool isBlocked(String id) => blockedIds.contains(id);

  /// The player's own counts, and the server's limits.
  Future<SocialCounts> counts() async =>
      SocialCounts.fromJson(await _api.call('GET', 'social'));

  /// The player [id] as the player sees them: their counts, and whether the
  /// two follow each other, are friends, have a request waiting, or the
  /// player blocks them.
  Future<PlayerRelation> player(String id) async => PlayerRelation.fromJson(
    await _api.call('GET', 'social/players/${_checked(id)}'),
  );

  /// Follows the player [id]: whether the player follows them now (true).
  /// Following them again changes nothing.
  Future<bool> follow(String id) async =>
      (await _api.call('PUT', 'social/follows/${_checked(id)}'))['following'] ==
      true;

  /// Stops following the player [id]: whether the player follows them now
  /// (false). Without a follow, nothing changes.
  Future<bool> unfollow(String id) async =>
      (await _api.call(
        'DELETE',
        'social/follows/${_checked(id)}',
      ))['following'] ==
      true;

  /// A page of up to 50 players the player follows, by ID. Give the last
  /// page's [SocialPage.next] as [after] for the next.
  Future<SocialPage> following({String? after}) =>
      _list('social/follows', after: after);

  /// A page of up to 50 players who follow the player, by ID, as
  /// [following].
  Future<SocialPage> followers({String? after}) =>
      _list('social/followers', after: after);

  /// Asks the player [id] to be friends: whether they're friends at once,
  /// because [id] had asked the player too (otherwise the request waits
  /// for [id] to accept it). Asking again changes nothing.
  Future<bool> request(String id) async =>
      (await _api.call('PUT', 'social/requests/${_checked(id)}'))['friend'] ==
      true;

  /// Takes back the player's request to [id]. Without one, nothing changes.
  Future<void> cancelRequest(String id) async {
    await _api.call('DELETE', 'social/requests/${_checked(id)}');
  }

  /// Accepts [id]'s request: the two are friends. Without a request from
  /// [id], a 404.
  Future<void> accept(String id) async {
    await _api.call('POST', 'social/requests/${_checked(id)}/accept');
  }

  /// Declines [id]'s request; [id] isn't told. Without one, nothing
  /// changes.
  Future<void> decline(String id) async {
    await _api.call('POST', 'social/requests/${_checked(id)}/decline');
  }

  /// A page of up to 50 friend requests waiting, by ID: the ones the player
  /// received, or with [incoming] false the ones they sent. Give the last
  /// page's [SocialPage.next] as [after] for the next.
  Future<SocialPage> requests({bool incoming = true, String? after}) =>
      _list('social/requests', box: incoming ? 'in' : 'out', after: after);

  /// A page of up to 50 of the player's friends, by ID. Give the last
  /// page's [SocialPage.next] as [after] for the next.
  Future<SocialPage> friends({String? after}) =>
      _list('social/friends', after: after);

  /// Ends the friendship with [id], on both sides. Without one, nothing
  /// changes.
  Future<void> unfriend(String id) async {
    await _api.call('DELETE', 'social/friends/${_checked(id)}');
  }

  /// Blocks the player [id]: any follow, friendship and request between the
  /// two goes, both ways, and neither follows or asks the other while it
  /// stands. [id] joins [blockedIds].
  Future<void> block(String id) async {
    await _api.call('PUT', 'social/blocks/${_checked(id)}');
    _remember(id, blocked: true);
  }

  /// Unblocks the player [id]; nothing that blocking removed comes back.
  /// [id] leaves [blockedIds].
  Future<void> unblock(String id) async {
    await _api.call('DELETE', 'social/blocks/${_checked(id)}');
    _remember(id, blocked: false);
  }

  /// A page of up to 50 players the player blocks, by ID. Give the last
  /// page's [SocialPage.next] as [after] for the next.
  Future<SocialPage> blocks({String? after}) =>
      _list('social/blocks', after: after);

  /// Reads every player the player blocks, page by page, into [blockedIds]:
  /// those IDs.
  Future<Set<String>> loadBlocks() async {
    final owner = _me;
    if (_loads++ == 0) _changedWhileLoading.clear();
    final ids = <String>{};
    try {
      String? after;
      do {
        final page = await blocks(after: after);
        ids.addAll(page.players.map((p) => p.player));
        after = page.next;
      } while (after != null);
    } finally {
      _loads--;
    }
    if (owner != null && owner == _me) {
      for (final MapEntry(:key, :value) in _changedWhileLoading.entries) {
        value ? ids.add(key) : ids.remove(key);
      }
      _blocked
        ..clear()
        ..addAll(ids);
      _blocksOf = owner;
    }
    return blockedIds;
  }

  /// A page of up to 50 community games by the creators the player follows
  /// (the 100 they followed most recently), newest first, as
  /// [JustCloudCommunity.list] answers: hidden games, and games by players
  /// the player blocks, left out. Give the last page's [CommunityPage.next]
  /// as [cursor] for the next.
  Future<CommunityPage> feed({String? cursor}) async => CommunityPage.fromJson(
    await _api.call('GET', 'social/feed', query: {'cursor': ?cursor}),
  );

  /// The scores of [board]'s [period] (`current`, `previous`, `all`, or one
  /// like `2026-12-11`, `2026-W50` or `2026-12`) among the player and their
  /// friends, best first, ranked among them.
  Future<FriendsBoard> friendsBoard(
    String board, {
    String period = 'current',
  }) async => FriendsBoard.fromJson(
    await _api.call(
      'GET',
      'boards/${Uri.encodeComponent(board)}/friends',
      query: {'period': period},
    ),
    board: board,
  );

  /// Lets go of the HTTP client it made.
  void dispose() => _api.close();

  // ── Inside ────────────────────────────────────────────────────────────────

  String? get _me => _api.auth.player.value?.id;

  Future<SocialPage> _list(String path, {String? box, String? after}) async =>
      SocialPage.fromJson(
        await _api.call('GET', path, query: {'box': ?box, 'after': ?after}),
      );

  /// [id] made the player's block ([blocked]) or not, in [blockedIds].
  void _remember(String id, {required bool blocked}) {
    final me = _me;
    if (_blocksOf != me) {
      _blocked.clear();
      _blocksOf = me;
    }
    blocked ? _blocked.add(id) : _blocked.remove(id);
    if (_loads > 0) _changedWhileLoading[id] = blocked;
  }

  /// [id], encoded for a path; an empty one is no player's.
  static String _checked(String id) {
    if (id.isEmpty) {
      throw const DataException(404, [
        'There is no player with no ID.',
      ], code: 'no-player');
    }
    return Uri.encodeComponent(id);
  }
}

part of 'fake_data.dart';

/// Follows, friends and blocks in memory, as the data function answers
/// `social…` and `boards/{board}/friends` (docs/design/social.md): enough
/// of its rules for the SDK's tests, not all of them. The Following feed
/// reads [FakeData.community]'s games, and the friends board
/// [FakeData.scores].
class FakeSocial {
  FakeSocial._(this._data);

  final FakeData _data;

  /// How many players a list's page holds.
  var page = 50;

  /// The limits: follows made, requests waiting sent and received, friends
  /// (each side), blocks made.
  var maxFollows = 2000;
  var maxRequestsOut = 50;
  var maxRequestsIn = 500;
  var maxFriends = 500;
  var maxBlocks = 1000;

  /// While set, changes are past the hour's limit.
  var limited = false;

  /// Players deleted.
  final deleted = <String>{};

  /// Player ID -> `{KIND}#{id}` -> when, as the data table keeps a
  /// player's items: `FOLLOWS`, `FOLLOWER`, `FREQ_OUT`, `FREQ_IN`,
  /// `FRIEND`, `BLOCK` and `BLOCKEDBY`, each with its mirror on the other.
  final items = <String, Map<String, String>>{};

  var _clock = 0;

  /// A player ID's shape, loosely: the fake players' IDs have digits the
  /// real ones don't.
  static final _playerId = RegExp(r'^[a-z0-9]{26}$');

  /// Each kind's mirror on the other player.
  static const _mirror = {
    'FOLLOWS': 'FOLLOWER',
    'FOLLOWER': 'FOLLOWS',
    'FREQ_OUT': 'FREQ_IN',
    'FREQ_IN': 'FREQ_OUT',
    'FRIEND': 'FRIEND',
    'BLOCK': 'BLOCKEDBY',
    'BLOCKEDBY': 'BLOCK',
  };

  /// Whether [player] has the item [kind] with [other].
  bool has(String player, String kind, String other) =>
      items[player]?.containsKey('$kind#$other') ?? false;

  /// The players [player] has [kind] items with, by ID.
  List<String> ids(String player, String kind) => [
    for (final key in items[player]?.keys ?? const <String>[])
      if (key.startsWith('$kind#')) key.substring(kind.length + 1),
  ]..sort();

  /// How many [kind] items [player] has.
  int count(String player, String kind) => ids(player, kind).length;

  Future<http.Response> _answer(
    http.Request req,
    String me,
    String token,
    List<String> segments,
  ) async {
    final methods = _data.players.amr[token];
    if (methods == null) {
      return _error(
        401,
        'This access token is older than friends: renew it and try again.',
        code: 'token-outdated',
      );
    }
    if (!methods.any((m) => m != 'anonymous')) {
      return _error(
        403,
        'Sign in with a username or Google to have friends.',
        code: 'account-required',
      );
    }
    if (deleted.contains(me)) {
      return _error(
        401,
        'This player no longer exists.',
        code: 'player-deleted',
      );
    }
    final query = req.url.queryParameters;
    if (segments.first == 'boards') {
      return _friendsBoard(segments[1], query['period'], me);
    }
    switch ((req.method, segments.skip(1).toList())) {
      case ('GET', []):
        return _ok({
          'following': count(me, 'FOLLOWS'),
          'followers': count(me, 'FOLLOWER'),
          'friends': count(me, 'FRIEND'),
          'requestsIn': count(me, 'FREQ_IN'),
          'requestsOut': count(me, 'FREQ_OUT'),
          'blocks': count(me, 'BLOCK'),
          'limits': {
            'following': maxFollows,
            'requestsOut': maxRequestsOut,
            'requestsIn': maxRequestsIn,
            'friends': maxFriends,
            'blocks': maxBlocks,
            'page': page,
          },
        });
      case ('GET', ['follows']):
        return _list(me, 'FOLLOWS', query['after']);
      case ('GET', ['followers']):
        return _list(me, 'FOLLOWER', query['after']);
      case ('GET', ['requests']):
        final box = query['box'] ?? 'in';
        if (box != 'in' && box != 'out') {
          return _error(400, '"box" is in or out.');
        }
        return _list(me, box == 'in' ? 'FREQ_IN' : 'FREQ_OUT', query['after']);
      case ('GET', ['friends']):
        return _list(me, 'FRIEND', query['after']);
      case ('GET', ['blocks']):
        return _list(me, 'BLOCK', query['after']);
      case ('GET', ['feed']):
        return _feed(me, query['cursor']);
    }
    if (segments.length < 3) {
      return _error(404, 'There is no ${req.method} ${req.url.path}.');
    }
    final id = segments[2];
    if (!_playerId.hasMatch(id)) {
      return _error(404, '${_data.game} has no player $id.', code: 'no-player');
    }
    // The player's own relation is theirs to read, as the server answers.
    if (id == me && !(req.method == 'GET' && segments[1] == 'players')) {
      return _error(400, "That's the player's own ID.", code: 'self');
    }
    if (req.method != 'GET' && limited) {
      return _error(
        429,
        'A player makes at most 300 changes an hour: wait and try again.',
        code: 'too-many-requests',
      );
    }
    final edge = const {'PUT', 'POST'}.contains(req.method);
    if (edge && deleted.contains(id)) {
      return _error(404, '${_data.game} has no player $id.', code: 'no-player');
    }
    final blocked = has(me, 'BLOCK', id) || has(me, 'BLOCKEDBY', id);
    switch ((req.method, segments.skip(1).toList())) {
      case ('GET', ['players', _]):
        return _ok({
          'player': id,
          'name': _data._name(id)['name'],
          'followers': count(id, 'FOLLOWER'),
          'following': count(id, 'FOLLOWS'),
          'friends': count(id, 'FRIEND'),
          'relation': {
            'following': has(me, 'FOLLOWS', id),
            'followedBy': has(me, 'FOLLOWER', id),
            'friend': has(me, 'FRIEND', id),
            'request': has(me, 'FREQ_IN', id)
                ? 'in'
                : (has(me, 'FREQ_OUT', id) ? 'out' : null),
            'blocked': has(me, 'BLOCK', id),
          },
        });
      case ('PUT', ['follows', _]):
        if (blocked) return _blocked();
        if (!has(me, 'FOLLOWS', id)) {
          if (count(me, 'FOLLOWS') >= maxFollows) {
            return _error(
              409,
              'A player follows at most $maxFollows players.',
              code: 'follow-limit',
            );
          }
          _put(me, 'FOLLOWS', id);
        }
        return _ok({'following': true});
      case ('DELETE', ['follows', _]):
        _drop(me, 'FOLLOWS', id);
        return _ok({'following': false});
      case ('PUT', ['requests', _]):
        if (blocked) return _blocked();
        if (has(me, 'FRIEND', id)) return _ok({'friend': true});
        if (has(me, 'FREQ_IN', id)) return _befriend(me, id);
        if (!has(me, 'FREQ_OUT', id)) {
          if (count(me, 'FREQ_OUT') >= maxRequestsOut) {
            return _error(
              409,
              'A player has at most $maxRequestsOut requests waiting.',
              code: 'request-limit',
            );
          }
          if (count(id, 'FREQ_IN') >= maxRequestsIn) {
            return _error(
              409,
              'That player has as many requests waiting as they may.',
              code: 'requests-full',
            );
          }
          _put(me, 'FREQ_OUT', id);
        }
        return _ok({'request': 'out'});
      case ('DELETE', ['requests', _]):
        _drop(me, 'FREQ_OUT', id);
        return _ok({'request': null});
      case ('POST', ['requests', _, 'accept']):
        if (blocked) return _blocked();
        if (has(me, 'FRIEND', id)) return _ok({'friend': true});
        if (!has(me, 'FREQ_IN', id)) {
          return _error(404, 'There is no request from $id.');
        }
        return _befriend(me, id);
      case ('POST', ['requests', _, 'decline']):
        _drop(me, 'FREQ_IN', id);
        return _ok({'request': null});
      case ('DELETE', ['friends', _]):
        _drop(me, 'FRIEND', id);
        return _ok({'friend': false});
      case ('PUT', ['blocks', _]):
        if (!has(me, 'BLOCK', id)) {
          if (count(me, 'BLOCK') >= maxBlocks) {
            return _error(
              409,
              'A player blocks at most $maxBlocks players.',
              code: 'block-limit',
            );
          }
          for (final kind in const [
            'FOLLOWS',
            'FOLLOWER',
            'FRIEND',
            'FREQ_OUT',
            'FREQ_IN',
          ]) {
            _drop(me, kind, id);
          }
          _put(me, 'BLOCK', id);
        }
        return _ok({'blocked': true});
      case ('DELETE', ['blocks', _]):
        _drop(me, 'BLOCK', id);
        return _ok({'blocked': false});
    }
    return _error(404, 'There is no ${req.method} ${req.url.path}.');
  }

  /// [a]'s [kind] item with [b], and its mirror on [b].
  void _put(String a, String kind, String b) {
    final at = DateTime.utc(
      2026,
      12,
      20,
      10,
    ).add(Duration(minutes: _clock++)).toIso8601String();
    items.putIfAbsent(a, () => {})['$kind#$b'] = at;
    items.putIfAbsent(b, () => {})['${_mirror[kind]}#$a'] = at;
  }

  /// Takes away [a]'s [kind] item with [b], and its mirror.
  void _drop(String a, String kind, String b) {
    items[a]?.remove('$kind#$b');
    items[b]?.remove('${_mirror[kind]}#$a');
  }

  /// [me] accepts [id]'s request: friends, both sides.
  http.Response _befriend(String me, String id) {
    if (count(me, 'FRIEND') >= maxFriends) {
      return _error(
        409,
        'A player has at most $maxFriends friends.',
        code: 'friend-limit',
      );
    }
    if (count(id, 'FRIEND') >= maxFriends) {
      return _error(
        409,
        'That player has as many friends as they may.',
        code: 'friends-full',
      );
    }
    _drop(me, 'FREQ_IN', id);
    _drop(me, 'FREQ_OUT', id);
    _put(me, 'FRIEND', id);
    return _ok({'friend': true});
  }

  /// A page of [me]'s [kind] items, by ID, after [after].
  http.Response _list(String me, String kind, String? after) {
    if (after != null && !_playerId.hasMatch(after)) {
      return _error(400, '"after" is the "next" of the page before.');
    }
    final all = [
      for (final id in ids(me, kind))
        if (after == null || id.compareTo(after) > 0) id,
    ];
    final some = all.take(page).toList();
    return _ok({
      'players': [
        for (final id in some)
          {
            'player': id,
            'name': _data._name(id)['name'],
            'at': items[me]!['$kind#$id'],
          },
      ],
      'next': all.length > some.length ? some.last : null,
    });
  }

  /// The Following feed: live community games by the 100 creators [me]
  /// followed most recently, newest first by ID, from before [cursor].
  http.Response _feed(String me, String? cursor) {
    final community = _data.community;
    if (!community.on) {
      return _error(
        403,
        'Community games are off for ${_data.game}.',
        code: 'service-off',
      );
    }
    final followed = ids(me, 'FOLLOWS')
      ..sort(
        (a, b) =>
            items[me]!['FOLLOWS#$b']!.compareTo(items[me]!['FOLLOWS#$a']!),
      );
    final creators = followed.take(100).toSet();
    final all = [
      for (final game in community.games.values)
        if (creators.contains(game['creator']) &&
            game['state'] == 'live' &&
            !has(me, 'BLOCK', game['creator'] as String) &&
            (cursor == null || (game['id'] as String).compareTo(cursor) < 0))
          game,
    ]..sort((a, b) => (b['id'] as String).compareTo(a['id'] as String));
    final some = all.take(community.page).toList();
    return _ok({
      'games': [for (final game in some) community._view(game, me)],
      'next': all.length > some.length ? some.last['id'] : null,
    });
  }

  /// [board]'s scores among [me] and their friends, best first.
  http.Response _friendsBoard(String board, String? period, String me) {
    if (_data.boards[board] == null) {
      return _error(404, 'No leaderboard "$board".');
    }
    final among = {me, ...ids(me, 'FRIEND')};
    final scored =
        (_data.scores[board] ?? const <String, int>{}).entries
            .where((e) => among.contains(e.key))
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    return _ok({
      'board': board,
      'period': period == 'previous' ? '2026-12-10' : '2026-12-11',
      'friends': count(me, 'FRIEND'),
      'scores': [
        for (final (i, e) in scored.indexed)
          {
            'rank': i + 1,
            'player': e.key,
            'name': _data._name(e.key)['name'],
            'score': e.value,
            'at': '2026-12-11T10:00:00.000Z',
          },
      ],
    });
  }

  http.Response _blocked() =>
      _error(403, 'One of the two players blocks the other.', code: 'blocked');

  http.Response _ok(Object json) => _data._ok(json);

  http.Response _error(int status, String message, {String? code}) =>
      http.Response(
        jsonEncode({
          'errors': [message],
          'code': ?code,
        }),
        status,
        headers: {'content-type': 'application/json'},
      );
}

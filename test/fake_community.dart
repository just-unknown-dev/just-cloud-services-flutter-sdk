part of 'fake_data.dart';

/// Community games in memory, as the data function answers
/// `community…` (docs/design/community.md): enough of its rules for the
/// SDK's tests, not all of them.
class FakeCommunity {
  FakeCommunity._(this._data);

  final FakeData _data;

  /// Whether the game's Storage has community games on.
  var on = true;

  /// How many games a page of the feed holds.
  var page = 50;

  /// Game ID -> its record, as the API shows it to its creator.
  final games = <String, Map<String, Object?>>{};

  /// Game ID -> the content of its revision now.
  final contents = <String, Map<String, Object?>>{};

  /// Each report: (game ID, player, reason, note).
  final reports = <(String, String, String, String?)>[];

  /// Player ID -> game ID -> their saves for it.
  final saves = <String, Map<String, Map<String, Stored>>>{};

  var _next = 0;

  String get _game => _data.game;

  Future<http.Response> _answer(
    http.Request req,
    String me,
    String token,
    List<String> segments,
    Map<String, Object?> body,
  ) async {
    if (!on) {
      return _error(
        403,
        'Community games are off for $_game.',
        code: 'service-off',
      );
    }
    final methods = _data.players.amr[token];
    final query = req.url.queryParameters;
    switch ((req.method, segments)) {
      case ('POST', ['community']):
        if (methods == null) return _outdated();
        if (!methods.any((m) => m != 'anonymous')) {
          return _error(
            403,
            'Sign in with a username or Google to make games: guests play '
            'them.',
            code: 'account-required',
          );
        }
        if (_refused(body) case final refused?) return refused;
        final id = (_next++).toRadixString(36).padLeft(16, '0');
        final board = body['board'] as Map<String, Object?>?;
        games[id] = {
          'id': id,
          'rev': 1,
          'creator': me,
          'creatorName': _data._name(me)['name'],
          'title': body['title'],
          'description': body['description'] ?? '',
          'card': body['card'],
          'mode': body['mode'],
          'levels': (_content(body)['levels'] as List).length,
          'bytes': utf8.encode(jsonEncode(body['content'])).length,
          'board': board == null
              ? null
              : {'id': 'u-$id', 'order': board['order'], 'on': true},
          'boards': _boards(id, const [], body),
          'state': 'live',
          'created': '2026-12-19T10:00:00.000Z',
          'updated': '2026-12-19T10:00:00.000Z',
          'hiddenBy': null,
          'reports': 0,
          'guestReports': 0,
        };
        contents[id] = _content(body);
        return _ok({'game': games[id]});
      case ('GET', ['community']):
        final mine = query['mine'] == 'true';
        final creator = query['creator'];
        final shown = [
          for (final g in games.values.toList().reversed)
            if (_shows(g, me) &&
                (!mine || g['creator'] == me) &&
                (creator == null || g['creator'] == creator))
              _view(g, me),
        ];
        if (mine || creator != null) return _ok({'games': shown, 'next': null});
        final cursor = query['cursor'];
        final from = cursor == null
            ? 0
            : shown.indexWhere((g) => g['id'] == cursor) + 1;
        final some = shown.skip(from).take(page).toList();
        final more = from + some.length < shown.length;
        return _ok({'games': some, 'next': more ? some.last['id'] : null});
      case ('GET', ['community-saves']):
        return _ok({
          'games': [
            for (final MapEntry(:key, :value)
                in (saves[me] ?? const <String, Map<String, Stored>>{}).entries)
              {
                'id': key,
                'keys': value.length,
                'bytes': 10,
                'updated': '2026-12-19T10:00:00.000Z',
              },
          ],
          'limits': {'keys': 10, 'bytes': 16384, 'games': 100},
        });
    }
    final id = segments.length > 1 ? segments[1] : '';
    final game = games[id];
    if (game == null || !_shows(game, me)) {
      return _error(404, 'There is no community game $id.');
    }
    switch ((req.method, segments.skip(2).toList())) {
      case ('GET', []):
        final key = 'shared/$_game/community/$id/${game['rev']}-abcdef.json';
        _data.storage.objects[key] = (
          bytes: utf8.encode(jsonEncode(contents[id])),
          type: 'application/json',
        );
        return _ok({
          'game': _view(game, me),
          'url': 'https://${FakeStorage.host}/$key?X-Amz-Signature=signed',
        });
      case ('PUT', []):
        if (methods == null) return _outdated();
        if (game['creator'] != me) {
          return _error(
            403,
            'Only the player who published a game changes it.',
          );
        }
        if (body['rev'] != game['rev']) {
          return http.Response(
            jsonEncode({
              'errors': ['This game was changed since: load it again.'],
              'rev': game['rev'],
            }),
            409,
            headers: {'content-type': 'application/json'},
          );
        }
        if (_refused(body) case final refused?) return refused;
        game
          ..['rev'] = (game['rev'] as int) + 1
          ..['title'] = body['title']
          ..['description'] = body['description'] ?? ''
          ..['card'] = body['card']
          ..['mode'] = body['mode']
          ..['levels'] = (_content(body)['levels'] as List).length
          ..['bytes'] = utf8.encode(jsonEncode(body['content'])).length;
        if (body.containsKey('board')) {
          final board = body['board'] as Map<String, Object?>?;
          final had = game['board'] as Map<String, Object?>?;
          game['board'] = board == null
              ? (had == null ? null : {...had, 'on': false})
              : {
                  'id': 'u-$id',
                  'order': had?['order'] ?? board['order'],
                  'on': true,
                };
        }
        game['boards'] = _boards(id, game['boards'] as List, body);
        contents[id] = _content(body);
        return _ok({'game': _view(game, me)});
      case ('DELETE', []):
        if (game['creator'] != me) {
          return _error(
            403,
            'Only the player who published a game deletes it.',
          );
        }
        games.remove(id);
        contents.remove(id);
        for (final mine in saves.values) {
          mine.remove(id);
        }
        return _ok({'deleted': true});
      case ('POST', ['reports']):
        if (methods == null) return _outdated();
        reports.add((
          id,
          me,
          body['reason'] as String,
          body['note'] as String?,
        ));
        return _ok({'reported': true});
      case ('GET', ['data']):
        final keys = req.url.queryParameters['keys']?.split(',');
        return _ok({
          'items': [
            for (final MapEntry(:key, :value)
                in (saves[me]?[id] ?? const <String, Stored>{}).entries)
              if (keys == null || keys.contains(key))
                {
                  'key': key,
                  'value': value.value,
                  'version': value.version,
                  'updated': '2026-12-19T10:00:00.000Z',
                },
          ],
        });
      case ('POST', ['data']):
        final into = saves.putIfAbsent(me, () => {}).putIfAbsent(id, () => {});
        final set = (body['set'] as List? ?? const []);
        if (into.length + set.length > 10) {
          return _error(
            413,
            'A player keeps up to 10 keys for a game.',
            code: 'over-quota',
          );
        }
        return _data._change(into, body);
      case ('DELETE', ['data']):
        return _ok({'deleted': saves[me]?.remove(id) != null});
    }
    return _error(404, 'There is no ${req.method} ${req.url.path}.');
  }

  bool _shows(Map<String, Object?> game, String me) =>
      game['state'] == 'live' || game['creator'] == me;

  /// [game] as [me] sees it: its creator with its moderation, anyone else
  /// without.
  Map<String, Object?> _view(Map<String, Object?> game, String me) =>
      game['creator'] == me
      ? game
      : {
          for (final MapEntry(:key, :value) in game.entries)
            if (!const {'hiddenBy', 'reports', 'guestReports'}.contains(key))
              key: value,
        };

  Map<String, Object?> _content(Map<String, Object?> body) =>
      body['content'] as Map<String, Object?>;

  /// A game's extra boards after an upload of [body], [had] before it: those
  /// it lists open, the others closed; left out, as they were.
  List<Map<String, Object?>> _boards(
    String id,
    List<Object?> had,
    Map<String, Object?> body,
  ) {
    final was = had.cast<Map<String, Object?>>();
    final asked = body['boards'] as List?;
    if (asked == null) return was;
    return [
      for (final kind in const ['levels', 'survival', 'fastest'])
        if (asked.contains(kind) || was.any((b) => b['kind'] == kind))
          {
            'id': 'u-$id-$kind',
            'kind': kind,
            'order': kind == 'fastest' ? 'low' : 'high',
            'on': asked.contains(kind),
          },
    ];
  }

  /// The server's checks a test reaches past the SDK's own.
  http.Response? _refused(Map<String, Object?> body) {
    final terms = body['terms'];
    if (terms is! int || terms < 1) {
      return _error(
        400,
        "Accept $_game's community terms (version 1) first.",
        code: 'terms-required',
      );
    }
    if (jsonEncode(body).contains('heck')) {
      return _error(
        400,
        "The game's title or text has a word this game doesn't allow.",
        code: 'text-refused',
      );
    }
    return null;
  }

  http.Response _outdated() => _error(
    401,
    'This access token is older than community games: renew it.',
    code: 'token-outdated',
  );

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

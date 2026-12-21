import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_players.dart';
import 'fake_storage.dart';

part 'fake_comments.dart';
part 'fake_community.dart';
part 'fake_social.dart';

typedef Stored = ({Object? value, int version});

/// The data API in memory, for one game, as the data function answers. It
/// knows players by [players]' access tokens.
class FakeData {
  FakeData(this.players, {this.game = 'dustline'});

  final FakePlayers players;
  final String game;

  /// Player ID -> key -> value.
  final data = <String, Map<String, Stored>>{};
  final public = <String, Map<String, Stored>>{};
  final gameData = <String, Stored>{};
  final names = <String, String>{};

  /// Board id -> its view, as the API sends it.
  final boards = <String, Map<String, Object?>>{};

  /// Board id -> player ID -> score (higher is better).
  final scores = <String, Map<String, int>>{};

  /// Achievement id -> its settings, as the developer made it.
  final achievements = <String, Map<String, Object?>>{};

  /// Player ID -> achievement id -> their progress, and when they unlocked
  /// it.
  final progress = <String, Map<String, ({int progress, String? at})>>{};

  /// "METHOD path?query", call by call.
  final calls = <String>[];

  /// The JSON body of each call signed in, in order: empty for none.
  final bodies = <Map<String, Object?>>[];

  /// Each call's headers, in the order of [calls]. The game's API keys are
  /// [players]' ([FakePlayers.keys]).
  final headers = <Map<String, String>>[];

  /// The next calls are answered with these statuses, in turn.
  final failNext = <int>[];

  /// The next calls are answered with these statuses and messages, in turn
  /// (after [failNext]'s).
  final failNextWith = <(int, String)>[];

  /// Called before each call is answered.
  void Function(String call)? onCall;

  // ── Storage and analytics ─────────────────────────────────────────────────

  /// The storage bucket: signed uploads go to it, signed downloads come
  /// from it, through [client] too.
  final storage = FakeStorage();

  var storageOn = true;
  var playerFilesOn = true;
  var sharedFilesOn = true;
  var analyticsOn = true;

  /// While set, `POST events` is a 429 with this message: a day's limit
  /// ([playerDayLimit] and the like), or the burst limit.
  String? eventsLimited;

  /// The 429's `code` with [eventsLimited], as the data API gives it.
  String? eventsLimitedCode;

  static const playerDayLimit =
      'This player has sent as many events as it may today: they count '
      'again tomorrow (UTC).';
  static const networkDayLimit =
      'Your network has sent as many events as it may today: they count '
      'again tomorrow (UTC).';
  static const gameDayLimit =
      'dustline has sent as many events as it may for 2026-12-15: they '
      'count again tomorrow (UTC).';
  static const burstLimit =
      'Too many requests from this player: wait a minute and try again.';

  /// Whether a signed upload's fields hold its `Content-Type` (otherwise
  /// the caller adds it).
  var signsType = true;

  /// Each player's quota.
  var quotaBytes = 10 * 1024 * 1024;

  /// How many shared files a page holds.
  var sharedPage = 50;

  /// Player ID -> path -> the file's view and object key.
  final files =
      <String, Map<String, ({Map<String, Object?> view, String key})>>{};

  /// Signed uploads not committed yet, by ID.
  final uploads =
      <
        String,
        ({String player, String kind, String? path, int size, String type})
      >{};

  /// Shared files by ID.
  final shared = <String, SharedRecord>{};

  /// "{fileId}#{player}" for each report.
  final reports = <String>{};

  /// Community games, their saves and reports.
  late final community = FakeCommunity._(this);

  /// Comments, their likes and reports.
  late final comments = FakeComments._(this);

  /// Follows, friends and blocks.
  late final social = FakeSocial._(this);

  /// The events of each `POST events` taken, request by request.
  final eventRequests = <List<Map<String, Object?>>>[];

  var _next = 0;

  late final client = MockClient(_answer);

  Map<String, Object?> board(String id, {String name = 'High scores'}) =>
      boards[id] = {
        'id': id,
        'name': name,
        'order': 'high',
        'keep': 'best',
        'reset': 'daily',
        'open': true,
        'min': 0,
        'max': 1000000,
        'every': 1,
        'period': '2026-12-11',
        'ends': '2026-12-12T00:00:00.000Z',
      };

  /// Makes an achievement, as the developer does in the dashboard.
  Map<String, Object?> achievement(
    String id, {
    String? name,
    int goal = 1,
    int points = 0,
    bool hidden = false,
    String? icon,
  }) => achievements[id] = {
    'id': id,
    'name': name ?? id,
    'description': '',
    'goal': goal,
    'points': points,
    'icon': icon,
    if (hidden) 'hidden': true,
  };

  /// [a] as a player sees it, with their [state].
  Map<String, Object?> _achievement(
    Map<String, Object?> a,
    ({int progress, String? at})? state,
  ) => {
    ...a,
    'progress': state?.progress ?? 0,
    'unlocked': state?.at != null,
    'unlockedAt': state?.at,
  };

  Future<http.Response> _answer(http.Request req) async {
    if (req.url.host == FakeStorage.host) return storage.answer(req);
    final prefix = '/v1/$game/';
    final path = req.url.path;
    final rest = path.startsWith(prefix) ? path.substring(prefix.length) : path;
    final call =
        '${req.method} $rest${req.url.hasQuery ? '?${req.url.query}' : ''}';
    calls.add(call);
    headers.add(Map.of(req.headers));
    onCall?.call(call);
    if (failNext.isNotEmpty) {
      final status = failNext.removeAt(0);
      return _error(status, 'Failed for the test.', {
        if (status == 503) 'retry-after': '1',
      });
    }
    if (failNextWith.isNotEmpty) {
      final (status, message) = failNextWith.removeAt(0);
      return _error(status, message);
    }
    if (keyRefusal(req, players) case final refused?) return refused;
    final bearer = req.headers['authorization']?.replaceFirst('Bearer ', '');
    final me = bearer == null ? null : players.access[bearer];
    if (me == null) return _error(401, 'Your sign-in has expired.');
    final body = req.body.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(req.body) as Map<String, Object?>;
    bodies.add(body);
    final keys = req.url.queryParameters['keys']?.split(',');
    Map<String, Object?> items(Map<String, Stored>? from) => {
      'items': [
        for (final MapEntry(:key, :value) in (from ?? const {}).entries)
          if (keys == null || keys.contains(key))
            {
              'key': key,
              'value': value.value,
              'version': value.version,
              'updated': '2026-12-11T10:00:00.000Z',
            },
      ],
    };

    final segments = rest.split('/');
    switch ((req.method, segments)) {
      case ('GET', ['data']):
        return _ok(items(data[me]));
      case ('POST', ['data']):
        return _change(data.putIfAbsent(me, () => {}), body);
      case ('GET', ['public', final who]):
        return _ok(items(public[who == 'me' ? me : who]));
      case ('POST', ['public']):
        return _change(public.putIfAbsent(me, () => {}), body);
      case ('GET', ['game-data']):
        return _ok(items(gameData));
      case ('GET', ['name']):
        return _ok(_name(me));
      case ('PUT', ['name']):
        final name = body['name'] as String;
        if (name.length < 3) return _error(400, 'A name is 3 to 20 letters.');
        names[me] = name;
        return _ok(_name(me));
      case ('GET', ['boards']):
        // By ID, a page at a time, as the data function answers.
        final limit = int.parse(req.url.queryParameters['limit'] ?? '100');
        final after = req.url.queryParameters['after'];
        final ids = boards.keys.toList()..sort();
        final rest = [
          for (final id in ids)
            if (after == null || id.compareTo(after) > 0) id,
        ];
        final page = rest.take(limit).toList();
        return _ok({
          'boards': [for (final id in page) boards[id]],
          'next': rest.length > limit ? page.last : null,
        });
      case ('GET', ['boards', final id]):
        final board = boards[id];
        if (board == null) return _error(404, 'No leaderboard "$id".');
        final limit = int.parse(req.url.queryParameters['limit'] ?? '10');
        final rows = _ranked(id);
        return _ok({
          'board': board,
          'period': req.url.queryParameters['period'] == 'previous'
              ? '2026-12-10'
              : '2026-12-11',
          'players': rows.length,
          'scores': rows.take(limit).toList(),
        });
      case ('GET', ['boards', final id, 'me']):
        final board = boards[id];
        if (board == null) return _error(404, 'No leaderboard "$id".');
        final rows = _ranked(id);
        final mine = rows.indexWhere((r) => r['player'] == me);
        final around = int.parse(req.url.queryParameters['around'] ?? '0');
        return _ok({
          'board': board,
          'period': '2026-12-11',
          'players': rows.length,
          'me': mine < 0 ? null : rows[mine],
          'above': mine < 0
              ? []
              : rows.sublist((mine - around).clamp(0, mine), mine),
          'below': mine < 0
              ? []
              : rows.sublist(
                  mine + 1,
                  (mine + 1 + around).clamp(0, rows.length),
                ),
        });
      case ('GET', ['achievements']):
        final mine = progress[me] ?? const {};
        final listed = <Map<String, Object?>>[];
        var hidden = 0;
        for (final a in achievements.values) {
          final state = mine[a['id']];
          if (a['hidden'] == true && state?.at == null) {
            hidden++;
            continue;
          }
          listed.add(_achievement(a, state));
        }
        return _ok({'achievements': listed, 'hidden': hidden});
      case ('POST', ['achievements', final id]):
        final a = achievements[id];
        if (a == null) return _error(404, '$game has no achievement "$id".');
        final goal = a['goal']! as int;
        final asked = body['progress'];
        final int target;
        if (body['unlock'] == true && asked == null) {
          target = goal;
        } else if (body['unlock'] == null && asked is int && asked >= 0) {
          target = asked < goal ? asked : goal;
        } else {
          return _error(
            400,
            'Send {"progress": n}, a whole number from 0 to $goal, or '
            '{"unlock": true}.',
          );
        }
        final mine = progress.putIfAbsent(me, () => {});
        final was = mine[id];
        if (was?.at != null || target <= (was?.progress ?? 0)) {
          return _ok({
            'achievement': _achievement(a, was),
            'unlockedNow': false,
          });
        }
        final now = mine[id] = (
          progress: target,
          at: target >= goal ? '2026-12-11T10:00:00Z' : null,
        );
        final reward = a['reward'] as Map<String, Object?>?;
        return _ok({
          'achievement': _achievement(a, now),
          'unlockedNow': now.at != null,
          if (now.at != null && reward != null)
            'reward': {
              'granted': reward,
              'balances': {
                for (final MapEntry(:key, :value)
                    in (reward['currencies']! as Map<String, int>).entries)
                  key: 100 + value,
              },
              'items': reward['items'],
            },
        });
      case ('POST', ['boards', final id]):
        if (boards[id] == null) return _error(404, 'No leaderboard "$id".');
        final score = body['score'];
        if (score is! int || score < 0) {
          return _error(400, 'A score is a whole number from 0.');
        }
        final board = scores.putIfAbsent(id, () => {});
        final improved = score > (board[me] ?? -1);
        if (improved) board[me] = score;
        return _ok({
          'improved': improved,
          'best': board[me],
          'period': '2026-12-11',
        });
    }
    if (segments.first == 'community' || segments.first == 'community-saves') {
      return community._answer(req, me, bearer!, segments, body);
    }
    if (segments.first == 'comments') {
      return comments._answer(req, me, bearer!, segments, body);
    }
    if (segments.first == 'social' ||
        (segments.length == 3 &&
            segments.first == 'boards' &&
            segments[2] == 'friends')) {
      return social._answer(req, me, bearer!, segments);
    }
    final storageOrAnalytics = _storageAndAnalytics(req, me, segments, body);
    if (storageOrAnalytics != null) return storageOrAnalytics;
    return _error(404, 'There is no ${req.method} $path.');
  }

  Map<String, Object?> _name(String player) => {
    'name': names[player] ?? 'Player ${player.substring(0, 6).toUpperCase()}',
    'chosen': names.containsKey(player),
  };

  List<Map<String, Object?>> _ranked(String board) {
    final entries = (scores[board] ?? const <String, int>{}).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return [
      for (final (i, e) in entries.indexed)
        {
          'rank': i + 1,
          'player': e.key,
          'name': _name(e.key)['name'],
          'score': e.value,
          'at': '2026-12-11T10:00:00.000Z',
        },
    ];
  }

  http.Response _change(Map<String, Stored> into, Map<String, Object?> body) {
    final set = (body['set'] as List? ?? const []).cast<Map<String, Object?>>();
    final delete = (body['delete'] as List? ?? const [])
        .cast<Map<String, Object?>>();
    final conflicts = <String, int>{};
    for (final c in [...set, ...delete]) {
      final key = c['key'] as String;
      final current = into[key]?.version ?? 0;
      if (c['ifVersion'] case final int v when v != current) {
        conflicts[key] = current;
      }
    }
    if (conflicts.isNotEmpty) {
      return http.Response(
        jsonEncode({
          'errors': ['Another device changed this first.'],
          'versions': conflicts,
        }),
        409,
        headers: {'content-type': 'application/json'},
      );
    }
    final versions = <String, int>{};
    for (final c in set) {
      final key = c['key'] as String;
      final version = (into[key]?.version ?? 0) + 1;
      into[key] = (value: c['value'], version: version);
      versions[key] = version;
    }
    for (final c in delete) {
      into.remove(c['key']);
      versions[c['key'] as String] = 0;
    }
    return _ok({'versions': versions});
  }

  // ── Storage and analytics ─────────────────────────────────────────────────

  static final _path = RegExp(
    r'^[A-Za-z0-9_-][A-Za-z0-9._-]*(/[A-Za-z0-9_-][A-Za-z0-9._-]*)*$',
  );
  static final _eventName = RegExp(r'^[a-z][a-z0-9_]{0,39}$');

  /// As the data function's `cleanText` refuses: C0 and DEL, and lone
  /// halves of a surrogate pair.
  static final _unclean = RegExp(
    r'[\u0000-\u001F\u007F]|[\uD800-\uDBFF](?![\uDC00-\uDFFF])|'
    r'(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]',
  );

  /// The bytes [player]'s files and shared files use.
  int used(String player) =>
      (files[player]?.values ?? const []).fold(
        0,
        (sum, f) => sum + (f.view['size'] as int),
      ) +
      shared.values
          .where((f) => f.owner == player)
          .fold(0, (sum, f) => sum + f.size);

  http.Response? _storageAndAnalytics(
    http.Request req,
    String me,
    List<String> segments,
    Map<String, Object?> body,
  ) {
    if (segments.first == 'events') return _events(req, body);
    if (!const {'uploads', 'files', 'shared'}.contains(segments.first)) {
      return null;
    }
    if (!storageOn) return _error(403, 'Storage is off for $game.');
    final query = req.url.queryParameters;
    switch ((req.method, segments)) {
      case ('POST', ['uploads']):
        final kind = body['kind'];
        final size = body['size'];
        final type = body['type'];
        final path = body['path'];
        if (kind == 'file' && !playerFilesOn ||
            kind == 'shared' && !sharedFilesOn) {
          return _error(403, 'Those files are off for $game.');
        }
        if (kind != 'file' && kind != 'shared' ||
            size is! int ||
            size < 1 ||
            type is! String ||
            kind == 'file' && (path is! String || !_path.hasMatch(path))) {
          return _error(400, 'That isn’t an upload.');
        }
        final replaced = kind == 'file'
            ? (files[me]?[path]?.view['size'] as int? ?? 0)
            : 0;
        if (used(me) - replaced + size > quotaBytes) {
          return _error(413, 'That would be more than your quota.');
        }
        final id = 'up${_next++}';
        final key = 'staging/$game/$me/$id';
        uploads[id] = (
          player: me,
          kind: kind as String,
          path: path as String?,
          size: size,
          type: type,
        );
        storage.policies[key] = (size: size, type: type);
        return _ok({
          'upload': id,
          'url': 'https://${FakeStorage.host}/',
          'fields': {
            'key': key,
            if (signsType) 'Content-Type': type,
            'X-Amz-Algorithm': 'AWS4-HMAC-SHA256',
            'Policy': 'eyJwb2xpY3kiOnRydWV9',
            'X-Amz-Signature': 'signed',
          },
          'expires': '2026-12-15T10:15:00.000Z',
        });
      case ('GET', ['files']):
        if (!playerFilesOn) return _error(403, 'Player files are off.');
        final mine = files[me] ?? const {};
        return _ok({
          'files': [
            for (final path in mine.keys.toList()..sort()) mine[path]!.view,
          ],
          'bytes': used(me),
          'quotaBytes': quotaBytes,
        });
      case (final method, ['files', ...final parts]):
        if (!playerFilesOn) return _error(403, 'Player files are off.');
        final path = parts.join('/');
        final mine = files.putIfAbsent(me, () => {});
        switch (method) {
          case 'PUT':
            final id = body['upload'];
            final upload = uploads[id];
            if (upload == null ||
                upload.player != me ||
                upload.kind != 'file' ||
                upload.path != path) {
              return _error(400, 'There is no such upload.');
            }
            final staged = storage.objects.remove('staging/$game/$me/$id');
            if (staged == null) return _error(400, 'The upload isn’t there.');
            uploads.remove(id);
            final key = 'players/$game/$me/$id';
            storage.objects[key] = staged;
            final old = mine[path];
            if (old != null) storage.objects.remove(old.key);
            final view = {
              'path': path,
              'size': staged.bytes.length,
              'type': upload.type,
              'updated': '2026-12-15T10:00:00.000Z',
            };
            mine[path] = (view: view, key: key);
            return _ok({'file': view});
          case 'GET':
            final file = mine[path];
            if (file == null) return _error(404, 'There is no file $path.');
            return _ok({
              'file': file.view,
              'url':
                  'https://${FakeStorage.host}/${file.key}?X-Amz-Signature=signed',
            });
          case 'DELETE':
            final file = mine.remove(path);
            if (file == null) return _error(404, 'There is no file $path.');
            storage.objects.remove(file.key);
            return _ok({'deleted': true});
        }
      case ('POST', ['shared']):
        if (!sharedFilesOn) return _error(403, 'Shared files are off.');
        final id = body['upload'];
        final upload = uploads[id];
        final name = body['name'];
        if (upload == null || upload.player != me || upload.kind != 'shared') {
          return _error(400, 'There is no such upload.');
        }
        if (name is! String ||
            name.trim().isEmpty ||
            name.trim().runes.length > 100 ||
            RegExp(r'[\u0000-\u001F\u007F]').hasMatch(name.trim())) {
          return _error(400, 'A name is 1 to 100 characters, on one line.');
        }
        final description = body['description'];
        if (description is String &&
            (description.trim().runes.length > 500 ||
                RegExp(
                  r'[\u0000-\u0009\u000B-\u001F\u007F]',
                ).hasMatch(description.trim()))) {
          return _error(400, 'A description is up to 500 characters.');
        }
        final staged = storage.objects.remove('staging/$game/$me/$id');
        if (staged == null) return _error(400, 'The upload isn’t there.');
        uploads.remove(id);
        final fileId =
            '${(1000 + shared.length).toRadixString(36).padLeft(10, '0')}r4nd0m';
        final key = 'shared/$game/$fileId';
        storage.objects[key] = staged;
        final record = shared[fileId] = SharedRecord(
          id: fileId,
          owner: me,
          ownerName: _name(me)['name'] as String,
          name: name,
          description: body['description'] as String? ?? '',
          size: staged.bytes.length,
          type: upload.type,
          key: key,
        );
        return _ok({'file': record.view(me)});
      case ('GET', ['shared']):
        if (!sharedFilesOn) return _error(403, 'Shared files are off.');
        final mine = query['mine'] == 'true';
        final cursor = query['cursor'];
        final all =
            shared.values
                .where((f) => mine ? f.owner == me : f.state == 'visible')
                .where((f) => cursor == null || f.id.compareTo(cursor) < 0)
                .toList()
              ..sort((a, b) => b.id.compareTo(a.id));
        final page = all.take(sharedPage).toList();
        return _ok({
          'files': [for (final f in page) f.view(me)],
          'next': all.length > sharedPage ? page.last.id : null,
        });
      case (final method, ['shared', final id]):
        if (!sharedFilesOn) return _error(403, 'Shared files are off.');
        final file = shared[id];
        if (file == null || file.state == 'hidden' && file.owner != me) {
          return _error(404, 'There is no shared file $id.');
        }
        switch (method) {
          case 'GET':
            return _ok({
              'file': file.view(me),
              'url':
                  'https://${FakeStorage.host}/${file.key}?X-Amz-Signature=signed',
            });
          case 'DELETE':
            if (file.owner != me) return _error(403, 'It isn’t yours.');
            shared.remove(id);
            storage.objects.remove(file.key);
            return _ok({'deleted': true});
        }
      case ('POST', ['shared', final id, 'reports']):
        if (!sharedFilesOn) return _error(403, 'Shared files are off.');
        final file = shared[id];
        if (file == null) return _error(404, 'There is no shared file $id.');
        if (!const {
          'spam',
          'offensive',
          'cheating',
          'other',
        }.contains(body['reason'])) {
          return _error(400, 'That isn’t a reason.');
        }
        if (reports.add('$id#$me') && ++file.reports >= 5) {
          file.state = 'hidden';
        }
        return _ok({'reported': true});
    }
    return null;
  }

  http.Response _events(http.Request req, Map<String, Object?> body) {
    if (req.method != 'POST') return _error(404, 'There is no GET events.');
    if (!analyticsOn) {
      return _error(
        403,
        'Analytics is off for $game. Its developer adds it in the dashboard.',
      );
    }
    if (eventsLimited case final message?) {
      return http.Response(
        jsonEncode({
          'errors': [message],
          'code': ?eventsLimitedCode,
        }),
        429,
        headers: {'content-type': 'application/json'},
      );
    }
    if (req.bodyBytes.length > 32 * 1024) {
      return _error(413, 'A request is at most 32 KB.');
    }
    final events = body['events'];
    if (events is! List || events.isEmpty || events.length > 100) {
      return _error(400, 'Send 1 to 100 events.');
    }
    final problems = <String>[];
    for (final event in events) {
      final name = event is Map ? event['name'] : null;
      final params = event is Map ? event['params'] ?? const {} : null;
      if (name is! String || !_eventName.hasMatch(name)) {
        problems.add('Bad event name.');
        continue;
      }
      if (event['at'] case final at? when at is! String) {
        problems.add('$name: bad time.');
      }
      if (params is! Map || params.length > 10) {
        problems.add('$name: bad params.');
        continue;
      }
      for (final MapEntry(:key, :value) in params.entries) {
        final ok =
            key is String &&
            _eventName.hasMatch(key) &&
            switch (value) {
              String() =>
                value.runes.length <= 100 && !_unclean.hasMatch(value),
              num() => value.isFinite,
              bool() => true,
              _ => false,
            };
        if (!ok) problems.add('$name: bad parameter $key.');
      }
    }
    if (problems.isNotEmpty) {
      return http.Response(
        jsonEncode({'errors': problems}),
        400,
        headers: {'content-type': 'application/json'},
      );
    }
    eventRequests.add(events.cast<Map<String, Object?>>());
    return _ok({'accepted': events.length});
  }

  http.Response _ok(Object json) => http.Response(
    jsonEncode(json),
    200,
    headers: {'content-type': 'application/json'},
  );

  http.Response _error(
    int status,
    String message, [
    Map<String, String> headers = const {},
  ]) => http.Response(
    jsonEncode({
      'errors': [message],
    }),
    status,
    headers: {'content-type': 'application/json', ...headers},
  );
}

/// A shared file, as the data table keeps it.
class SharedRecord {
  SharedRecord({
    required this.id,
    required this.owner,
    required this.ownerName,
    required this.name,
    required this.description,
    required this.size,
    required this.type,
    required this.key,
  });

  final String id;
  final String owner;
  final String ownerName;
  final String name;
  final String description;
  final int size;
  final String type;
  final String key;
  var state = 'visible';
  var reports = 0;

  /// As the data API answers [caller]: `state` and `reports` only to its
  /// owner.
  Map<String, Object?> view(String caller) => {
    'id': id,
    'name': name,
    'description': description,
    'owner': {'id': owner, 'name': ownerName},
    'size': size,
    'type': type,
    'created': '2026-12-15T10:00:00.000Z',
    if (caller == owner) ...{'state': state, 'reports': reports},
  };
}

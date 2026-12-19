part of 'fake_data.dart';

/// Comments in memory, as the data function answers `comments…`
/// (docs/design/comments.md): enough of its rules for the SDK's tests, not
/// all of them. A community game's thread (`u-{id}`) follows its game in
/// [FakeData.community].
class FakeComments {
  FakeComments._(this._data);

  final FakeData _data;

  /// Whether the game's Storage has comments on.
  var on = true;

  /// How many comments or replies a page holds.
  var page = 20;

  /// The most comments in a thread, and replies under a comment.
  var perThread = 5000;
  var perComment = 200;

  /// While set, writes and likes are past the hour's limit.
  var limited = false;

  /// Players the developer banned from commenting, and players deleted.
  final banned = <String>{};
  final deleted = <String>{};

  /// Thread -> comment or reply ID -> its record, oldest first. A record's
  /// `likers` are the players who like it.
  final threads = <String, Map<String, Map<String, Object?>>>{};

  /// Each request's body, in turn.
  final bodies = <Map<String, Object?>>[];

  /// Each report: (thread, comment ID, player, reason, note).
  final reports = <(String, String, String, String, String?)>[];

  var _next = 0;

  String get _game => _data.game;

  /// Hides [id] in [thread], as reports or the developer would.
  void hide(String thread, String id) =>
      threads[thread]![id]!['state'] = 'hidden';

  Future<http.Response> _answer(
    http.Request req,
    String me,
    String token,
    List<String> segments,
    Map<String, Object?> body,
  ) async {
    if (body.isNotEmpty) bodies.add(body);
    if (!on) {
      return _error(403, 'Comments are off for $_game.', code: 'service-off');
    }
    final methods = _data.players.amr[token];
    final query = req.url.queryParameters;
    if (segments.length == 1) {
      if (req.method != 'GET') return _error(404, 'There is no such call.');
      final ids = (query['threads'] ?? '')
          .split(',')
          .where((t) => t.isNotEmpty)
          .toSet();
      if (ids.isEmpty || ids.length > 50) {
        return _error(400, '"threads" is 1 to 50 thread IDs.');
      }
      return _ok({
        'counts': {for (final t in ids) t: _total(t)},
      });
    }
    final rest = segments.skip(1).toList();
    final thread = rest.first;
    final all = threads.putIfAbsent(thread, () => {});
    String? creator;
    var closed = false;
    if (thread.startsWith('u-')) {
      final game = _data.community.games[thread.substring(2)];
      final hidden = game?['state'] == 'hidden';
      if (game == null || hidden && game['creator'] != me) {
        return _error(404, 'There is no thread $thread.');
      }
      creator = game['creator'] as String;
      closed = hidden;
    }
    switch ((req.method, rest)) {
      case ('GET', [_]):
        final top = query['sort'] == 'top';
        final shown = [
          for (final c in all.values)
            if (!_isReply(c) && (top ? c['state'] == 'live' : _shows(c, me))) c,
        ];
        shown.sort(
          top
              ? (a, b) => _rank(a).compareTo(_rank(b))
              : (a, b) => _id(b).compareTo(_id(a)),
        );
        String cursor(Map<String, Object?> c) => top ? _rank(c) : _id(c);
        return _page(shown, query['after'], cursor, me, (some, next) {
          return {
            'thread': thread,
            'total': _total(thread),
            'comments': some,
            'next': next,
          };
        });
      case ('POST', [_]):
        if (_writer(methods, me) case final refused?) return refused;
        if (closed) return _closed();
        if (_refusedText(body) case final refused?) return refused;
        if (all.values.where((c) => !_isReply(c)).length >= perThread) {
          return _error(
            409,
            'A thread has at most $perThread comments.',
            code: 'thread-full',
          );
        }
        final id = _newId();
        return _ok({'comment': _view(_write(all, id, me, body), me)});
      case ('GET', [_, final id, 'replies']):
        final parent = all[id];
        if (parent == null || !_shows(parent, me)) return _noComment(id);
        final shown = [
          for (final c in all.values)
            if (_id(c).startsWith('$id.') && _shows(c, me)) c,
        ];
        return _page(
          shown,
          query['after'],
          _id,
          me,
          (some, next) => {'replies': some, 'next': next},
        );
      case ('POST', [_, final id, 'replies']):
        if (_writer(methods, me) case final refused?) return refused;
        if (closed) return _closed();
        if (_refusedText(body) case final refused?) return refused;
        final parent = all[id];
        if (parent == null || !_shows(parent, me)) return _noComment(id);
        if (parent['state'] == 'hidden') {
          return _error(
            409,
            'This comment is hidden: nobody replies to it.',
            code: 'comment-hidden',
          );
        }
        if ((parent['replies'] as int) >= perComment) {
          return _error(
            409,
            'A comment has at most $perComment replies.',
            code: 'replies-full',
          );
        }
        parent['replies'] = (parent['replies'] as int) + 1;
        final reply = _write(all, '$id.${_newId()}', me, body);
        return _ok({'comment': _view(reply, me)});
      case ('DELETE', [_, final id]):
        final item = all[id];
        if (item == null || !_shows(item, me)) return _noComment(id);
        if (item['by'] == me) {
          all.removeWhere((key, _) => key == id || key.startsWith('$id.'));
          final parent = _isReply(item) ? all[id.split('.').first] : null;
          if (parent != null) {
            parent['replies'] = (parent['replies'] as int) - 1;
          }
          return _ok({'deleted': true});
        }
        if (creator == me) {
          item['state'] = 'hidden';
          return _ok({'removed': true});
        }
        return _error(
          403,
          "Only a comment's writer, or the creator of the game it's under, "
          'deletes it.',
        );
      case ('PUT' || 'DELETE', [_, final id, 'like']):
        final like = req.method == 'PUT';
        if (_writer(methods, me, writes: like) case final refused?) {
          return refused;
        }
        if (closed) return _closed();
        final item = all[id];
        if (item == null || !_shows(item, me)) return _noComment(id);
        if (like && item['by'] == me) {
          return _error(400, "Players don't like their own comments.");
        }
        final likers = item['likers'] as Set<String>;
        if (like) {
          likers.add(me);
        } else {
          likers.remove(me);
        }
        return _ok({'liked': like, 'likes': likers.length});
      case ('POST', [_, final id, 'reports']):
        if (methods == null) return _outdated();
        final item = all[id];
        if (item == null || !_shows(item, me)) return _noComment(id);
        if (item['by'] == me) {
          return _error(400, "Players don't report their own comments.");
        }
        final reason = body['reason'];
        if (reason is! String ||
            !const {
              'offensive',
              'spam',
              'harassment',
              'other',
            }.contains(reason)) {
          return _error(
            400,
            '"reason" is offensive, spam, harassment or other.',
          );
        }
        if (!reports.any((r) => r.$1 == thread && r.$2 == id && r.$3 == me)) {
          reports.add((thread, id, me, reason, body['note'] as String?));
        }
        return _ok({'reported': true});
    }
    return _error(404, 'There is no ${req.method} ${req.url.path}.');
  }

  String _newId() => (_next++).toRadixString(36).padLeft(16, '0');

  static String _id(Map<String, Object?> c) => c['id'] as String;
  static bool _isReply(Map<String, Object?> c) => _id(c).contains('.');
  static int _likes(Map<String, Object?> c) => (c['likers'] as Set).length;

  /// Players see live comments, and their own hidden ones.
  static bool _shows(Map<String, Object?> c, String me) =>
      c['state'] == 'live' || c['by'] == me;

  /// A live comment's key in the ranks index: more likes first, then the
  /// older.
  static String _rank(Map<String, Object?> c) =>
      '${(999999999 - _likes(c)).toString().padLeft(9, '0')}#${_id(c)}';

  /// How many comments and replies players see in [thread].
  int _total(String thread) =>
      (threads[thread]?.values ?? const <Map<String, Object?>>[])
          .where((c) => c['state'] == 'live')
          .length;

  Map<String, Object?> _write(
    Map<String, Map<String, Object?>> into,
    String id,
    String me,
    Map<String, Object?> body,
  ) => into[id] = {
    'id': id,
    'by': me,
    'text': body['text'],
    'at': DateTime.utc(
      2026,
      12,
      19,
      10,
    ).add(Duration(minutes: into.length)).toIso8601String(),
    'likers': <String>{},
    'replies': 0,
    'state': 'live',
  };

  /// [c] as [me] sees it.
  Map<String, Object?> _view(Map<String, Object?> c, String me) {
    final reply = _isReply(c);
    return {
      'id': _id(c),
      if (reply) 'parent': _id(c).split('.').first,
      'by': c['by'],
      'name': _data._name(c['by'] as String)['name'],
      'text': c['text'],
      'at': c['at'],
      'likes': _likes(c),
      if (!reply) 'replies': c['replies'],
      'liked': (c['likers'] as Set).contains(me),
      'mine': c['by'] == me,
      if (c['state'] == 'hidden') 'state': 'hidden',
    };
  }

  /// A page of [shown] after [after], by [cursor].
  http.Response _page(
    List<Map<String, Object?>> shown,
    String? after,
    String Function(Map<String, Object?>) cursor,
    String me,
    Map<String, Object?> Function(List<Map<String, Object?>>, String?) answer,
  ) {
    final from = after == null
        ? 0
        : shown.indexWhere((c) => cursor(c) == after) + 1;
    if (after != null && from == 0) {
      return _error(400, '"after" is the "next" of the page before.');
    }
    final some = shown.skip(from).take(page).toList();
    final more = from + some.length < shown.length;
    return _ok(
      answer([
        for (final c in some) _view(c, me),
      ], more ? cursor(some.last) : null),
    );
  }

  /// Who may write and like: players with an account, not deleted or
  /// banned ([writes]).
  http.Response? _writer(
    List<String>? methods,
    String me, {
    bool writes = true,
  }) {
    if (methods == null) return _outdated();
    if (!methods.any((m) => m != 'anonymous')) {
      return _error(
        403,
        'Sign in with a username or Google to comment: guests read comments.',
        code: 'account-required',
      );
    }
    if (limited) {
      return _error(
        429,
        'A player writes at most 20 comments and replies an hour: wait and '
        'try again.',
        code: 'too-many-requests',
      );
    }
    if (!writes) return null;
    if (deleted.contains(me)) {
      return _error(
        401,
        'This player no longer exists.',
        code: 'player-deleted',
      );
    }
    if (banned.contains(me)) {
      return _error(
        403,
        "This player can't comment in this game.",
        code: 'commenting-banned',
      );
    }
    return null;
  }

  /// The server's checks a test reaches past the SDK's own.
  http.Response? _refusedText(Map<String, Object?> body) {
    final text = body['text'];
    if (text is! String || text.isEmpty) {
      return _error(400, '"text" is 1 to 500 characters.');
    }
    if (text.contains('heck')) {
      return _error(
        400,
        "The comment has a word this game doesn't allow: change it and try "
        'again.',
        code: 'text-refused',
      );
    }
    return null;
  }

  http.Response _closed() => _error(
    409,
    "This thread's game is hidden: nobody comments on it until it's shown "
    'again.',
    code: 'comments-closed',
  );

  http.Response _noComment(String id) =>
      _error(404, 'There is no comment $id.');

  http.Response _outdated() => _error(
    401,
    'This access token is older than comments: renew it and try again.',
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

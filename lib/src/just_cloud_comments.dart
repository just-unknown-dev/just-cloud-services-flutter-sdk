/// Comment threads under the games a game shows: comments, one level of
/// replies under a comment, and likes on both (docs/design/comments.md).
library;

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth_provider.dart';
import 'player_text.dart';

/// The order of a thread's comments.
enum CommentSort {
  /// Newest first (`sort=new`).
  newest,

  /// Most liked first, then the older (`sort=top`).
  top,
}

/// Why a player reports a comment or reply.
enum CommentReportReason {
  /// Rude, hateful or not fit for the game's players.
  offensive,

  /// Advertising, or the same comment over and over.
  spam,

  /// Aimed at a player: bullying, threats and the like.
  harassment,

  /// Anything else.
  other,
}

/// What [JustCloudComments.delete] did.
enum CommentDeletion {
  /// The player wrote it, and it's gone: a comment with its replies.
  deleted,

  /// Another player wrote it, under the player's own community game: it's
  /// hidden from players and kept for the game's developer, who shows or
  /// deletes it.
  removed,
}

/// A comment, or a reply under one, as players see it.
class GameComment {
  /// A comment with these details.
  const GameComment({
    required this.id,
    this.parent,
    required this.by,
    required this.name,
    required this.text,
    required this.at,
    required this.likes,
    this.replies,
    required this.liked,
    required this.mine,
    required this.hidden,
  });

  /// [json] as the data API sends it: `{id, parent, by, name, text, at,
  /// likes, replies, liked, mine}`, and `state: 'hidden'` on the player's
  /// own hidden one.
  factory GameComment.fromJson(Map<String, dynamic> json) {
    final id = stringOf(json, 'id');
    final dot = id.indexOf('.');
    final replies = json['replies'];
    return GameComment(
      id: id,
      parent: json['parent'] is String
          ? json['parent'] as String
          : (dot < 0 ? null : id.substring(0, dot)),
      by: stringOf(json, 'by'),
      name: stringOf(json, 'name'),
      text: stringOf(json, 'text'),
      at:
          timeOf(json, 'at') ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      likes: intOf(json, 'likes'),
      replies: replies is num ? replies.toInt() : null,
      liked: json['liked'] == true,
      mine: json['mine'] == true,
      hidden: json['state'] == 'hidden',
    );
  }

  /// Its ID: a comment's is 16 lowercase letters and digits, newer ones
  /// sorting after older ones; a reply's is its comment's, a `.`, and 16
  /// more.
  final String id;

  /// A reply's comment's ID; null for a comment.
  final String? parent;

  /// The player who wrote it, and the name they go by now.
  final String by;
  final String name;

  /// What they wrote: 1 to 500 characters, on up to 10 lines.
  final String text;

  /// When they wrote it.
  final DateTime at;

  /// How many players like it.
  final int likes;

  /// How many replies a comment has, hidden ones among them, so its pages
  /// of replies may show fewer; null for a reply.
  final int? replies;

  /// Whether the player likes it.
  final bool liked;

  /// Whether the player wrote it: they delete it, and don't like or report
  /// it.
  final bool mine;

  /// Whether it's hidden from other players: by reports, the game's
  /// developer, or the creator of the community game it's under. Players
  /// see only their own hidden comments, and nobody replies to one.
  final bool hidden;

  /// Whether it's a reply under a comment.
  bool get isReply => parent != null;
}

/// A page of a thread's comments, or of a comment's replies.
class CommentPage {
  /// [comments], and the [next] page's cursor; a page of comments has its
  /// [thread] and [total].
  const CommentPage({
    this.thread,
    this.total,
    required this.comments,
    this.next,
  });

  /// The thread's ID; null on a page of replies.
  final String? thread;

  /// About how many comments and replies players see in the thread; null
  /// on a page of replies.
  final int? total;

  /// Up to 20 comments, newest or most liked first; or replies, oldest
  /// first. A page may hold fewer, none even, with more after it: go on
  /// while [next] isn't null.
  final List<GameComment> comments;

  /// Give it back as `after` for the next page; null on the last.
  final String? next;
}

/// A comment's likes, after the player liked it or took their like back.
class CommentLike {
  /// Whether the player [liked] it, and its [likes].
  const CommentLike({required this.liked, required this.likes});

  /// Whether the player likes it now.
  final bool liked;

  /// How many players like it now.
  final int likes;
}

/// Comment threads under the games a game shows: one for each of its own
/// games, by an ID the game picks (`moss_run`), and one for each community
/// game ([communityThread]). Comments newest or most liked first, one level
/// of replies under a comment (oldest first), likes on both, and reports to
/// the game's developer. There's no editing, and nothing is pushed: read a
/// thread when the game shows it, and [counts] for a feed.
///
/// ```dart
/// final comments = JustCloudComments(players);
/// final page = await comments.list('moss_run');
/// await comments.write('moss_run', 'Level 3 took me an hour.');
/// await comments.reply('moss_run', page.comments.first.id, 'Same here.');
/// await comments.like('moss_run', page.comments.first.id);
/// final counts = await comments.counts(['moss_run', 'canyon']);
/// ```
///
/// It needs the game's Storage, with comments on in the dashboard (the
/// project's Owner turns them on), and Player accounts; a community game's
/// thread needs community games on too. Any player reads comments and
/// reports them; only players signed in with a username or Google write,
/// reply and like. Reports by players signed in with an account from five
/// different places (addresses) hide a comment until the developer looks at
/// it; guests' reports are counted but never hide one. A community game's
/// creator removes other players' comments under their game ([delete]);
/// its thread is closed while the game is hidden, and goes with it.
///
/// Calls throw [DataException]. Those marked "checked" the SDK refuses
/// itself, before calling, with the server's status:
///
/// - Every call: 403 `service-off` when comments are off; 400 for a thread
///   ID the server won't take (checked). On a community game's thread
///   (but in [counts]): 403 `service-off` when community games are off,
///   and 404 when its game is gone, or hidden to all but its creator.
/// - [replies], [reply], [delete], [like], [unlike] and [report]: 404 for
///   an ID that isn't a comment's or a reply's (checked; [replies] and
///   [reply] take only a comment's), and for one the player can't see.
/// - [list] and [replies]: 400 for an `after` that isn't a page's `next`.
/// - [write] and [reply]: 400 for text that isn't 1 to 500 characters, on
///   up to 10 lines, with no control or hidden characters (checked), for
///   text with nothing to see or a letter under 5 marks or more, and
///   `text-refused` for a word the game doesn't allow; 401
///   `player-deleted`; 403 `account-required` for a guest, and
///   `commenting-banned` for a player the developer banned from
///   commenting; 409 `comments-closed` while a community game is hidden,
///   and `thread-full` at 5,000 comments in a thread; for [reply], 409
///   `replies-full` at 200 replies and `comment-hidden` under a hidden
///   comment; 429 `too-many-requests` past 20 comments and replies, or 60
///   tries at them (refused ones count), an hour.
/// - [delete]: 403 for another player's comment, unless it's under the
///   player's own community game.
/// - [like] and [unlike]: 403 `account-required` for a guest; 409
///   `comments-closed` while a community game is hidden, and when others
///   liked it at the same moment (try again); 429 `too-many-requests` past
///   300 likes and unlikes an hour. [like] also: 400 for the player's own
///   comment, 401 `player-deleted`, and 403 `commenting-banned`.
/// - [report]: 400 for a note over 200 characters, or with control or
///   hidden characters (checked), and for the player's own comment; 401
///   `player-deleted`; 403 `commenting-banned` for a player the developer
///   banned from commenting; 429 `too-many-requests` past 30 reports an
///   hour.
/// - [counts]: 400 for no threads, or more than 50 (checked).
class JustCloudComments {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudComments(
    JustCloudAuthProvider auth, {
    String? apiUrl,
    http.Client? client,
  }) : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudComments.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The longest comment or reply, in characters, and its most lines.
  static const maxTextLength = 500;
  static const maxLines = 10;

  /// The longest note a report has, in characters.
  static const maxNoteLength = 200;

  /// The most replies under one comment.
  static const maxRepliesPerComment = 200;

  /// The most threads [counts] takes at once.
  static const maxCountThreads = 50;

  /// A thread the game names: 1 to 48 of a-z, 0-9, `_` and `-`, starting
  /// with a letter or digit, and not with `u-`.
  static final _thread = RegExp(r'^(?!u-)[a-z0-9][a-z0-9_-]{0,47}$');

  /// A community game's thread: `u-` and its ID.
  static final _communityThread = RegExp(r'^u-[0-9a-z]{16}$');

  /// A comment's ID, and a comment's or a reply's.
  static final _comment = RegExp(r'^[0-9a-z]{16}$');
  static final _commentOrReply = RegExp(r'^[0-9a-z]{16}([.][0-9a-z]{16})?$');

  /// A line break, which a comment's text may have.
  static const _lineBreak = 0x0A;

  /// The thread under the community game [communityGameId]: `u-` and its
  /// ID, as its board's.
  static String communityThread(String communityGameId) => 'u-$communityGameId';

  /// A page of up to 20 of [thread]'s comments, newest first, or with
  /// [sort] most liked first, and about how many comments and replies
  /// players see in it ([CommentPage.total]). Players see live comments,
  /// and newest first their own hidden ones too. Give the last page's
  /// [CommentPage.next] as [after] for the next; it's null on the last
  /// page. A developer's thread nobody has commented on is empty.
  Future<CommentPage> list(
    String thread, {
    CommentSort sort = CommentSort.newest,
    String? after,
  }) async {
    final answer = await _api.call(
      'GET',
      'comments/${_checkedThread(thread)}',
      query: {'sort': sort == CommentSort.top ? 'top' : 'new', 'after': ?after},
    );
    return CommentPage(
      thread: stringOf(answer, 'thread', thread),
      total: intOf(answer, 'total'),
      comments: _comments(answer, 'comments'),
      next: _next(answer),
    );
  }

  /// A page of up to 20 replies under the comment [commentId] in [thread],
  /// oldest first; its [CommentPage.thread] and [CommentPage.total] are
  /// null. Give the last page's [CommentPage.next] as [after] for the
  /// next. A comment the player can't see is a 404.
  Future<CommentPage> replies(
    String thread,
    String commentId, {
    String? after,
  }) async {
    final answer = await _api.call(
      'GET',
      '${_path(thread, commentId, comment: true)}/replies',
      query: {'after': ?after},
    );
    return CommentPage(
      comments: _comments(answer, 'replies'),
      next: _next(answer),
    );
  }

  /// Writes a comment in [thread]: [text], 1 to 500 characters after
  /// trimming, on up to 10 lines. The comment as players see it.
  ///
  /// Only players signed in with a username or Google write: a guest's
  /// comment is a 403 `account-required`, so ask them to sign up or link an
  /// account first. Every word is checked against the words the game
  /// doesn't allow: a 400 `text-refused` says one was found. Lengths count
  /// characters (code points). There's no editing: delete a comment and
  /// write it again.
  Future<GameComment> write(String thread, String text) async =>
      GameComment.fromJson(
        objectOf(
          await _api.call(
            'POST',
            'comments/${_checkedThread(thread)}',
            body: {'text': _checkedText(text)},
          ),
          'comment',
        ),
      );

  /// Writes a reply under the comment [commentId] in [thread], as [write]
  /// writes a comment. A comment takes up to 200 replies, and none while
  /// it's hidden; replies take none of their own.
  Future<GameComment> reply(
    String thread,
    String commentId,
    String text,
  ) async => GameComment.fromJson(
    objectOf(
      await _api.call(
        'POST',
        '${_path(thread, commentId, comment: true)}/replies',
        body: {'text': _checkedText(text)},
      ),
      'comment',
    ),
  );

  /// Deletes the player's own comment or reply [commentId], a comment with
  /// its replies: [CommentDeletion.deleted]. Under the player's own
  /// community game, another player's is removed instead: hidden from
  /// players, and kept for the game's developer, who shows or deletes it
  /// ([CommentDeletion.removed]). Anyone else's is a 403.
  Future<CommentDeletion> delete(String thread, String commentId) async {
    final answer = await _api.call('DELETE', _path(thread, commentId));
    return answer['removed'] == true
        ? CommentDeletion.removed
        : CommentDeletion.deleted;
  }

  /// Likes the comment or reply [commentId]: whether the player likes it,
  /// and its likes, now. Liking it again changes nothing. Only players
  /// signed in with a username or Google like, and not their own comments.
  Future<CommentLike> like(String thread, String commentId) =>
      _like('PUT', thread, commentId);

  /// Takes back the player's like of the comment or reply [commentId]: as
  /// [like]. Without one, nothing changes.
  Future<CommentLike> unlike(String thread, String commentId) =>
      _like('DELETE', thread, commentId);

  /// Reports the comment or reply [commentId] to the game's developer, for
  /// [reason], with an optional [note] (up to 200 characters, which may
  /// break lines). A player reports one once; reporting it again does
  /// nothing. Players don't report their own: they delete them.
  Future<void> report(
    String thread,
    String commentId,
    CommentReportReason reason, {
    String? note,
  }) async {
    final path = _path(thread, commentId);
    final text = note?.trim() ?? '';
    if (text.runes.length > maxNoteLength || refusedCharacters.hasMatch(text)) {
      throw const DataException(400, [
        'A report’s note is at most $maxNoteLength characters of text.',
      ]);
    }
    await _api.call(
      'POST',
      '$path/reports',
      body: {'reason': reason.name, if (text.isNotEmpty) 'note': text},
    );
  }

  /// About how many comments and replies players see in each of [threads],
  /// 1 to 50 (the same one twice counts once), by thread: 0 for one nobody
  /// has commented on. A feed asks once for the games it shows.
  Future<Map<String, int>> counts(Iterable<String> threads) async {
    final ids = {...threads};
    if (ids.isEmpty || ids.length > maxCountThreads) {
      throw const DataException(400, [
        'Counts are for 1 to $maxCountThreads threads at once.',
      ]);
    }
    for (final id in ids) {
      _checkedThread(id);
    }
    final counts = objectOf(
      await _api.call('GET', 'comments', query: {'threads': ids.join(',')}),
      'counts',
    );
    return {
      for (final id in ids)
        id: counts[id] is num ? (counts[id] as num).toInt() : 0,
    };
  }

  /// Lets go of the HTTP client it made.
  void dispose() => _api.close();

  // ── Inside ────────────────────────────────────────────────────────────────

  Future<CommentLike> _like(String method, String thread, String id) async {
    final answer = await _api.call(method, '${_path(thread, id)}/like');
    return CommentLike(
      liked: answer['liked'] == true,
      likes: intOf(answer, 'likes'),
    );
  }

  static String _checkedThread(String thread) {
    if (!_thread.hasMatch(thread) && !_communityThread.hasMatch(thread)) {
      throw const DataException(400, [
        'A thread is 1 to 48 of a-z, 0-9, _ and - (not starting u-), or u- '
            'and a community game’s ID.',
      ]);
    }
    return thread;
  }

  /// `comments/{thread}/{id}`, checked as the server checks it: [id] is a
  /// comment's or a reply's, or with [comment] only a comment's.
  static String _path(String thread, String id, {bool comment = false}) {
    if (!(comment ? _comment : _commentOrReply).hasMatch(id)) {
      throw DataException(404, ['There is no comment $id.']);
    }
    return 'comments/${_checkedThread(thread)}/$id';
  }

  /// [text], trimmed, checked as the server checks it.
  static String _checkedText(String text) {
    final trimmed = text.trim();
    final lines = trimmed.codeUnits.where((c) => c == _lineBreak).length + 1;
    final problems = <String>[
      if (trimmed.isEmpty ||
          trimmed.runes.length > maxTextLength ||
          refusedCharacters.hasMatch(trimmed))
        'A comment is 1 to $maxTextLength characters of text.',
      if (lines > maxLines) 'A comment has at most $maxLines lines.',
    ];
    if (problems.isNotEmpty) throw DataException(400, problems);
    return trimmed;
  }

  static List<GameComment> _comments(Map<String, Object?> json, String name) =>
      [for (final comment in listOf(json, name)) GameComment.fromJson(comment)];

  static String? _next(Map<String, Object?> json) =>
      json['next'] is String && (json['next'] as String).isNotEmpty
      ? json['next'] as String
      : null;
}

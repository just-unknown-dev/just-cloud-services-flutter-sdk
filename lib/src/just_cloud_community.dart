/// Games players make and share with the game's other players, each with a
/// board and saves of its own (docs/design/community.md).
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth.dart';
import 'just_cloud_data.dart';
import 'player_text.dart';
import 'storage.dart';

/// Whether a community game is shown to players.
enum CommunityGameState {
  /// Shown to every player of the game.
  live,

  /// Hidden: only its creator sees it.
  hidden,
}

/// Who hid a community game.
enum CommunityHiddenBy {
  /// Reports by players signed in with an account, from five places.
  reports,

  /// The game's developer, in the dashboard.
  developer,

  /// The developer, when they banned its creator from publishing.
  ban,
}

/// What a community game's board ranks.
enum CommunityBoardOrder {
  /// The best score: higher is better, 0 to 1,000,000,000.
  high,

  /// The fastest win in milliseconds: lower is better, 500 to 3,600,000.
  low,
}

/// What an extra board of a community game ranks, beside the game's own
/// board. A game has up to [JustCloudCommunity.maxExtraBoards] open.
enum CommunityBoardKind {
  /// Levels won: higher is better, 0 to 1,000.
  levels(CommunityBoardOrder.high),

  /// The longest survival in milliseconds: higher is better, 0 to
  /// 86,400,000 (a day).
  survival(CommunityBoardOrder.high),

  /// The fastest win in milliseconds: lower is better, 500 to 3,600,000.
  fastest(CommunityBoardOrder.low);

  const CommunityBoardKind(this.order);

  /// How it ranks: fixed by the kind.
  final CommunityBoardOrder order;
}

/// Why a player reports a community game.
enum CommunityReportReason {
  /// Rude, hateful or not fit for the game's players.
  offensive,

  /// Advertising, or the same game over and over.
  spam,

  /// It can't be played: a level that can't be won, or doesn't load.
  broken,

  /// Its board's scores can't be real.
  cheating,

  /// Anything else.
  other,
}

/// A community game's board, which the server makes with the game: its
/// scores go through [JustCloudLeaderboards] as any board's, by [id].
/// Players' best is kept, it never resets, and a player scores at most once
/// every 2 seconds.
class CommunityBoard {
  /// The board [id], ranking by [order], [open] or closed.
  const CommunityBoard({
    required this.id,
    required this.order,
    required this.open,
    this.kind,
  });

  /// [json] as the data API sends it: `{id, order, on}`, and an extra
  /// board's `kind`.
  factory CommunityBoard.fromJson(Map<String, Object?> json) => CommunityBoard(
    id: stringOf(json, 'id'),
    order: json['order'] == 'low'
        ? CommunityBoardOrder.low
        : CommunityBoardOrder.high,
    open: json['on'] != false,
    kind: CommunityBoardKind.values
        .where((k) => k.name == json['kind'])
        .firstOrNull,
  );

  /// `u-` and the game's ID, and for an extra board `-` and its [kind].
  final String id;

  final CommunityBoardOrder order;

  /// Whether it takes scores: its creator closes it by updating the game
  /// with `closeBoard`, or an extra one with `boards` that leave it out. A
  /// closed board keeps its scores, and still shows.
  final bool open;

  /// What an extra board ranks: null for the game's own board.
  final CommunityBoardKind? kind;
}

/// A game a player made, as listings show it: not its levels, which
/// [JustCloudCommunity.content] downloads.
class CommunityGame {
  /// A community game with these details.
  const CommunityGame({
    required this.id,
    required this.rev,
    required this.creator,
    required this.creatorName,
    required this.title,
    required this.description,
    required this.levels,
    required this.bytes,
    required this.state,
    this.card,
    this.mode,
    this.board,
    this.boards = const [],
    this.created,
    this.updated,
    this.hiddenBy,
    this.reports,
    this.guestReports,
  });

  /// [json] as the data API sends it: `{id, rev, creator, creatorName,
  /// title, description, card, mode, levels, bytes, board, boards, state,
  /// created, updated}`, and in its creator's answers `hiddenBy`, `reports`
  /// and `guestReports`.
  factory CommunityGame.fromJson(Map<String, Object?> json) {
    final board = json['board'];
    final card = json['card'];
    int? count(String name) =>
        json[name] is num ? (json[name] as num).toInt() : null;
    return CommunityGame(
      id: stringOf(json, 'id'),
      rev: intOf(json, 'rev'),
      creator: stringOf(json, 'creator'),
      creatorName: stringOf(json, 'creatorName'),
      title: stringOf(json, 'title'),
      description: stringOf(json, 'description'),
      card: card is Map<String, Object?> ? card : null,
      mode: json['mode'] is String ? json['mode'] as String : null,
      levels: intOf(json, 'levels'),
      bytes: intOf(json, 'bytes'),
      board: board is Map<String, Object?>
          ? CommunityBoard.fromJson(board)
          : null,
      // Before Just Cloud Services 1.4.0, there are none. A kind this SDK
      // doesn't know is left out.
      boards: json['boards'] is List
          ? [
              for (final b in listOf(json, 'boards'))
                if (CommunityBoard.fromJson(b) case final extra
                    when extra.kind != null)
                  extra,
            ]
          : const [],
      state: json['state'] == 'hidden'
          ? CommunityGameState.hidden
          : CommunityGameState.live,
      created: timeOf(json, 'created'),
      updated: timeOf(json, 'updated'),
      hiddenBy: CommunityHiddenBy.values
          .where((h) => h.name == json['hiddenBy'])
          .firstOrNull,
      reports: count('reports'),
      guestReports: count('guestReports'),
    );
  }

  /// Its ID, 16 lowercase letters and digits: newer games' sort after older
  /// ones'.
  final String id;

  /// 1 when published, and one more each update. Give it back to
  /// [JustCloudCommunity.update].
  final int rev;

  /// The player who made it, and the name they go by now.
  final String creator;
  final String creatorName;

  /// Its title, which its board takes as its name, and its description.
  final String title;
  final String description;

  /// What the feed shows of it, as the game sent it: null for none.
  final Map<String, Object?>? card;

  /// Which of the game's kinds of game it is, as the game names it: null
  /// for none.
  final String? mode;

  /// How many levels it has, and the size of its content as JSON.
  final int levels;
  final int bytes;

  /// Its board: null for none.
  final CommunityBoard? board;

  /// Its extra boards, open or closed, each with its [CommunityBoard.kind]:
  /// levels won, the longest survival, the fastest win. Most games have
  /// none.
  final List<CommunityBoard> boards;

  /// Whether players see it. Anyone else only ever sees live games.
  final CommunityGameState state;

  final DateTime? created;
  final DateTime? updated;

  /// Only in its creator's own answers: who hid it, and how many players
  /// reported it since the developer last looked, signed in and as guests.
  final CommunityHiddenBy? hiddenBy;
  final int? reports;
  final int? guestReports;

  /// Whether it's hidden from other players (only its creator can tell).
  bool get isHidden => state == CommunityGameState.hidden;
}

/// One page of community games, newest first.
class CommunityPage {
  /// [games], and the [next] page's cursor.
  const CommunityPage({required this.games, this.next});

  /// [json] as `GET community` answers: `{games, next}`.
  factory CommunityPage.fromJson(Map<String, Object?> json) => CommunityPage(
    games: [
      for (final game in listOf(json, 'games')) CommunityGame.fromJson(game),
    ],
    next: json['next'] is String && (json['next'] as String).isNotEmpty
        ? json['next'] as String
        : null,
  );

  /// Up to 50 games, newest first.
  final List<CommunityGame> games;

  /// Give it to [JustCloudCommunity.list] as `cursor` for the next page;
  /// null on the last.
  final String? next;
}

/// A community game with its levels, as its creator published them.
class CommunityContent {
  const CommunityContent({required this.game, required this.content});

  /// The game as it is now: [content] is its revision [CommunityGame.rev].
  final CommunityGame game;

  /// What the creator's game sent as `content`: a JSON object with 1 to 10
  /// `levels`.
  final Map<String, Object?> content;
}

/// A community game the player has saves for.
class CommunitySavedGame {
  const CommunitySavedGame({
    required this.id,
    required this.keys,
    required this.bytes,
    this.updated,
  });

  /// [json] as `GET community-saves` lists it: `{id, keys, bytes, updated}`.
  factory CommunitySavedGame.fromJson(Map<String, Object?> json) =>
      CommunitySavedGame(
        id: stringOf(json, 'id'),
        keys: intOf(json, 'keys'),
        bytes: intOf(json, 'bytes'),
        updated: timeOf(json, 'updated'),
      );

  /// The game's ID: it may since have been deleted.
  final String id;

  /// How many keys, and how many bytes of values, the player keeps for it.
  final int keys;
  final int bytes;

  /// When they last changed.
  final DateTime? updated;
}

/// Games players make with the game and share with its other players: the
/// feed, newest first, publishing, updating and deleting them, reports to
/// the game's developer, and each game's board and saves.
///
/// ```dart
/// final community = JustCloudCommunity(players);
/// if (community.canPublish) {
///   final game = await community.publish(
///     title: 'Canyon run',
///     content: {'levels': [level]},
///     board: CommunityBoardOrder.high,
///     boards: {CommunityBoardKind.levels},
///     terms: 1,
///   );
/// }
/// final page = await community.list();
/// final levels = await community.content(page.games.first.id);
/// ```
///
/// It needs the game's Storage, with community games on in the dashboard,
/// and Player accounts. Any player reads the feed, plays the games and
/// reports them; only players signed in with a username or Google
/// ([canPublish]) publish, up to 20 games each. Reports by players signed
/// in with an account from five different places (addresses) hide a game
/// until the developer looks at it; guests' reports are counted but never
/// hide one.
///
/// Calls throw [DataException]: 400 for a title, description, card, mode
/// or content the server won't take (checked before calling), `terms-required`
/// for no or old terms, and `text-refused` for a word the game doesn't
/// allow; 403 `service-off` when community games are off,
/// `account-required` for a guest, and `publishing-banned` for a creator
/// the developer banned; 404 for no such game; 409 `creator-limit` at 20
/// games, and for an update from an old revision ([DataException.rev]);
/// 413 for content over 256 KB; 429 past 10 publishes and updates, 30
/// tries at them (refused ones count), or 30 reports, an hour; 507
/// `community-full` when the project has 100,000.
class JustCloudCommunity {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudCommunity(JustCloudAuth auth, {String? apiUrl, http.Client? client})
    : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudCommunity.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The longest title and description, in characters.
  static const maxTitleLength = 40;
  static const maxDescriptionLength = 300;

  /// The most levels a game has.
  static const maxLevels = 10;

  /// The most extra boards a game has open, beside its own.
  static const maxExtraBoards = 2;

  /// The biggest content, and card, as compact JSON.
  static const maxContentBytes = 256 * 1024;
  static const maxCardBytes = 2 * 1024;

  /// The longest note a report has, in characters.
  static const maxNoteLength = 200;

  /// The most games one player has published, hidden ones too.
  static const maxGamesPerCreator = 20;

  /// The community terms' version the server asks for in 1.2.0: show the
  /// player the terms, and send the version they accepted as `terms`.
  static const terms = 1;

  /// A game's ID, as the server makes it.
  static final _id = RegExp(r'^[0-9a-z]{16}$');

  /// A mode, as the server takes it.
  static final _mode = RegExp(r'^[a-z][a-z0-9-]{0,19}$');

  /// Whether the signed-in player may publish: they have a username or
  /// Google. Guests play and report games, and sign up or link an account
  /// to make them.
  bool get canPublish {
    final player = _api.auth.player.value;
    return player != null && !player.isAnonymous;
  }

  /// A page of up to 50 games, newest first: the game's live games and the
  /// player's own hidden ones; with [mine], only the player's own (up to
  /// 20, all in one page); with [creator], only that player's. The player's
  /// own games come with who hid them and their reports. Give the last
  /// page's [CommunityPage.next] as [cursor] for the next; it's null on the
  /// last page.
  Future<CommunityPage> list({
    String? cursor,
    bool mine = false,
    String? creator,
  }) async => CommunityPage.fromJson(
    await _api.call(
      'GET',
      'community',
      query: {'cursor': ?cursor, if (mine) 'mine': 'true', 'creator': ?creator},
    ),
  );

  /// The game [id]. A hidden game is a 404, unless it's the player's.
  Future<CommunityGame> get(String id) async => CommunityGame.fromJson(
    objectOf(await _api.call('GET', 'community/${_checked(id)}'), 'game'),
  );

  /// The game [id] with its levels, from a download the data API signs for
  /// 10 minutes.
  Future<CommunityContent> content(String id) async {
    final answer = await _api.call('GET', 'community/${_checked(id)}');
    final game = CommunityGame.fromJson(objectOf(answer, 'game'));
    final bytes = await downloadSigned(_api, {
      'url': answer['url'],
      'file': {'size': game.bytes},
    }, largest: maxContentBytes);
    Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      json = null;
    }
    if (json is! Map<String, Object?>) {
      throw const DataException(null, [
        'The community game’s levels aren’t ones this game can read.',
      ]);
    }
    return CommunityContent(game: game, content: json);
  }

  /// Publishes a game the player made: [title] (1 to 40 characters, on one
  /// line, which its board takes as its name), an optional [description]
  /// (up to 300, which may break lines with `\n`), an optional [card] for
  /// the feed (up to 2 KB as JSON), an optional [mode] (the game's name for
  /// its kind, 1 to 20 lowercase letters, digits or `-`), and [content], a
  /// JSON object with 1 to 10 `levels` (objects), up to 256 KB as compact
  /// JSON: what's in a level is the game's to check. With [board], the
  /// server makes its board at once, and with [boards] up to
  /// [maxExtraBoards] extra ones beside it. [terms] is the community terms'
  /// version the player accepted ([JustCloudCommunity.terms]).
  ///
  /// Every word in the title, description, card and content is checked
  /// against the words the game doesn't allow: a 400 `text-refused` says
  /// one was found. Lengths count characters (code points) after trimming,
  /// and sizes are the content as this SDK encodes it.
  Future<CommunityGame> publish({
    required String title,
    String? description,
    Map<String, Object?>? card,
    String? mode,
    required Map<String, Object?> content,
    CommunityBoardOrder? board,
    Set<CommunityBoardKind> boards = const {},
    required int terms,
  }) async => CommunityGame.fromJson(
    objectOf(
      await _api.call(
        'POST',
        'community',
        body: _upload(
          title: title,
          description: description,
          card: card,
          mode: mode,
          content: content,
          terms: terms,
          board: board == null ? null : {'order': board.name},
          sendBoard: board != null,
          boards: boards.isEmpty ? null : boards,
        ),
      ),
      'game',
    ),
  );

  /// Updates the player's game [id] in place, made from its revision [rev]:
  /// its ID, board and scores, and players' saves stay. Its fields are as
  /// [publish]'s, all sent again. Its board stays as it is unless
  /// [board] (opens it, or makes it; its order can't change) or
  /// [closeBoard] (it keeps its scores) says otherwise. So do its extra
  /// boards unless [boards] says which are to be open: those in it are
  /// opened or made, the others closed. A hidden game stays hidden. If it
  /// changed since [rev], a 409 says its [DataException.rev] now: load it
  /// again, then change it.
  Future<CommunityGame> update(
    String id, {
    required int rev,
    required String title,
    String? description,
    Map<String, Object?>? card,
    String? mode,
    required Map<String, Object?> content,
    CommunityBoardOrder? board,
    bool closeBoard = false,
    Set<CommunityBoardKind>? boards,
    required int terms,
  }) async {
    if (board != null && closeBoard) {
      throw ArgumentError('Give a board to open, or closeBoard, not both.');
    }
    return CommunityGame.fromJson(
      objectOf(
        await _api.call(
          'PUT',
          'community/${_checked(id)}',
          body: {
            'rev': rev,
            ..._upload(
              title: title,
              description: description,
              card: card,
              mode: mode,
              content: content,
              terms: terms,
              board: board == null ? null : {'order': board.name},
              sendBoard: board != null || closeBoard,
              boards: boards,
            ),
          },
        ),
        'game',
      ),
    );
  }

  /// Deletes the player's game [id]: its boards and players' saves for it
  /// go too. Only its creator can.
  Future<void> delete(String id) async {
    await _api.call('DELETE', 'community/${_checked(id)}');
  }

  /// Reports the game [id] to the game's developer, for [reason], with an
  /// optional [note] (up to 200 characters). A player reports a game once;
  /// reporting it again does nothing. Players don't report their own.
  Future<void> report(
    String id,
    CommunityReportReason reason, {
    String? note,
  }) async {
    final text = note?.trim() ?? '';
    if (text.runes.length > maxNoteLength || refusedCharacters.hasMatch(text)) {
      throw const DataException(400, [
        'A report’s note is at most $maxNoteLength characters of text.',
      ]);
    }
    await _api.call(
      'POST',
      'community/${_checked(id)}/reports',
      body: {'reason': reason.name, if (text.isNotEmpty) 'note': text},
    );
  }

  /// The player's saves for the game [id]: progress in its levels, kept
  /// apart from their own cloud data.
  CommunitySaves saves(String id) => CommunitySaves._(_api, _checked(id));

  /// The games the player has saves for, most recently changed first, up
  /// to 100. Deleting a game's saves ([CommunitySaves.deleteAll]) frees its
  /// place.
  Future<List<CommunitySavedGame>> savedGames() async => [
    for (final game in listOf(
      await _api.call('GET', 'community-saves'),
      'games',
    ))
      CommunitySavedGame.fromJson(game),
  ];

  /// Lets go of the HTTP client it made.
  void dispose() => _api.close();

  // ── Inside ────────────────────────────────────────────────────────────────

  static String _checked(String id) {
    if (!_id.hasMatch(id)) {
      throw DataException(404, ['There is no community game $id.']);
    }
    return id;
  }

  /// An upload's body, checked as the server checks it.
  static Map<String, Object?> _upload({
    required String title,
    required String? description,
    required Map<String, Object?>? card,
    required String? mode,
    required Map<String, Object?> content,
    required int terms,
    required Map<String, Object?>? board,
    required bool sendBoard,
    required Set<CommunityBoardKind>? boards,
  }) {
    final shownAs = title.trim();
    final about = description?.trim() ?? '';
    final problems = <String>[
      if (shownAs.isEmpty ||
          shownAs.runes.length > maxTitleLength ||
          shownAs.contains('\n') ||
          refusedCharacters.hasMatch(shownAs))
        'A community game’s title is 1 to $maxTitleLength characters, on '
            'one line.',
      if (about.runes.length > maxDescriptionLength ||
          refusedCharacters.hasMatch(about))
        'A community game’s description is up to $maxDescriptionLength '
            'characters of text.',
      if (card != null && utf8.encode(jsonEncode(card)).length > maxCardBytes)
        'A community game’s card is at most ${maxCardBytes ~/ 1024} KB as '
            'JSON.',
      if (mode != null && !_mode.hasMatch(mode))
        'A community game’s mode is 1 to 20 lowercase letters, digits or '
            '"-", starting with a letter.',
      if (content['levels'] case final List levels
          when levels.isNotEmpty &&
              levels.length <= maxLevels &&
              levels.every((l) => l is Map))
        ...const <String>[]
      else
        'A community game’s content has 1 to $maxLevels levels, each an '
            'object.',
      if (boards != null && boards.length > maxExtraBoards)
        'A community game has at most $maxExtraBoards extra boards.',
    ];
    if (problems.isNotEmpty) throw DataException(400, problems);
    if (utf8.encode(jsonEncode(content)).length > maxContentBytes) {
      throw const DataException(413, [
        'A community game’s content is at most ${maxContentBytes ~/ 1024} KB '
            'as JSON.',
      ]);
    }
    return {
      'title': shownAs,
      if (about.isNotEmpty) 'description': about,
      'card': ?card,
      'mode': ?mode,
      'content': content,
      if (sendBoard) 'board': board,
      if (boards != null) 'boards': [for (final kind in boards) kind.name],
      'terms': terms,
    };
  }
}

/// A player's saves for one community game: up to 10 keys and 16 KB of
/// values, kept apart from their own cloud data, as [JustCloudData] keeps
/// that (the same keys, values and versions). A player keeps saves for up
/// to 100 games; past that, a 413 `over-quota` says to delete some games'
/// saves first. A game that's been deleted is a 404, and its saves go with
/// it.
class CommunitySaves {
  CommunitySaves._(this._api, this.game);

  final DataApi _api;

  /// The community game's ID.
  final String game;

  /// The most keys, and bytes of values, the player keeps for one game.
  static const maxKeys = 10;
  static const maxBytes = 16 * 1024;

  /// The most games a player keeps saves for.
  static const maxGames = 100;

  String get _path => 'community/$game/data';

  /// [key]'s value, or null when there's none.
  Future<CloudValue?> get(String key) async => (await getAll(keys: [key]))[key];

  /// The player's values for the game by key: those of [keys], or all.
  Future<Map<String, CloudValue>> getAll({Iterable<String>? keys}) =>
      readValues(_api, _path, keys);

  /// Saves [value] as [key]: its new version.
  Future<int> set(String key, Object? value, {int? ifVersion}) async =>
      (await setMany({key: value}, ifVersions: {key: ?ifVersion}))[key]!;

  /// Saves [values] and deletes [delete], all or none: each key's new
  /// version (0 for one deleted). [ifVersions] holds keys' versions to
  /// change them only at.
  Future<Map<String, int>> setMany(
    Map<String, Object?> values, {
    Iterable<String> delete = const [],
    Map<String, int> ifVersions = const {},
  }) => changeValues(_api, _path, values, delete, ifVersions);

  /// Deletes [key].
  Future<void> delete(String key, {int? ifVersion}) =>
      setMany(const {}, delete: [key], ifVersions: {key: ?ifVersion});

  /// Deletes all the player's saves for the game, which frees its place
  /// among their 100: whether there were any.
  Future<bool> deleteAll() async =>
      (await _api.call('DELETE', _path))['deleted'] == true;
}

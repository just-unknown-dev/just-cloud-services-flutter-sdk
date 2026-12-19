/// Leaderboards in the cloud, as the engine's `LeaderboardManager` reaches
/// them (docs/design/cloud-data-leaderboards.md, "Leaderboards").
library;

import 'package:http/http.dart' as http;
import 'package:just_game_services/just_game_services.dart';

import 'data_api.dart';
import 'just_cloud_auth_provider.dart';

/// A leaderboard, as its game's developer set it up in the dashboard.
class CloudBoard {
  const CloudBoard({
    required this.id,
    required this.name,
    required this.higherIsBetter,
    required this.keepsBest,
    required this.reset,
    required this.open,
    required this.min,
    required this.max,
    required this.every,
    required this.period,
    this.ends,
  });

  factory CloudBoard.fromJson(Map<String, Object?> json) => CloudBoard(
    id: stringOf(json, 'id'),
    name: stringOf(json, 'name'),
    higherIsBetter: json['order'] != 'low',
    keepsBest: json['keep'] != 'latest',
    reset: stringOf(json, 'reset', 'never'),
    open: json['open'] != false,
    min: intOf(json, 'min'),
    max: intOf(json, 'max'),
    every: Duration(seconds: intOf(json, 'every')),
    period: stringOf(json, 'period', 'all'),
    ends: timeOf(json, 'ends'),
  );

  /// Its id: `LeaderboardDefinition.id` in the game.
  final String id;
  final String name;

  /// Whether a higher score is better; otherwise lower is (times).
  final bool higherIsBetter;

  /// Whether it keeps a player's best score; otherwise their latest.
  final bool keepsBest;

  /// When it starts afresh: `never`, `daily`, `weekly` or `monthly` (UTC).
  final String reset;

  /// Whether it takes scores.
  final bool open;

  /// The lowest and highest scores it takes.
  final int min;
  final int max;

  /// The least time between one player's scores.
  final Duration every;

  /// The current period: `all`, or like `2026-12-11`, `2026-W50`, `2026-12`.
  final String period;

  /// When the current period ends; null for one that never resets.
  final DateTime? ends;
}

/// One player's score on a leaderboard.
class ScoreRow {
  const ScoreRow({
    required this.rank,
    required this.player,
    required this.name,
    required this.score,
    this.at,
  });

  factory ScoreRow.fromJson(Map<String, Object?> json) => ScoreRow(
    rank: json['rank'] is num ? (json['rank'] as num).toInt() : null,
    player: stringOf(json, 'player'),
    name: stringOf(json, 'name'),
    score: intOf(json, 'score'),
    at: timeOf(json, 'at'),
  );

  /// 1 for the best. Null past the 1,000th, which aren't counted.
  final int? rank;

  /// The player's ID.
  final String player;

  /// Their name ([JustCloudNames]).
  final String name;
  final int score;

  /// When they sent it.
  final DateTime? at;
}

/// The top scores of a leaderboard's period.
class BoardScores {
  const BoardScores({
    required this.board,
    required this.period,
    required this.players,
    required this.scores,
  });

  factory BoardScores.fromJson(Map<String, Object?> json) => BoardScores(
    board: CloudBoard.fromJson(_object(json, 'board')),
    period: stringOf(json, 'period'),
    players: intOf(json, 'players'),
    scores: [for (final row in listOf(json, 'scores')) ScoreRow.fromJson(row)],
  );

  final CloudBoard board;

  /// The period they're from.
  final String period;

  /// How many players have a score in it.
  final int players;

  /// Best first.
  final List<ScoreRow> scores;
}

/// The signed-in player's place on a leaderboard.
class MyScore {
  const MyScore({
    required this.board,
    required this.period,
    required this.players,
    required this.me,
    required this.above,
    required this.below,
  });

  factory MyScore.fromJson(Map<String, Object?> json) => MyScore(
    board: CloudBoard.fromJson(_object(json, 'board')),
    period: stringOf(json, 'period'),
    players: intOf(json, 'players'),
    me: json['me'] is Map<String, Object?>
        ? ScoreRow.fromJson(json['me'] as Map<String, Object?>)
        : null,
    above: [for (final row in listOf(json, 'above')) ScoreRow.fromJson(row)],
    below: [for (final row in listOf(json, 'below')) ScoreRow.fromJson(row)],
  );

  final CloudBoard board;
  final String period;
  final int players;

  /// Their score and rank; null when they have none in the period.
  final ScoreRow? me;

  /// The scores just better than theirs, best first, and just worse.
  final List<ScoreRow> above;
  final List<ScoreRow> below;
}

/// What sending a score did.
class SubmittedScore {
  const SubmittedScore({
    required this.improved,
    required this.best,
    required this.period,
  });

  factory SubmittedScore.fromJson(Map<String, Object?> json) => SubmittedScore(
    improved: json['improved'] == true,
    best: intOf(json, 'best'),
    period: stringOf(json, 'period'),
  );

  /// Whether it's now the player's score on the board.
  final bool improved;

  /// Their score on the board now.
  final int best;

  /// The period it went into.
  final String period;
}

/// A page of a game's leaderboards, by ID.
class BoardPage {
  /// [boards], and the [next] page's cursor.
  const BoardPage({required this.boards, this.next});

  /// Up to the page's limit (100 at most), by ID.
  final List<CloudBoard> boards;

  /// Give it back as `after` for the next page; null on the last.
  final String? next;
}

/// Just Cloud Services' leaderboards for the engine's `LeaderboardManager`:
///
/// ```dart
/// final boards = JustCloudLeaderboardProvider(players);
/// LeaderboardManager()
///   ..define(const LeaderboardDefinition(id: 'high-scores'))
///   ..registerProvider(boards);
/// engine.leaderboard.submitScore('high-scores', 1200);
/// ```
///
/// A board's id is the one its developer gave it in the dashboard:
/// lowercase letters, digits, `_` and `-`. There is no built-in screen, so
/// `showLeaderboard` does nothing: draw the scores [top] and [myScore]
/// return. Calls throw [DataException]; the manager reports what its own
/// calls throw.
class JustCloudLeaderboardProvider implements LeaderboardProvider {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudLeaderboardProvider(
    JustCloudAuthProvider auth, {
    String? apiUrl,
    http.Client? client,
  }) : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudLeaderboardProvider.using(DataApi api) : _api = api;

  final DataApi _api;

  // ── LeaderboardProvider ───────────────────────────────────────────────────

  @override
  Future<void> initialize() async {}

  @override
  Future<void> submitScore(LeaderboardDefinition leaderboard, int score) =>
      submit(leaderboard.id, score);

  /// The top [limit] of the current period. A score past the 1,000th has
  /// rank 0.
  @override
  Future<List<LeaderboardEntry>> getTopScores(
    LeaderboardDefinition leaderboard, {
    int limit = 10,
  }) async => [
    for (final row in (await top(leaderboard.id, limit: limit)).scores)
      LeaderboardEntry(
        playerId: row.player,
        displayName: row.name,
        score: row.score,
        rank: row.rank ?? 0,
      ),
  ];

  /// Does nothing: there is no built-in screen.
  @override
  Future<void> showLeaderboard(LeaderboardDefinition leaderboard) async {}

  @override
  Future<void> dispose() async => _api.close();

  // ── Beyond LeaderboardProvider ────────────────────────────────────────────

  /// The game's leaderboards, every page of them. A game with many (one per
  /// level or per game in a list, say) reads them with [boardsPage] as it
  /// needs them, or not at all: [submit], [top] and [myScore] need only a
  /// board's ID.
  Future<List<CloudBoard>> boards() async {
    final all = <CloudBoard>[];
    String? after;
    do {
      final page = await boardsPage(after: after);
      all.addAll(page.boards);
      after = page.next;
    } while (after != null);
    return all;
  }

  /// Up to [limit] (1–100) of the game's leaderboards by ID, from after the
  /// board [after]: the [BoardPage.next] of the page before.
  Future<BoardPage> boardsPage({String? after, int limit = 100}) async {
    final answer = await _api.call(
      'GET',
      'boards',
      query: {'limit': '$limit', 'after': ?after},
    );
    final next = answer['next'];
    return BoardPage(
      boards: [
        for (final board in listOf(answer, 'boards'))
          CloudBoard.fromJson(board),
      ],
      next: next is String && next.isNotEmpty ? next : null,
    );
  }

  /// Sends the player's [score] to [board]. A [DataException] says why one
  /// isn't taken: out of the board's range (400), sooner than it allows
  /// (429), a closed board (409), a banned player (403).
  Future<SubmittedScore> submit(String board, int score) async =>
      SubmittedScore.fromJson(
        await _api.call('POST', 'boards/${_id(board)}', body: {'score': score}),
      );

  /// The top [limit] (1–100) scores of [board]'s [period]: `current`,
  /// `previous`, `all`, or one like `2026-12-11`, `2026-W50` or `2026-12`.
  Future<BoardScores> top(
    String board, {
    String period = 'current',
    int limit = 10,
  }) async => BoardScores.fromJson(
    await _api.call(
      'GET',
      'boards/${_id(board)}',
      query: {'period': period, 'limit': '$limit'},
    ),
  );

  /// The top scores of [board]'s last period: yesterday's, last week's or
  /// last month's winners.
  Future<BoardScores> previousTop(String board, {int limit = 10}) =>
      top(board, period: 'previous', limit: limit);

  /// The player's score and rank on [board] in [period], with [around]
  /// (0–10) scores either side.
  Future<MyScore> myScore(
    String board, {
    String period = 'current',
    int around = 0,
  }) async => MyScore.fromJson(
    await _api.call(
      'GET',
      'boards/${_id(board)}/me',
      query: {'period': period, 'around': '$around'},
    ),
  );

  static String _id(String board) => Uri.encodeComponent(board);
}

Map<String, Object?> _object(Map<String, Object?> json, String name) =>
    json[name] is Map<String, Object?>
    ? json[name] as Map<String, Object?>
    : const {};

/// The game's files: those its developer uploads in the dashboard, which
/// anyone can download from the game's host (docs/design/storage-analytics.md,
/// "Game files").
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'config.dart' as config;
import 'data_api.dart';
import 'options.dart';
import 'storage.dart';

/// A game file, as the game's `files.json` lists it.
class GameFile {
  /// A file with these details.
  const GameFile({
    required this.path,
    required this.size,
    required this.type,
    required this.etag,
    this.updated,
  });

  /// [json] as `files.json` has it: `{path, size, type, etag, updated}`.
  factory GameFile.fromJson(Map<String, Object?> json) => GameFile(
    path: stringOf(json, 'path'),
    size: intOf(json, 'size'),
    type: stringOf(json, 'type', 'application/octet-stream'),
    etag: stringOf(json, 'etag'),
    updated: timeOf(json, 'updated'),
  );

  /// Where it is under `/files/`: like `levels/1.json`.
  final String path;

  /// Its size in bytes.
  final int size;

  /// Its content type, like `application/json`.
  final String type;

  /// A tag that changes whenever its content does.
  final String etag;

  /// When it was last uploaded.
  final DateTime? updated;
}

/// The game's files, which its developer uploads in the dashboard (up to
/// 100 MB a file and 1 GB a game). They're public: anyone with a file's
/// URL can download it, so a game needs no sign-in for them, and they
/// suit levels, tuning and art it adds after release.
///
/// ```dart
/// final files = JustCloudFiles(game: 'dustline');
/// for (final file in await files.list()) print(file.path);
/// final level = await files.download('levels/1.json');
/// ```
///
/// They're served from `https://{game}.play.justunknown.com/files/{path}`,
/// listed in `/files.json` there, with no API key: Play's addresses aren't
/// the APIs'. Both can be up to a minute old after the developer changes
/// them. [download] keeps the bytes in memory by the file's etag, so a file
/// that hasn't changed is downloaded once a run; it downloads a file even
/// when the list can't be read.
///
/// A game that knows the etag of the file it wants, from a list of its own
/// such as its `games.json`, downloads that version with
/// `download(path, etag: etag)`. It reads no `files.json`, and the address
/// it asks, `/files/_v/{etag}/{path}`, is kept by Play and by browsers for a
/// day, not a minute. A version that isn't served (the file changed since)
/// is downloaded from the file's own address instead: the file as it is now.
///
/// Calls throw [DataException]: 404 when there's no such file, or when the
/// game has no Storage (or no files yet); 400 for a path that can't be a
/// file's, or an etag that can't be one; null when the files couldn't be
/// reached.
class JustCloudFiles {
  /// [game] is its name on Play (its subdomain), `JustCloud.initialize`'s
  /// unless given; without either, it throws a [StateError]. [root] is
  /// Play's host. Up to [maxCachedBytes] of downloads are kept in memory,
  /// the most recently used first.
  JustCloudFiles({
    String? game,
    this.root = config.playRoot,
    this.maxCachedBytes = 32 * 1024 * 1024,
    http.Client? client,
    DateTime Function()? now,
  }) : game = gameOr(game, 'JustCloudFiles'),
       _client = client,
       _ownsClient = client == null,
       _now = now ?? DateTime.now;

  /// The game's name on Play.
  final String game;

  /// Play's host: the game is at `https://{game}.{root}/`.
  final String root;

  /// How many bytes of downloads it keeps in memory at most. A bigger file
  /// isn't kept.
  final int maxCachedBytes;

  /// How long [download] trusts the list it last read for files' etags.
  static const listMaxAge = Duration(seconds: 60);

  /// The longest `files.json` it reads: a large project's 50,000 files, at
  /// most about 350 bytes each.
  static const maxListBytes = 32 * 1024 * 1024;

  final bool _ownsClient;
  final DateTime Function() _now;
  http.Client? _client;

  Map<String, GameFile>? _list;
  DateTime? _listRead;
  Future<List<GameFile>>? _listing;
  final _cache = <String, ({String etag, Uint8List bytes})>{};
  final _downloads = <String, Future<Uint8List>>{};
  var _cachedBytes = 0;

  /// The game's host: `https://{game}.{root}/`.
  Uri get baseUrl => Uri.https('$game.$root', '/');

  /// How many bytes of downloads it keeps in memory now.
  int get cachedBytes => _cachedBytes;

  /// The game's files, from its `files.json`. Calls made while one is on
  /// the way share its answer.
  Future<List<GameFile>> list() => _listing ??= _readList().whenComplete(() {
    _listing = null;
  });

  Future<List<GameFile>> _readList() async {
    final response = await _get(
      baseUrl.resolve('files.json'),
      const Duration(seconds: 20),
      maxBytes: maxListBytes,
    );
    if (response.statusCode != 200) {
      throw _refused(response.statusCode, 'files.json');
    }
    Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      json = null;
    }
    if (json is! Map<String, Object?>) {
      throw const DataException(null, [
        'The game’s list of files can’t be read.',
      ]);
    }
    final files = [
      for (final item in listOf(json, 'files')) GameFile.fromJson(item),
    ];
    _list = {for (final file in files) file.path: file};
    _listRead = _now();
    return files;
  }

  /// [path]'s URL, for anything that downloads by URL (an image widget, a
  /// browser). With [etag], the URL of that version,
  /// `/files/_v/{etag}/{path}`, which Play and browsers keep for a day: it
  /// answers the file as it is now, so check its `ETag` if it matters.
  /// Throws [DataException] (400) for a path that can't be a file's, or an
  /// etag that can't be one.
  Uri url(String path, {String? etag}) {
    checkPath(path);
    if (etag == null) return baseUrl.resolve('files/$path');
    return baseUrl.resolve('files/_v/${_version(etag)}/$path');
  }

  /// [path]'s bytes. They're kept in memory by the etag the file came with:
  /// while the list (read again when it's over a minute old) has the same
  /// etag, the kept bytes are given without downloading them again. When
  /// the list can't be read, the file is downloaded all the same; and when
  /// that can't be reached either (offline), the kept bytes are given,
  /// however old. Calls for one path made while its download is on the way
  /// share it. The bytes can't be changed; copy them to change them.
  ///
  /// With [etag], that version of the file, from its versioned address (see
  /// [JustCloudFiles]), with no list read: bytes kept under that etag are
  /// given at once; otherwise it's downloaded, and kept only if the answer's
  /// etag is the one asked for. An answer of another version (the file
  /// changed since the etag was read) is never kept under it: the file's
  /// own address is asked instead, and its bytes, the file as it is now,
  /// are given and kept by their own etag. Offline, bytes kept under another
  /// etag aren't given: the etag says they're old.
  Future<Uint8List> download(String path, {String? etag}) async {
    final address = url(path);
    if (etag != null) {
      final version = _version(etag);
      final key = '$path#$version'; // no path has a "#"
      return _downloads[key] ??= _downloadVersion(path, version).whenComplete(
        () {
          _downloads.remove(key);
        },
      );
    }
    // A block body: returning the removed future would wait on itself.
    return _downloads[path] ??= _download(path, address).whenComplete(() {
      _downloads.remove(path);
    });
  }

  Future<Uint8List> _downloadVersion(String path, String etag) async {
    final kept = _cache[path];
    if (kept != null && kept.etag == etag) {
      _cache[path] = _cache.remove(path)!; // now the most recently used
      return kept.bytes;
    }
    final timeout = transferTime(maxGameFileBytes);
    final versioned = await _get(url(path, etag: etag), timeout);
    if (versioned.statusCode == 200 &&
        _tag(versioned.headers['etag']) == etag) {
      final bytes = versioned.bodyBytes.asUnmodifiableView();
      _keep(path, etag, bytes);
      return bytes;
    }
    // Not that version: the file changed since its etag was read, or it's
    // gone. Its own address has it as it is now.
    final response = await _get(url(path), timeout);
    if (response.statusCode != 200) throw _refused(response.statusCode, path);
    final bytes = response.bodyBytes.asUnmodifiableView();
    final tag = _tag(response.headers['etag']);
    if (tag == null) {
      _forget(path);
    } else {
      _keep(path, tag, bytes);
    }
    return bytes;
  }

  Future<Uint8List> _download(String path, Uri address) async {
    GameFile? listed;
    try {
      listed = await _listed(path);
    } on DataException {
      // No list (a busy host, or a change whose list wasn't rewritten): the
      // file itself may still be served.
      listed = null;
    }
    final etag = listed == null ? null : _tag(listed.etag);
    final kept = _cache[path];
    if (kept != null && etag != null && kept.etag == etag) {
      _cache[path] = _cache.remove(path)!; // now the most recently used
      return kept.bytes;
    }
    final http.Response response;
    try {
      response = await _get(
        address,
        transferTime(listed?.size ?? maxGameFileBytes),
      );
    } on DataException {
      // Unreachable, and no list to say the kept bytes are old (one that
      // says so is the latest word): they're the best there is.
      if (kept == null || etag != null) rethrow;
      _cache[path] = _cache.remove(path)!;
      return kept.bytes;
    }
    if (response.statusCode != 200) throw _refused(response.statusCode, path);
    final bytes = response.bodyBytes.asUnmodifiableView();
    // Kept only by the answer's own etag, never the list's: the list and
    // the file are each cached for a minute, so the list can be newer than
    // these bytes. A web game reads the etag on its own site, and from any
    // other origin too, since `/files/` exposes `ETag` to CORS.
    final tag = _tag(response.headers['etag']);
    if (tag == null) {
      _forget(path);
    } else {
      _keep(path, tag, bytes);
    }
    return bytes;
  }

  /// Forgets the downloads it keeps in memory.
  void clearCache() {
    _cache.clear();
    _cachedBytes = 0;
  }

  /// Lets go of the HTTP client it made, and of the downloads it keeps.
  void dispose() {
    clearCache();
    if (_ownsClient) {
      _client?.close();
      _client = null;
    }
  }

  // ── Inside ────────────────────────────────────────────────────────────────

  /// [path] in a list under a minute old, read again if need be; null when
  /// it isn't listed (yet: the list can be a minute behind).
  Future<GameFile?> _listed(String path) async {
    final read = _listRead;
    if (_list == null ||
        read == null ||
        _now().difference(read) >= listMaxAge) {
      await list();
    }
    return _list![path];
  }

  void _keep(String path, String etag, Uint8List bytes) {
    _forget(path);
    if (bytes.length > maxCachedBytes) return;
    _cache[path] = (etag: etag, bytes: bytes);
    _cachedBytes += bytes.length;
    while (_cachedBytes > maxCachedBytes && _cache.isNotEmpty) {
      final oldest = _cache.keys.first;
      _cachedBytes -= _cache.remove(oldest)!.bytes.length;
    }
  }

  void _forget(String path) {
    final old = _cache.remove(path);
    if (old != null) _cachedBytes -= old.bytes.length;
  }

  /// GET [url], refusing (413) an answer longer than [maxBytes] before
  /// more than that is kept: by default the largest game file there is.
  Future<http.Response> _get(
    Uri url,
    Duration timeout, {
    int maxBytes = maxGameFileBytes,
  }) async {
    try {
      return await Future(() async {
        final client = _client ??= http.Client();
        return limitedResponse(
          await client.send(http.Request('GET', url)),
          maxBytes,
          () => tooBig(maxBytes),
        );
      }).timeout(timeout);
    } on DataException {
      rethrow;
    } on Exception {
      throw const DataException(null, [
        'Couldn’t reach the game’s files. Check the connection and try again.',
      ]);
    }
  }

  DataException _refused(int status, String what) => switch (status) {
    // Not there, or the game has no Storage: the bucket says 403 for a key
    // it hasn't got.
    403 || 404 when what == 'files.json' => DataException(404, [
      '$game has no game files: its developer adds Storage, and uploads '
          'them, in the dashboard.',
    ]),
    403 || 404 => DataException(404, ['$game has no game file "$what".']),
    _ => DataException(status, ['The game’s files said $status. Try again.']),
  };

  /// [etag] as a versioned address takes it: S3's, 32 hex digits and, for
  /// a file uploaded in parts, `-` and their count. Quotes are dropped.
  static String _version(String etag) {
    final tag = _tag(etag) ?? '';
    if (!_etag.hasMatch(tag)) {
      throw DataException(400, [
        '"$etag" isn’t a game file’s etag: 32 hex digits, as files.json and '
            'the dashboard give it.',
      ]);
    }
    return tag;
  }

  static final _etag = RegExp(r'^[0-9a-f]{32}(?:-[0-9]{1,5})?$');

  /// [etag] without quotes or a weak mark; null for none.
  static String? _tag(String? etag) {
    if (etag == null) return null;
    var tag = etag.trim();
    if (tag.startsWith('W/')) tag = tag.substring(2);
    if (tag.length >= 2 && tag.startsWith('"') && tag.endsWith('"')) {
      tag = tag.substring(1, tag.length - 1);
    }
    return tag.isEmpty ? null : tag;
  }
}

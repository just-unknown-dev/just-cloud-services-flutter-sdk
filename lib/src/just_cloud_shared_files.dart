/// Files players share with each other, with moderation
/// (docs/design/storage-analytics.md, "Shared player files").
library;

import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth_provider.dart';
import 'storage.dart';

/// Whether a shared file is shown to players.
enum SharedFileState {
  /// Shown to every player of the game.
  visible,

  /// Hidden: by its game's developer, or after 5 players reported it.
  /// Only its owner sees it.
  hidden,
}

/// Why a player reports a shared file.
enum ReportReason {
  /// Advertising, or the same thing over and over.
  spam,

  /// Rude, hateful or not fit for the game's players.
  offensive,

  /// A save or level that cheats.
  cheating,

  /// Anything else.
  other,
}

/// Who shared a file.
class SharedFileOwner {
  /// The player [id], named [name].
  const SharedFileOwner({required this.id, required this.name});

  /// [json] as the data API sends it: `{id, name}`.
  factory SharedFileOwner.fromJson(Map<String, Object?> json) =>
      SharedFileOwner(id: stringOf(json, 'id'), name: stringOf(json, 'name'));

  /// Their player ID.
  final String id;

  /// Their display name ([JustCloudNames]) when they shared it.
  final String name;
}

/// A file a player shared.
class SharedFile {
  /// A shared file with these details.
  const SharedFile({
    required this.id,
    required this.name,
    required this.description,
    required this.owner,
    required this.size,
    required this.type,
    this.created,
    this.state,
    this.reports,
  });

  /// [json] as the data API sends it: `{id, name, description, owner: {id,
  /// name}, size, type, created, state, reports}`.
  factory SharedFile.fromJson(Map<String, Object?> json) => SharedFile(
    id: stringOf(json, 'id'),
    name: stringOf(json, 'name'),
    description: stringOf(json, 'description'),
    owner: SharedFileOwner.fromJson(objectOf(json, 'owner')),
    size: intOf(json, 'size'),
    type: stringOf(json, 'type', 'application/octet-stream'),
    created: timeOf(json, 'created'),
    state: SharedFileState.values
        .where((s) => s.name == json['state'])
        .firstOrNull,
    reports: json['reports'] is num ? (json['reports'] as num).toInt() : null,
  );

  /// Its ID: newer files' sort after older ones'.
  final String id;

  /// Its display name, 1 to 100 characters.
  final String name;

  /// Its description, up to 500 characters; empty for none.
  final String description;

  /// The player who shared it.
  final SharedFileOwner owner;

  /// Its size in bytes.
  final int size;

  /// Its content type.
  final String type;

  /// When it was shared.
  final DateTime? created;

  /// Whether players see it. Only in its owner's own answers; null in
  /// anyone else's (they only ever see visible files).
  final SharedFileState? state;

  /// How many players have reported it. Only in its owner's own answers.
  final int? reports;

  /// Whether it's hidden from other players (only its owner can tell).
  bool get isHidden => state == SharedFileState.hidden;
}

/// One page of shared files, newest first.
class SharedFilesPage {
  /// [files], and the [next] page's cursor.
  const SharedFilesPage({required this.files, this.next});

  /// [json] as `GET shared` answers: `{files, next}`.
  factory SharedFilesPage.fromJson(Map<String, Object?> json) =>
      SharedFilesPage(
        files: [
          for (final file in listOf(json, 'files')) SharedFile.fromJson(file),
        ],
        next: json['next'] is String && (json['next'] as String).isNotEmpty
            ? json['next'] as String
            : null,
      );

  /// Up to 50 files, newest first.
  final List<SharedFile> files;

  /// Give it to [JustCloudSharedFiles.list] as `cursor` for the next page;
  /// null on the last.
  final String? next;
}

/// Files players share with every player of the game: levels they made,
/// replays, pictures. Each is listed newest first with its name, its
/// description and its owner's display name; any player can download it.
///
/// ```dart
/// final shared = JustCloudSharedFiles(players);
/// await shared.upload('Canyon run', levelBytes, type: 'application/json');
/// final page = await shared.list();
/// final level = await shared.download(page.files.first.id);
/// ```
///
/// A shared file counts against its owner's quota and 1,000 files, with
/// their private files ([JustCloudPlayerFiles]). Players can [report] a file, once each;
/// at 5 reports it's hidden until the game's developer looks at it in the
/// dashboard, where they can also hide, show and delete files. Hidden files
/// are listed only to their owner, marked [SharedFile.isHidden].
///
/// It needs the game's Storage, with shared files on, and Player accounts.
/// Calls throw [DataException]: 400 for a name, description, type or file
/// the server won't take (checked before calling), 403 when Storage or
/// shared files are off (or deleting someone else's file), 404 for no such
/// file, 413 for a file over the quota or the 1,000 files, and 507 when the
/// project's players' files together have reached 20 GB.
class JustCloudSharedFiles {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudSharedFiles(
    JustCloudAuthProvider auth, {
    String? apiUrl,
    http.Client? client,
  }) : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudSharedFiles.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The longest name, in characters.
  static const maxNameLength = 100;

  /// The longest description, in characters.
  static const maxDescriptionLength = 500;

  /// The biggest file a player can share: the biggest quota.
  static const maxFileBytes = maxPlayerFileBytes;

  /// Control characters, as the server refuses them in names and
  /// descriptions: all but the line break `\n`, which only a description
  /// may have.
  static final _control = RegExp(r'[\u0000-\u0009\u000B-\u001F\u007F]');

  /// A page of up to 50 files, newest first: the game's visible files and
  /// the player's own hidden ones, or with [mine] only the player's own
  /// (hidden ones too). The player's own files come with their
  /// [SharedFile.state] and reports. Give the last page's
  /// [SharedFilesPage.next] as [cursor] for the next; it's null on the last
  /// page.
  Future<SharedFilesPage> list({bool mine = false, String? cursor}) async =>
      SharedFilesPage.fromJson(
        await _api.call(
          'GET',
          'shared',
          query: {'cursor': ?cursor, if (mine) 'mine': 'true'},
        ),
      );

  /// Shares [bytes] as [name] (1 to 100 characters, on one line), with an
  /// optional [description] (up to 500, which may break lines with `\n`);
  /// both are trimmed, and neither may hold other control characters (tabs
  /// and `\r` included). Lengths count characters (code points), as the
  /// server does. [type] is its content
  /// type; by default, one [name]'s extension suggests, or
  /// `application/octet-stream`. Images (`image/png`, `image/jpeg`,
  /// `image/gif`, `image/webp`) get a preview in the dashboard.
  ///
  /// As with private files, the data API signs an upload, the bytes go
  /// straight to the file storage, then the data API commits them. None of
  /// these is retried by itself; a [DataException] says why one failed:
  /// - 429 "Too many uploads from this player: wait an hour and try again."
  ///   A player can start about 60 uploads an hour, private and shared
  ///   together.
  /// - 409 "The upload changed while it was being committed: commit it
  ///   again." Upload it again.
  /// - 409 "That upload was committed already: upload the file again."
  Future<SharedFile> upload(
    String name,
    List<int> bytes, {
    String? type,
    String? description,
  }) async {
    final shownAs = name.trim();
    final about = description?.trim() ?? '';
    if (shownAs.isEmpty ||
        shownAs.runes.length > maxNameLength ||
        _control.hasMatch(shownAs) ||
        shownAs.contains('\n')) {
      throw const DataException(400, [
        'A shared file’s name is 1 to $maxNameLength characters, on one '
            'line, with no tabs or other control characters.',
      ]);
    }
    if (about.runes.length > maxDescriptionLength || _control.hasMatch(about)) {
      throw const DataException(400, [
        'A shared file’s description is at most $maxDescriptionLength '
            'characters, with lines broken by "\\n" and no tabs, "\\r" or '
            'other control characters.',
      ]);
    }
    checkSize(bytes.length);
    final contentType = checkType(type ?? typeOf(shownAs));
    final signed = await _api.call(
      'POST',
      'uploads',
      body: {'kind': 'shared', 'size': bytes.length, 'type': contentType},
    );
    final upload = await uploadSigned(_api, signed, bytes, contentType);
    final json = await _api.call(
      'POST',
      'shared',
      body: {
        'upload': upload,
        'name': shownAs,
        if (about.isNotEmpty) 'description': about,
      },
    );
    return SharedFile.fromJson(objectOf(json, 'file'));
  }

  /// The bytes of the file [id], from a download the data API signs for
  /// 10 minutes. A hidden file is a 404, unless it's the player's. Any
  /// player can share a file as big as their quota: with [maxBytes], a
  /// bigger file is refused (413) without downloading it. Check
  /// [SharedFile.size] first to tell the player.
  Future<Uint8List> download(String id, {int? maxBytes}) async =>
      downloadSigned(
        _api,
        await _api.call('GET', 'shared/${_id(id)}'),
        maxBytes: maxBytes,
      );

  /// Deletes the player's file [id]. Only its owner can.
  Future<void> delete(String id) async {
    await _api.call('DELETE', 'shared/${_id(id)}');
  }

  /// Reports the file [id] to the game's developer, for [reason]. A player
  /// reports a file once; reporting it again does nothing.
  Future<void> report(String id, ReportReason reason) async {
    await _api.call(
      'POST',
      'shared/${_id(id)}/reports',
      body: {'reason': reason.name},
    );
  }

  /// Lets go of the HTTP client it made.
  void dispose() => _api.close();

  static String _id(String id) {
    if (id.isEmpty) {
      throw const DataException(400, ['A shared file’s ID is missing.']);
    }
    return Uri.encodeComponent(id);
  }
}

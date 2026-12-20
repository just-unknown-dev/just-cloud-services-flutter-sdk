/// The signed-in player's private files (docs/design/storage-analytics.md,
/// "Private player files").
library;

import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth_provider.dart';
import 'storage.dart';

/// One of the player's files.
class PlayerFile {
  /// A file with these details.
  const PlayerFile({
    required this.path,
    required this.size,
    required this.type,
    this.updated,
  });

  /// [json] as the data API sends it: `{path, size, type, updated}`.
  factory PlayerFile.fromJson(Map<String, Object?> json) => PlayerFile(
    path: stringOf(json, 'path'),
    size: intOf(json, 'size'),
    type: stringOf(json, 'type', 'application/octet-stream'),
    updated: timeOf(json, 'updated'),
  );

  /// Its path, like `saves/slot1.bin`.
  final String path;

  /// Its size in bytes.
  final int size;

  /// Its content type, as it was uploaded with.
  final String type;

  /// When it was last uploaded.
  final DateTime? updated;
}

/// How much of the player's quota their files use.
class FilesUsage {
  /// Usage of [bytes] out of [quotaBytes], over [files] files.
  const FilesUsage({
    required this.bytes,
    required this.quotaBytes,
    required this.files,
  });

  /// [json] as `GET files` answers: `{files, bytes, quotaBytes}`.
  factory FilesUsage.fromJson(Map<String, Object?> json) => FilesUsage(
    bytes: intOf(json, 'bytes'),
    quotaBytes: intOf(json, 'quotaBytes'),
    files: listOf(json, 'files').length,
  );

  /// The bytes the player's files use: their private files and the files
  /// they've shared.
  final int bytes;

  /// The player's quota, which the game's developer sets (1 to 100 MB).
  final int quotaBytes;

  /// How many private files they have. The most a player has is 1,000,
  /// the files they've shared included.
  final int files;

  /// The bytes left: the biggest file they can upload now (more if it
  /// replaces one).
  int get left => quotaBytes > bytes ? quotaBytes - bytes : 0;
}

/// The signed-in player's private files: saves, replays, screenshots, or
/// anything else a game keeps for a player across devices. Only the player
/// can read them; the game's developer can't browse them.
///
/// ```dart
/// final files = JustCloudPlayerFiles(players);
/// await files.upload('saves/slot1.bin', bytes);
/// final save = await files.download('saves/slot1.bin');
/// ```
///
/// Paths are 1 to 200 characters of letters, digits, `.`, `_`, `-` and
/// `/`, in parts separated by `/` that aren't empty and don't start with
/// `.`. Each player has a quota the game's developer sets, from 1 to
/// 100 MB (10 MB unless they change it), and up to 1,000 files, both
/// shared with the files they share ([JustCloudSharedFiles]). Uploading to
/// a path that has a file replaces it.
///
/// It needs the game's Storage, with player files on, and Player accounts.
/// Calls throw [DataException]: 400 for a path, type or file the server
/// won't take (checked before calling), 403 when Storage or player files
/// are off, 404 for no such file, 413 for a file over the quota or the
/// 1,000 files, and 507 when the project's players' files together have
/// reached 20 GB (the developer lowers the quota, or deletes some).
class JustCloudPlayerFiles {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudPlayerFiles(
    JustCloudAuthProvider auth, {
    String? apiUrl,
    http.Client? client,
  }) : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudPlayerFiles.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The biggest file a player can have: the biggest quota.
  static const maxFileBytes = maxPlayerFileBytes;

  /// The player's files.
  Future<List<PlayerFile>> list() async => [
    for (final file in listOf(await _api.call('GET', 'files'), 'files'))
      PlayerFile.fromJson(file),
  ];

  /// How much of their quota the player's files use.
  Future<FilesUsage> usage() async =>
      FilesUsage.fromJson(await _api.call('GET', 'files'));

  /// Uploads [bytes] as [path], replacing any file there. [type] is its
  /// content type; by default, one its extension suggests (`.png`, `.jpg`,
  /// `.gif`, `.webp`, `.json`, `.txt`), or `application/octet-stream`.
  ///
  /// It's three steps: the data API signs an upload, the bytes go straight
  /// to the file storage, and the data API then commits them. Until the
  /// commit, the old file (if any) is what the player has.
  ///
  /// None of these is retried by itself; a [DataException] says why one
  /// failed:
  /// - 429 "Too many uploads from this player: wait an hour and try again."
  ///   A player can start about 60 uploads an hour.
  /// - 409 "The upload changed while it was being committed: commit it
  ///   again." Something changed the file meanwhile: upload it again.
  /// - 409 "That upload was committed already: upload the file again."
  Future<PlayerFile> upload(
    String path,
    List<int> bytes, {
    String? type,
  }) async {
    checkPath(path);
    checkSize(bytes.length);
    final contentType = checkType(type ?? typeOf(path));
    final signed = await _api.call(
      'POST',
      'uploads',
      body: {
        'kind': 'file',
        'path': path,
        'size': bytes.length,
        'type': contentType,
      },
    );
    final upload = await uploadSigned(_api, signed, bytes, contentType);
    final json = await _api.call(
      'PUT',
      'files/$path',
      body: {'upload': upload},
    );
    return PlayerFile.fromJson(objectOf(json, 'file'));
  }

  /// [path]'s bytes, from a download the data API signs for 10 minutes.
  /// With [maxBytes], a bigger file is refused (413) without downloading
  /// it.
  Future<Uint8List> download(String path, {int? maxBytes}) async {
    checkPath(path);
    return downloadSigned(
      _api,
      await _api.call('GET', 'files/$path'),
      maxBytes: maxBytes,
    );
  }

  /// Deletes [path].
  Future<void> delete(String path) async {
    checkPath(path);
    await _api.call('DELETE', 'files/$path');
  }

  /// Lets go of the HTTP client it made.
  void dispose() => _api.close();
}

/// What the storage clients share (docs/design/storage-analytics.md,
/// "Storage"): the server's rules for paths, types and sizes, checked
/// before calling, and moving bytes to and from the storage bucket with the
/// addresses the data API signs.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'address.dart';
import 'data_api.dart';

const _mb = 1024 * 1024;

/// The longest file path, in characters.
const maxPathLength = 200;

/// The largest file a player can upload: the largest quota a project can
/// give its players (a file can use the whole quota).
const maxPlayerFileBytes = 100 * _mb;

/// The largest game file.
const maxGameFileBytes = 100 * _mb;

/// The longest part of a content type on either side of its `/`, in
/// characters.
const maxTypePartLength = 64;

/// Segments of `A-Z a-z 0-9 . _ -`, separated by `/`, none empty and none
/// starting with `.` (so none is `.` or `..`).
final _path = RegExp(
  r'^[A-Za-z0-9_-][A-Za-z0-9._-]*(/[A-Za-z0-9_-][A-Za-z0-9._-]*)*$',
);

/// A media type, like `image/png`, without parameters, lowercase: up to 64
/// characters on each side of the `/`.
final _type = RegExp(
  r'^[a-z0-9][a-z0-9!#$&^_.+-]{0,63}/[a-z0-9][a-z0-9!#$&^_.+-]{0,63}$',
);

/// [path], if it's a file path the server takes; a [DataException] (400)
/// otherwise.
String checkPath(String path) {
  if (path.length > maxPathLength) {
    throw const DataException(400, [
      'A file path is at most $maxPathLength characters.',
    ]);
  }
  if (!_path.hasMatch(path)) {
    throw DataException(400, [
      '"$path" isn’t a file path: letters, digits, ".", "_" and "-", in '
          'parts separated by "/", none empty or starting with ".".',
    ]);
  }
  return path;
}

/// [type] as the server keeps it (trimmed and lowercase), if it's a content
/// type like `image/png`; a [DataException] (400) otherwise.
String checkType(String type) {
  final kept = type.trim().toLowerCase();
  if (!_type.hasMatch(kept)) {
    throw DataException(400, [
      '"$type" isn’t a content type: one like "image/png", without '
          'parameters, up to $maxTypePartLength characters on each side of '
          'the "/".',
    ]);
  }
  return kept;
}

/// Refuses [size] bytes unless it's 1 byte to [max]: 400 for an empty
/// file, 413 for one too big.
void checkSize(int size, {int max = maxPlayerFileBytes}) {
  if (size < 1) {
    throw const DataException(400, ['A file has at least 1 byte.']);
  }
  if (size > max) {
    throw DataException(413, [
      'A file is at most ${max ~/ _mb} MB; this one is '
          '${(size / _mb).toStringAsFixed(1)} MB.',
    ]);
  }
}

const _types = {
  'bin': 'application/octet-stream',
  'gif': 'image/gif',
  'jpeg': 'image/jpeg',
  'jpg': 'image/jpeg',
  'json': 'application/json',
  'png': 'image/png',
  'txt': 'text/plain',
  'webp': 'image/webp',
};

/// The content type [name]'s extension suggests, or
/// `application/octet-stream`.
String typeOf(String name) {
  final dot = name.lastIndexOf('.');
  final extension = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return _types[extension] ?? 'application/octet-stream';
}

/// How long moving [bytes] may take: half a minute, and a second for each
/// 64 KB.
Duration transferTime(int bytes) =>
    Duration(seconds: 30 + bytes ~/ (64 * 1024));

/// Sends [bytes] with the POST the data API signed ([signed] is its
/// `{upload, url, fields, expires}`): the signed fields in the order given,
/// then `Content-Type` if they haven't it, then the file, last, as the
/// storage requires. The upload's ID, to commit it with.
Future<String> uploadSigned(
  DataApi api,
  Map<String, Object?> signed,
  List<int> bytes,
  String type,
) async {
  final upload = stringOf(signed, 'upload');
  final url = Uri.tryParse(stringOf(signed, 'url'));
  final fields = signed['fields'];
  if (upload.isEmpty || url == null || !isSafeAddress(url) || fields is! Map) {
    throw const DataException(null, [
      'The server sent back an upload this game can’t read.',
    ]);
  }
  final form = <String, String>{
    for (final MapEntry(:key, :value) in fields.entries) '$key': '$value',
  };
  if (!form.keys.any((name) => name.toLowerCase() == 'content-type')) {
    form['Content-Type'] = type;
  }
  final response = await api.send(
    () => http.MultipartRequest('POST', url)
      ..fields.addAll(form)
      ..files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: 'file'),
      ),
    timeout: transferTime(bytes.length),
  );
  if (response.statusCode >= 200 && response.statusCode < 300) return upload;
  throw _refused(response, upload: true);
}

/// The bytes at the signed GET in [answer] (`{file, url}`), read as they
/// arrive, and never more than the file's listed size: a stored file is
/// never rewritten (a new version is a new one), so a longer answer isn't
/// the file, and is refused (413) before it's kept whole. Without a listed
/// size, up to [largest]. With [maxBytes], a file listed bigger is refused
/// (413) without downloading it, and the download stops there too.
Future<Uint8List> downloadSigned(
  DataApi api,
  Map<String, Object?> answer, {
  int? maxBytes,
  int largest = maxPlayerFileBytes,
}) async {
  final url = Uri.tryParse(stringOf(answer, 'url'));
  if (url == null || !isSafeAddress(url)) {
    throw const DataException(null, [
      'The server sent back a download this game can’t read.',
    ]);
  }
  final listed = intOf(objectOf(answer, 'file'), 'size');
  if (maxBytes != null && listed > maxBytes) throw tooBig(maxBytes);
  final size = listed > 0 ? listed : largest;
  final limit = maxBytes == null ? size : min(size, maxBytes);
  final response = await api.send(
    () => http.Request('GET', url),
    timeout: transferTime(size),
    maxBytes: limit,
    tooLong: () => limit == maxBytes
        ? tooBig(limit)
        : const DataException(413, [
            'The file is bigger than its listing says: download it again.',
          ]),
  );
  if (response.statusCode == 200) return response.bodyBytes;
  throw _refused(response, upload: false);
}

/// The storage bucket's refusal, from its XML `<Code>`.
DataException _refused(http.Response response, {required bool upload}) {
  final code = RegExp(
    '<Code>([^<]*)</Code>',
  ).firstMatch(response.body)?.group(1);
  final status = response.statusCode;
  return switch (code) {
    'EntityTooLarge' => const DataException(413, [
      'The file is bigger than its upload allowed.',
    ]),
    'EntityTooSmall' => const DataException(400, ['The file is empty.']),
    'AccessDenied' ||
    'ExpiredToken' when upload => DataException(status, const [
      'The upload’s signature ran out or didn’t match: upload the file again.',
    ]),
    'AccessDenied' || 'ExpiredToken' => DataException(status, const [
      'The download’s signature ran out: download the file again.',
    ]),
    'NoSuchKey' => const DataException(404, ['The file isn’t there any more.']),
    _ => DataException(status, [
      'The file storage said $status${code == null ? '' : ' ($code)'}. '
          'Try again.',
    ]),
  };
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// One part of a multipart form, as the storage bucket reads it.
typedef FormPart = ({String name, String? filename, Uint8List bytes});

/// The storage bucket in memory, as S3 answers the data API's signed POSTs
/// (multipart forms, the file last) and signed GETs. Signatures are the
/// word `signed`.
class FakeStorage {
  static const host = 'storage.example';

  /// Key -> bytes and content type.
  final objects = <String, ({Uint8List bytes, String type})>{};

  /// Key -> the most bytes and the content type its signed POST allows.
  final policies = <String, ({int size, String type})>{};

  /// Each POST's form, part by part in order: (name, value), a file's value
  /// as `<n bytes>`.
  final forms = <List<(String, String)>>[];

  /// "METHOD path", call by call.
  final calls = <String>[];

  /// Each call's headers, in the order of [calls].
  final headers = <Map<String, String>>[];

  /// The next calls are answered with these (status, S3 error code), in
  /// turn.
  final failNext = <(int, String)>[];

  Future<http.Response> answer(http.Request req) async {
    calls.add('${req.method} ${req.url.path}');
    headers.add(Map.of(req.headers));
    if (failNext.isNotEmpty) {
      final (status, code) = failNext.removeAt(0);
      return _error(status, code);
    }
    if (req.method == 'POST' && req.url.path == '/') return _post(req);
    if (req.method == 'GET') {
      if (req.url.queryParameters['X-Amz-Signature'] != 'signed') {
        return _error(403, 'AccessDenied');
      }
      final object = objects[req.url.path.substring(1)];
      if (object == null) return _error(404, 'NoSuchKey');
      return http.Response.bytes(
        object.bytes,
        200,
        headers: {'content-type': object.type},
      );
    }
    return _error(405, 'MethodNotAllowed');
  }

  http.Response _post(http.Request req) {
    final parts = parseForm(req);
    forms.add([
      for (final p in parts)
        (
          p.name,
          p.filename != null
              ? '<${p.bytes.length} bytes>'
              : utf8.decode(p.bytes),
        ),
    ]);
    // S3 reads fields up to the file, and nothing after it.
    if (parts.isEmpty || parts.last.name != 'file') {
      return _error(400, 'InvalidArgument');
    }
    final fields = {
      for (final p in parts.take(parts.length - 1))
        p.name.toLowerCase(): utf8.decode(p.bytes),
    };
    final key = fields['key'];
    final policy = policies[key];
    if (key == null ||
        policy == null ||
        fields['x-amz-signature'] != 'signed' ||
        fields['content-type'] != policy.type) {
      return _error(403, 'AccessDenied');
    }
    final file = parts.last.bytes;
    if (file.isEmpty) return _error(400, 'EntityTooSmall');
    if (file.length > policy.size) return _error(400, 'EntityTooLarge');
    objects[key] = (bytes: file, type: policy.type);
    return http.Response('', 204);
  }

  static http.Response _error(int status, String code) => http.Response(
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<Error><Code>$code</Code><Message>For the test.</Message></Error>',
    status,
    headers: {'content-type': 'application/xml'},
  );
}

/// [req]'s multipart form, part by part.
List<FormPart> parseForm(http.Request req) {
  final boundary = RegExp(
    r'boundary=(.+)$',
  ).firstMatch(req.headers['content-type']!)!.group(1)!;
  // Latin-1 keeps each byte as one character, so a file's bytes survive.
  final text = latin1.decode(req.bodyBytes);
  return [
    for (final chunk in text.split('--$boundary').skip(1))
      if (!chunk.startsWith('--')) _part(chunk),
  ];
}

FormPart _part(String chunk) {
  // "\r\n{headers}\r\n\r\n{body}\r\n"
  final split = chunk.indexOf('\r\n\r\n');
  final headers = chunk.substring(2, split);
  final body = chunk.substring(split + 4, chunk.length - 2);
  return (
    name: RegExp(r'; name="([^"]*)"').firstMatch(headers)!.group(1)!,
    filename: RegExp(r'; filename="([^"]*)"').firstMatch(headers)?.group(1),
    bytes: Uint8List.fromList(latin1.encode(body)),
  );
}

/// A game's host on Play, as CloudFront serves its game files:
/// `/files.json` and `/files/{path}`.
class FakeCdn {
  FakeCdn({this.game = 'dustline'});

  final String game;

  /// Path -> bytes, type and etag.
  final files = <String, ({Uint8List bytes, String type, String etag})>{};

  /// Off: 404 for everything, as the play router answers for a game
  /// without Storage.
  var storageOn = true;

  /// Whether a file's answer has its `ETag`.
  var etagHeader = true;

  /// While set, `/files.json` answers this status (a busy host, say).
  int? listStatus;

  /// While set, nothing can be reached: every request throws.
  var offline = false;

  /// Path -> what `/files/{path}` serves instead of the file: a copy still
  /// cached from before the file changed.
  final stale = <String, ({Uint8List bytes, String type, String etag})>{};

  /// "GET path", call by call.
  final calls = <String>[];

  /// Each call's headers, in the order of [calls].
  final headers = <Map<String, String>>[];
  var _next = 0;

  late final client = MockClient(_answer);

  String get host => '$game.play.justunknown.com';

  /// Uploads [bytes] as [path], with a new etag, or [etag].
  void put(
    String path,
    List<int> bytes, {
    String type = 'text/plain',
    String? etag,
  }) => files[path] = (
    bytes: Uint8List.fromList(bytes),
    type: type,
    etag: etag ?? 'etag${_next++}',
  );

  /// "{etag}/{path}" -> what Play's edge keeps a day for that version's
  /// address: the file as it was when that address was first asked.
  final versions = <String, ({Uint8List bytes, String type, String etag})>{};

  Future<http.Response> _answer(http.Request req) async {
    calls.add('${req.method} ${req.url.path}');
    headers.add(Map.of(req.headers));
    if (offline) throw http.ClientException('offline');
    if (req.url.host != host || !storageOn || req.url.scheme != 'https') {
      return http.Response('Not found', 404);
    }
    if (req.url.path == '/files.json') {
      if (listStatus case final status?) return http.Response('Busy', status);
      return http.Response(
        jsonEncode({
          'files': [
            for (final MapEntry(:key, :value) in files.entries)
              {
                'path': key,
                'size': value.bytes.length,
                'type': value.type,
                'etag': value.etag,
                'updated': '2026-12-15T10:00:00.000Z',
              },
          ],
          'updated': '2026-12-15T10:00:00.000Z',
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    // A version's address, as edge/play-router.js routes it: the file as it
    // is now, kept a day under the etag asked for, whatever it holds.
    final version = RegExp(
      r'^/files/_v/([^/]+)/(.+)$',
    ).firstMatch(req.url.path);
    if (version != null) {
      final key = '${version[1]}/${version[2]}';
      final file = versions[key] ??=
          (stale[version[2]] ?? files[version[2]]) ??
          (bytes: Uint8List(0), type: '', etag: '');
      if (file.etag.isEmpty) return http.Response('Forbidden', 403);
      return http.Response.bytes(
        file.bytes,
        200,
        headers: {
          'content-type': file.type,
          if (etagHeader) 'etag': '"${file.etag}"',
        },
      );
    }
    if (req.url.path.startsWith('/files/')) {
      final path = req.url.path.substring('/files/'.length);
      final file = stale[path] ?? files[path];
      // The bucket says 403 for a key it hasn't got.
      if (file == null) return http.Response('Forbidden', 403);
      return http.Response.bytes(
        file.bytes,
        200,
        headers: {
          'content-type': file.type,
          if (etagHeader) 'etag': '"${file.etag}"',
        },
      );
    }
    return http.Response('Not found', 404);
  }
}

// Web and WASM builds must never reach `dart:io`: pub.dev scores a package
// that does as not WASM-compatible. The libraries that need it sit behind
// conditional imports (`app_info_io.dart`, `session_folder_io.dart`); this
// follows the library's imports as a WASM build resolves them.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _package = 'package:just_cloud_services_flutter_sdk/';

/// What a WASM build has: `dart:js_interop`, but neither `dart:io` nor
/// `dart:html`.
const _wasm = {'dart.library.js_interop'};

/// What a phone or desktop build has.
const _native = {'dart.library.io', 'dart.library.ffi'};

const _webUnsafe = [
  'dart:io',
  'dart:ffi',
  'dart:html',
  'package:package_info_plus/',
];

final _directive = RegExp(
  r'^\s*(?:import|export)\s[^;]*;',
  multiLine: true,
  dotAll: true,
);
final _quoted = RegExp(r"'([^']+)'");
final _condition = RegExp(r"if\s*\(\s*([\w.]+)\s*\)\s*'([^']+)'");

/// The URIs [source]'s imports and exports resolve to with [libraries].
List<String> _uris(String source, Set<String> libraries) => [
  for (final match in _directive.allMatches(source))
    if (_quoted.firstMatch(match[0]!) case final first?)
      _condition
              .allMatches(match[0]!)
              .where((c) => libraries.contains(c[1]))
              .map((c) => c[2]!)
              .firstOrNull ??
          first[1]!,
];

/// The library's own files (under `lib/`) a build with [libraries] reaches
/// from the main library, each with the URIs it imports.
Map<String, List<String>> _reached(Set<String> libraries) {
  final reached = <String, List<String>>{};
  final queue = ['lib/just_cloud_services_flutter_sdk.dart'];
  while (queue.isNotEmpty) {
    final path = queue.removeLast();
    if (reached.containsKey(path)) continue;
    final uris = _uris(File(path).readAsStringSync(), libraries);
    reached[path] = uris;
    for (final uri in uris) {
      if (uri.startsWith(_package)) {
        queue.add('lib/${uri.substring(_package.length)}');
      } else if (!uri.contains(':')) {
        queue.add(File(path).parent.uri.resolve(uri).path);
      }
    }
  }
  return reached;
}

void main() {
  test('web and WASM builds never reach dart:io or package_info_plus', () {
    final reached = _reached(_wasm);
    expect(reached.keys, contains('lib/src/app_identity.dart'));
    expect(reached.keys, contains('lib/src/app_info_web.dart'));
    expect(reached.keys, contains('lib/src/session_folder_web.dart'));
    final unsafe = [
      for (final MapEntry(key: path, value: uris) in reached.entries)
        for (final uri in uris)
          if (_webUnsafe.any(uri.startsWith)) '$path imports $uri',
    ];
    expect(unsafe, isEmpty);
  });

  test('phone and desktop builds read the app with package_info_plus', () {
    final reached = _reached(_native);
    expect(reached.keys, contains('lib/src/app_info_io.dart'));
    expect(reached.keys, contains('lib/src/session_folder_io.dart'));
    expect(reached.keys, isNot(contains('lib/src/app_info_web.dart')));
    expect(
      reached['lib/src/app_info_io.dart'],
      contains('package:package_info_plus/package_info_plus.dart'),
    );
  });
}

/// `dart run just_cloud_services_flutter_sdk:configure`: turns a project's
/// `just_cloud_services.json` into `lib/just_cloud_options.dart`, as
/// `flutterfire configure` writes `firebase_options.dart`
/// (docs/design/apps-app-check.md, "The SDK"). Pure Dart, with no Flutter:
/// `dart run` runs it outside the game.
library;

import 'dart:convert';
import 'dart:io';

import 'config_file.dart';

/// How to run it, as `--help` says.
const configureUsage =
    '''
Writes the game's Just Cloud Services options, from the project's config.

Download just_cloud_services.json from the project's settings in the
dashboard, into the game's folder. Then, in that folder:

  dart run just_cloud_services_flutter_sdk:configure

and, as the game starts:

  import 'just_cloud_options.dart';
  JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);

Options:
  --config <path>      The config to read (default: ${ConfigFile.fileName})
  --out <path>         The Dart file to write (default: $defaultOut)
  --android <appId>    The app to build for Android, when the project has
                       several (and --ios, --macos, --web, --windows and
                       --linux, likewise)
  -h, --help           This help
''';

/// Where it writes, unless told.
const defaultOut = 'lib/just_cloud_options.dart';

/// The command itself, sent to run in [directory] (the current one unless
/// given), saying what it did on [out] and what went wrong on [err]. The
/// exit code: 0 done, 64 a problem with [args], 65 with the config, 66 no
/// config, 74 the file couldn't be written.
int configure(
  List<String> args, {
  String? directory,
  StringSink? out,
  StringSink? err,
}) {
  final say = out ?? stdout;
  final complain = err ?? stderr;
  try {
    final options = ConfigureOptions.parse(args);
    if (options.help) {
      say.write(configureUsage);
      return 0;
    }
    final base = Directory(directory ?? Directory.current.path);
    final configFile = File(_resolve(base, options.config));
    if (!configFile.existsSync()) {
      throw ConfigureException(
        66,
        'There\'s no ${options.config} here (${configFile.path}). Download '
        'it from the project\'s settings in the dashboard into the game\'s '
        'folder, or give its path with --config.',
      );
    }
    final Object? json;
    try {
      json = jsonDecode(configFile.readAsStringSync());
    } on FormatException catch (e) {
      throw ConfigureException(
        65,
        '${options.config} isn\'t JSON (${e.message}'
        '${e.offset == null ? '' : ', at character ${e.offset}'}). Download '
        'it again from the project\'s settings in the dashboard.',
      );
    } on FileSystemException catch (e) {
      throw ConfigureException(
        66,
        'Couldn\'t read ${options.config}: '
        '${e.osError?.message ?? e.message}',
      );
    }
    final ConfigFile file;
    try {
      file = ConfigFile.fromJson(json);
    } on FormatException catch (e) {
      throw ConfigureException(
        65,
        '${options.config} can\'t be used. ${e.message}',
      );
    }
    final picks = pickApps(file, options.apps);
    final source = generateOptions(
      file,
      picks,
      configName: _baseName(options.config),
      args: options.args,
    );
    final outFile = File(_resolve(base, options.out));
    try {
      outFile.parent.createSync(recursive: true);
      outFile.writeAsStringSync(source);
    } on FileSystemException catch (e) {
      throw ConfigureException(
        74,
        'Couldn\'t write ${options.out}: ${e.osError?.message ?? e.message}',
      );
    }
    say.write(_summary(file, picks, options.out));
    return 0;
  } on ConfigureException catch (e) {
    complain.writeln(e.message);
    if (e.exitCode == 64) {
      complain.writeln('Run with --help to see its options.');
    }
    return e.exitCode;
  }
}

/// Why the command stopped, and its exit code.
class ConfigureException implements Exception {
  const ConfigureException(this.exitCode, this.message);

  final int exitCode;
  final String message;

  @override
  String toString() => message;
}

/// The command's arguments.
class ConfigureOptions {
  const ConfigureOptions({
    this.config = ConfigFile.fileName,
    this.out = defaultOut,
    this.apps = const {},
    this.help = false,
  });

  /// Reads [args]: `--config`, `--out`, a platform's `--android` (and the
  /// others) with an app ID, each as `--name value` or `--name=value`, and
  /// `--help`. Throws a [ConfigureException] (64) for anything else.
  factory ConfigureOptions.parse(List<String> args) {
    String? config;
    String? out;
    final apps = <JustCloudPlatform, String>{};
    var help = false;
    for (var i = 0; i < args.length; i++) {
      final arg = args[i];
      if (arg == '-h' || arg == '--help') {
        help = true;
        continue;
      }
      if (!arg.startsWith('--')) {
        throw ConfigureException(64, 'What is "$arg"? It takes only options.');
      }
      final equals = arg.indexOf('=');
      final name = arg.substring(2, equals < 0 ? null : equals);
      final String value;
      if (equals >= 0) {
        value = arg.substring(equals + 1);
      } else if (i + 1 < args.length && !args[i + 1].startsWith('--')) {
        value = args[++i];
      } else {
        throw ConfigureException(64, '--$name needs a value.');
      }
      if (value.trim().isEmpty) {
        throw ConfigureException(64, '--$name needs a value.');
      }
      final platform = JustCloudPlatform.tryParse(name);
      if (name == 'config') {
        if (config != null) {
          throw ConfigureException(64, '--$name is given twice.');
        }
        config = value;
      } else if (name == 'out') {
        if (out != null) {
          throw ConfigureException(64, '--$name is given twice.');
        }
        out = value;
      } else if (platform != null) {
        if (apps.containsKey(platform)) {
          throw ConfigureException(64, '--$name is given twice.');
        }
        apps[platform] = value.trim();
      } else {
        throw ConfigureException(64, 'There\'s no option --$name.');
      }
    }
    return ConfigureOptions(
      config: config ?? ConfigFile.fileName,
      out: out ?? defaultOut,
      apps: apps,
      help: help,
    );
  }

  /// The config's path.
  final String config;

  /// The Dart file's path.
  final String out;

  /// The app ID chosen for each platform with its option.
  final Map<JustCloudPlatform, String> apps;

  final bool help;

  /// The arguments that run it again as it ran: the options given, but
  /// for their defaults.
  List<String> get args => [
    if (config != ConfigFile.fileName) ...['--config', config],
    if (out != defaultOut) ...['--out', out],
    for (final platform in JustCloudPlatform.values)
      if (apps[platform] case final appId?) ...['--${platform.name}', appId],
  ];
}

/// Each platform's app in [file]: the one [chosen] names, or the only one.
/// Throws a [ConfigureException]: 64 when a platform has several and
/// [chosen] doesn't say which, or names an app that isn't the platform's;
/// 65 when the project has no apps.
Map<JustCloudPlatform, ConfigApp> pickApps(
  ConfigFile file,
  Map<JustCloudPlatform, String> chosen,
) {
  if (file.apps.isEmpty) {
    throw ConfigureException(
      65,
      '${file.game} has no apps yet. Add the game\'s apps (its Android '
      'package, iOS bundle or web addresses) in the project\'s settings in '
      'the dashboard, then download the config again.',
    );
  }
  final picks = <JustCloudPlatform, ConfigApp>{};
  final problems = <String>[];
  for (final platform in JustCloudPlatform.values) {
    final apps = file.appsFor(platform);
    final flag = '--${platform.name}';
    switch (chosen[platform]) {
      case final appId?:
        final app = file.app(appId);
        if (app != null && app.platform == platform) {
          picks[platform] = app;
        } else {
          problems.add(
            app != null
                ? '$flag takes an app for ${platform.name}, and $appId is '
                      'for ${app.platform.name}.'
                : apps.isEmpty
                ? '$flag $appId: ${file.game} has no ${platform.name} app.'
                : '$flag $appId isn\'t one of ${file.game}\'s '
                      '${platform.name} apps:\n${_listed(apps)}',
          );
        }
      case null when apps.length == 1:
        picks[platform] = apps.single;
      case null when apps.length > 1:
        problems.add(
          '${file.game} has ${apps.length} ${platform.name} apps. Choose '
          'the one this game is with $flag <appId>:\n${_listed(apps)}',
        );
      case null:
      // No app for the platform: the generated file throws there.
    }
  }
  if (problems.isNotEmpty) {
    throw ConfigureException(64, problems.join('\n'));
  }
  return picks;
}

/// The Dart source of `just_cloud_options.dart`: [picks] as
/// `DefaultJustCloudOptions`, read from [configName] by the command with
/// [args].
String generateOptions(
  ConfigFile file,
  Map<JustCloudPlatform, ConfigApp> picks, {
  String configName = ConfigFile.fileName,
  List<String> args = const [],
}) {
  final command = [
    'dart run just_cloud_services_flutter_sdk:configure',
    for (final arg in args.map(_comment)) arg.contains(' ') ? '"$arg"' : arg,
  ].join(' ');
  final game = file.game;
  final config = _comment(configName);
  const native = {
    JustCloudPlatform.android: 'android',
    JustCloudPlatform.ios: 'iOS',
    JustCloudPlatform.macos: 'macOS',
    JustCloudPlatform.windows: 'windows',
    JustCloudPlatform.linux: 'linux',
  };
  final cases = [
    for (final MapEntry(key: platform, value: name) in native.entries)
      if (picks.containsKey(platform)) (platform, name),
  ];
  final foundation = [
    'show ${cases.isEmpty ? '' : 'TargetPlatform, '}defaultTargetPlatform,',
    'kIsWeb;',
  ].join(' ');
  final b = StringBuffer()
    ..writeln('// Written from $config by:')
    ..writeln('//   $command')
    ..writeln('// Don\'t change it here: download the config again from the')
    ..writeln('// dashboard, and run the command again.')
    ..writeln('// ignore_for_file: type=lint')
    ..writeln()
    ..writeln(_wrapped("import 'package:flutter/foundation.dart'", foundation))
    ..writeln(
      "import 'package:just_cloud_services_flutter_sdk/"
      "just_cloud_services_flutter_sdk.dart';",
    )
    ..writeln()
    ..writeln('/// Just Cloud Services\' options for $game: one app for each')
    ..writeln('/// platform the game is built for. As the game starts:')
    ..writeln('///')
    ..writeln('/// ```dart')
    ..writeln(
      '/// JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);',
    )
    ..writeln('/// ```')
    ..writeln('///')
    ..writeln('/// Nothing here is secret: the API keys ship in the game, and')
    ..writeln('/// only say which of its apps is calling.')
    ..writeln('abstract final class DefaultJustCloudOptions {')
    ..writeln('  /// The options for the platform the game runs on. Throws an')
    ..writeln('  /// [UnsupportedError] on one the project has no app for.')
    ..writeln('  static JustCloudOptions get currentPlatform {')
    ..writeln('    if (kIsWeb) {');
  if (picks.containsKey(JustCloudPlatform.web)) {
    b.writeln('      return web;');
  } else {
    _unsupported(b, '      ', game, configName, 'web');
  }
  b.writeln('    }');
  if (cases.isEmpty) {
    _unsupported(b, '    ', game, configName, null);
  } else {
    b.writeln('    switch (defaultTargetPlatform) {');
    for (final (platform, name) in cases) {
      b
        ..writeln('      case TargetPlatform.$name:')
        ..writeln('        return ${platform.name};');
    }
    b.writeln('      default:');
    _unsupported(b, '        ', game, configName, null);
    b.writeln('    }');
  }
  b.writeln('  }');
  for (final platform in JustCloudPlatform.values) {
    final app = picks[platform];
    if (app == null) continue;
    final what = [?app.package, ?app.bundle];
    b
      ..writeln()
      ..writeln(
        '  /// The ${platform.name} app, ${_comment(app.nickname)}'
        '${what.isEmpty ? '' : ' (${_comment(what.join(', '))})'}.',
      )
      ..writeln(
        '  static const JustCloudOptions ${platform.name} = JustCloudOptions(',
      )
      ..writeln('    game: ${_string(game)},')
      ..writeln('    playersApi: ${_string(file.playersApi)},')
      ..writeln('    dataApi: ${_string(file.dataApi)},');
    if (file.playersGoogleClientId case final id?) {
      b.writeln('    playersGoogleClientId: ${_string(id)},');
    }
    b
      ..writeln('    appId: ${_string(app.appId)},')
      ..writeln('    apiKey: ${_string(app.apiKey)},')
      ..writeln('  );');
  }
  b.writeln('}');
  return b.toString();
}

/// `throw UnsupportedError(…)` for a platform with no app, at [indent]: the
/// [platform] named, or the one the game runs on.
void _unsupported(
  StringBuffer b,
  String indent,
  String game,
  String configName,
  String? platform,
) {
  final name = platform == null
      ? r'${defaultTargetPlatform.name}'
      : _escape(platform);
  b
    ..writeln('${indent}throw UnsupportedError(')
    ..writeln("$indent  '${_escape(game)} has no $name app in '")
    ..writeln(
      "$indent  '${_escape(configName)}: add one in the project\\'s "
      "settings '",
    )
    ..writeln(
      "$indent  'in the dashboard, download the config again, and run '",
    )
    ..writeln(
      "$indent  '`dart run just_cloud_services_flutter_sdk:configure`.',",
    )
    ..writeln('$indent);');
}

/// What it says once the file is written.
String _summary(
  ConfigFile file,
  Map<JustCloudPlatform, ConfigApp> picks,
  String out,
) {
  final missing = [
    for (final platform in JustCloudPlatform.values)
      if (!picks.containsKey(platform)) platform.name,
  ];
  final width = picks.keys.map((p) => p.name.length).reduce(_max);
  final b = StringBuffer()..writeln('Wrote $out for ${file.game}:');
  for (final MapEntry(key: platform, value: app) in picks.entries) {
    b.writeln(
      '  ${platform.name.padRight(width)}  ${app.appId} (${app.label})',
    );
  }
  if (missing.isNotEmpty) {
    b.writeln(
      'No app for ${missing.join(', ')}: there, '
      'DefaultJustCloudOptions.currentPlatform throws an UnsupportedError.',
    );
  }
  b
    ..writeln()
    ..writeln('As the game starts:')
    ..writeln("  import '${_baseName(out)}';")
    ..writeln(
      '  JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);',
    );
  return b.toString();
}

int _max(int a, int b) => a > b ? a : b;

/// [head] and [tail] on one line if they fit, as `dart format` puts them;
/// else [tail] on the next, indented.
String _wrapped(String head, String tail) =>
    head.length + 1 + tail.length <= 80 ? '$head $tail' : '$head\n    $tail';

String _listed(List<ConfigApp> apps) =>
    apps.map((a) => '  ${a.appId} (${a.label})').join('\n');

/// [path] from [base], unless it's absolute.
String _resolve(Directory base, String path) =>
    File(path).isAbsolute ? path : '${base.path}${Platform.pathSeparator}$path';

String _baseName(String path) => path.split(RegExp(r'[\\/]')).last;

/// [text] as a Dart string literal, in single quotes.
String _string(String text) => "'${_escape(text)}'";

/// [text] escaped for a single-quoted Dart string.
String _escape(String text) {
  final b = StringBuffer();
  for (final rune in text.runes) {
    switch (rune) {
      case 0x5C: // \
        b.write(r'\\');
      case 0x27: // '
        b.write(r"\'");
      case 0x24: // $
        b.write(r'\$');
      case 0x0A:
        b.write(r'\n');
      case 0x0D:
        b.write(r'\r');
      case 0x09:
        b.write(r'\t');
      case < 0x20 || 0x7F:
        b.write('\\u{${rune.toRadixString(16)}}');
      default:
        b.writeCharCode(rune);
    }
  }
  return b.toString();
}

/// [text] safe in a `//` comment: on one line.
String _comment(String text) =>
    text.replaceAll(RegExp(r'[\u0000-\u001F\u007F]+'), ' ').trim();

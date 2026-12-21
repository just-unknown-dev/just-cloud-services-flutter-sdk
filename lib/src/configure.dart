/// `dart run just_cloud_services_flutter_sdk:configure`: turns a project's
/// `just_cloud_services.json`, and its other environments' configs
/// (`just_cloud_services.dev.json`, say), into `lib/just_cloud_options.dart`,
/// as `flutterfire configure` writes `firebase_options.dart`
/// (docs/design/apps-app-check.md, "The SDK", and
/// docs/design/environments.md, "Choosing an environment in a game"). Pure
/// Dart, with no Flutter: `dart run` runs it outside the game.
library;

import 'dart:convert';
import 'dart:io';

import 'config_file.dart';

/// How to run it, as `--help` says.
const configureUsage =
    '''
Writes the game's Just Cloud Services options, from the project's configs.

Download just_cloud_services.json from the project's settings in the
dashboard, into the game's folder, and each other environment's config you
build with (just_cloud_services.dev.json, say) beside it. Then, in that
folder:

  dart run just_cloud_services_flutter_sdk:configure

and, as the game starts:

  import 'just_cloud_options.dart';
  JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);

It takes production's options, or those of the environment the game is
built for: flutter run --dart-define=JUST_CLOUD_ENV=dev

Options:
  --config <path>      A config to read, given once for each (default: every
                       ${ConfigFile.fileName} and just_cloud_services.*.json
                       here)
  --out <path>         The Dart file to write (default: $defaultOut)
  --android <appId>    The app to build for Android, when an environment has
                       several (and --ios, --macos, --web, --windows and
                       --linux, likewise). An app ID starts with its
                       environment's game, so give it once for each
                       environment: --android skyline-sprint--dev:android:…
  -h, --help           This help
''';

/// Where it writes, unless told.
const defaultOut = 'lib/just_cloud_options.dart';

/// The command itself, sent to run in [directory] (the current one unless
/// given), saying what it did on [out] and what went wrong on [err]. The
/// exit code: 0 done, 64 a problem with [args], 65 with the configs, 66 no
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
    final configs = readConfigs(base, options.configs);
    final environments = pickEnvironments(configs, options.apps);
    final source = generateEnvironments(environments, args: options.args);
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
    say.write(_summary(environments, options.out));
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
    this.configs = const [],
    this.out = defaultOut,
    this.apps = const {},
    this.help = false,
  });

  /// Reads [args]: `--config` (once for each config), `--out`, a
  /// platform's `--android` (and the others) with an app ID (once for each
  /// environment), each as `--name value` or `--name=value`, and `--help`.
  /// Throws a [ConfigureException] (64) for anything else.
  factory ConfigureOptions.parse(List<String> args) {
    final configs = <String>[];
    String? out;
    final apps = <JustCloudPlatform, List<String>>{};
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
        if (configs.contains(value)) {
          throw ConfigureException(64, '--$name $value is given twice.');
        }
        configs.add(value);
      } else if (name == 'out') {
        if (out != null) {
          throw ConfigureException(64, '--$name is given twice.');
        }
        out = value;
      } else if (platform != null) {
        final chosen = apps.putIfAbsent(platform, () => []);
        if (chosen.contains(value.trim())) {
          throw ConfigureException(64, '--$name is given twice.');
        }
        chosen.add(value.trim());
      } else {
        throw ConfigureException(64, 'There\'s no option --$name.');
      }
    }
    return ConfigureOptions(
      configs: configs,
      out: out ?? defaultOut,
      apps: apps,
      help: help,
    );
  }

  /// The configs' paths, as given; none for every config beside
  /// `pubspec.yaml` ([findConfigs]).
  final List<String> configs;

  /// The Dart file's path.
  final String out;

  /// The app IDs chosen for each platform with its option: at most one for
  /// each environment, which the app ID names.
  final Map<JustCloudPlatform, List<String>> apps;

  final bool help;

  /// The arguments that run it again as it ran: the options given, but
  /// for their defaults.
  List<String> get args => [
    for (final config in configs) ...['--config', config],
    if (out != defaultOut) ...['--out', out],
    for (final platform in JustCloudPlatform.values)
      for (final appId in apps[platform] ?? const <String>[]) ...[
        '--${platform.name}',
        appId,
      ],
  ];
}

/// A config [configure] read: the [file] it read from [path], as given or
/// found.
class ReadConfig {
  const ReadConfig(this.path, this.file);

  /// Its path, as given or found.
  final String path;

  final ConfigFile file;

  /// Its file's name, as the file `configure` writes names it.
  String get name => _baseName(path);
}

/// One environment's options, as [generateEnvironments] writes them: its
/// [config], read from [configName], and each platform's app in it.
class EnvironmentOptions {
  const EnvironmentOptions(
    this.config,
    this.apps, {
    this.configName = ConfigFile.fileName,
  });

  final ConfigFile config;

  /// Each platform's app: the one chosen, or the only one.
  final Map<JustCloudPlatform, ConfigApp> apps;

  /// The config's file name.
  final String configName;

  /// The environment's name.
  String get environment => config.environment;
}

/// The names of the configs in [base], the folder with `pubspec.yaml`:
/// `just_cloud_services.json` and every `just_cloud_services.*.json`, in
/// order.
List<String> findConfigs(Directory base) {
  const prefix = 'just_cloud_services.';
  const suffix = '.json';
  final List<FileSystemEntity> entities;
  try {
    entities = base.listSync();
  } on FileSystemException {
    return const [];
  }
  return [
    for (final entity in entities)
      if (entity is File)
        if (_baseName(entity.path) case final name
            when name == ConfigFile.fileName ||
                (name.startsWith(prefix) &&
                    name.endsWith(suffix) &&
                    name.length > prefix.length + suffix.length))
          name,
  ]..sort();
}

/// The configs at [paths] from [base], or, with none, every config beside
/// `pubspec.yaml` there ([findConfigs]), in order: production first, then
/// the other environments by name. Throws a [ConfigureException]: 66 for a
/// config that isn't there or can't be read, 65 for one that can't be
/// used, configs of more than one project, or two of one environment.
List<ReadConfig> readConfigs(Directory base, List<String> paths) {
  final found = paths.isEmpty ? findConfigs(base) : paths;
  final configs = <ReadConfig>[];
  final problems = <ConfigureException>[];
  for (final path in found.isEmpty ? const [ConfigFile.fileName] : found) {
    try {
      configs.add(ReadConfig(path, _read(base, path)));
    } on ConfigureException catch (e) {
      problems.add(e);
    }
  }
  if (problems.isNotEmpty) {
    throw ConfigureException(
      problems.first.exitCode,
      problems.map((e) => e.message).join('\n'),
    );
  }
  configs.sort((a, b) {
    if (a.file.isProduction != b.file.isProduction) {
      return a.file.isProduction ? -1 : 1;
    }
    final byName = a.file.environment.compareTo(b.file.environment);
    return byName != 0 ? byName : a.path.compareTo(b.path);
  });

  final projects = {for (final config in configs) config.file.project};
  if (projects.length > 1) {
    final width = configs.map((c) => c.path.length).reduce(_max);
    throw ConfigureException(
      65,
      [
        'The configs are for more than one project:',
        for (final config in configs)
          '  ${config.path.padRight(width)}  ${config.file.project}, '
              '${config.file.environment}',
        'Keep one project\'s configs beside pubspec.yaml, or choose which '
            'to read with --config.',
      ].join('\n'),
    );
  }
  final byEnvironment = <String, List<String>>{};
  for (final config in configs) {
    byEnvironment
        .putIfAbsent(config.file.environment, () => [])
        .add(config.path);
  }
  final twice = [
    for (final MapEntry(key: environment, value: paths)
        in byEnvironment.entries)
      if (paths.length > 1)
        '${_and(paths)} are ${paths.length == 2 ? 'both' : 'all'} '
            '${configs.first.file.project}\'s $environment config: keep one, '
            'or choose which to read with --config.',
  ];
  if (twice.isNotEmpty) {
    throw ConfigureException(65, twice.join('\n'));
  }
  return configs;
}

/// The config at [path] from [base], read and checked.
ConfigFile _read(Directory base, String path) {
  final file = File(_resolve(base, path));
  if (!file.existsSync()) {
    throw ConfigureException(
      66,
      'There\'s no $path here (${file.path}). Download it from the '
      'project\'s settings in the dashboard into the game\'s folder, or '
      'give its path with --config.',
    );
  }
  final Object? json;
  try {
    json = jsonDecode(file.readAsStringSync());
  } on FormatException catch (e) {
    throw ConfigureException(
      65,
      '$path isn\'t JSON (${e.message}'
      '${e.offset == null ? '' : ', at character ${e.offset}'}). Download '
      'it again from the project\'s settings in the dashboard.',
    );
  } on FileSystemException catch (e) {
    throw ConfigureException(
      66,
      'Couldn\'t read $path: ${e.osError?.message ?? e.message}',
    );
  }
  try {
    return ConfigFile.fromJson(json);
  } on FormatException catch (e) {
    throw ConfigureException(65, '$path can\'t be used. ${e.message}');
  }
}

/// Each environment's apps in [configs]: on each platform, the one
/// [chosen] names, or the only one. Each app ID chosen goes to the config
/// of the game it starts with (with one config, to that one). Throws a
/// [ConfigureException]: 64 for an app ID chosen that's no config's, or
/// two for one environment and platform, or when a platform has several
/// apps and [chosen] doesn't say which (see [pickApps]); 65 when an
/// environment has no apps.
List<EnvironmentOptions> pickEnvironments(
  List<ReadConfig> configs,
  Map<JustCloudPlatform, List<String>> chosen,
) {
  final routed = [for (final _ in configs) <JustCloudPlatform, String>{}];
  final problems = <String>[];
  for (final platform in JustCloudPlatform.values) {
    final flag = '--${platform.name}';
    for (final appId in chosen[platform] ?? const <String>[]) {
      final game = appId.split(':').first;
      var i = configs.indexWhere((c) => c.file.game == game);
      if (i < 0 && configs.length == 1) i = 0;
      if (i < 0) {
        problems.add(
          '$flag $appId isn\'t an app of '
          '${_or([for (final c in configs) c.file.game])}: an app ID starts '
          'with its environment\'s game.',
        );
      } else if (routed[i].containsKey(platform)) {
        problems.add(
          configs.length == 1
              ? '$flag is given twice.'
              : '$flag is given twice for ${configs[i].file.game}.',
        );
      } else {
        routed[i][platform] = appId;
      }
    }
  }
  if (problems.isNotEmpty) {
    throw ConfigureException(64, problems.toSet().join('\n'));
  }
  final none = [
    for (final config in configs)
      if (config.file.apps.isEmpty) _noApps(config.file),
  ];
  if (none.isNotEmpty) {
    throw ConfigureException(65, none.join('\n'));
  }
  final environments = [
    for (final (i, config) in configs.indexed)
      EnvironmentOptions(
        config.file,
        _pick(config.file, routed[i], problems),
        configName: config.name,
      ),
  ];
  if (problems.isNotEmpty) {
    throw ConfigureException(64, problems.join('\n'));
  }
  return environments;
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
    throw ConfigureException(65, _noApps(file));
  }
  final problems = <String>[];
  final picks = _pick(file, chosen, problems);
  if (problems.isNotEmpty) {
    throw ConfigureException(64, problems.join('\n'));
  }
  return picks;
}

String _noApps(ConfigFile file) =>
    '${file.game} has no apps yet. Add the game\'s apps (its Android '
    'package, iOS bundle or web addresses) in the project\'s settings in '
    'the dashboard, then download the config again.';

/// [pickApps], adding what's wrong to [problems].
Map<JustCloudPlatform, ConfigApp> _pick(
  ConfigFile file,
  Map<JustCloudPlatform, String> chosen,
  List<String> problems,
) {
  final picks = <JustCloudPlatform, ConfigApp>{};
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
  return picks;
}

/// The Dart source of `just_cloud_options.dart` for one config: [picks] as
/// `DefaultJustCloudOptions`, read from [configName] by the command with
/// [args]. [generateEnvironments] with one environment.
String generateOptions(
  ConfigFile file,
  Map<JustCloudPlatform, ConfigApp> picks, {
  String configName = ConfigFile.fileName,
  List<String> args = const [],
}) => generateEnvironments([
  EnvironmentOptions(file, picks, configName: configName),
], args: args);

/// The Dart source of `just_cloud_options.dart`: [environments], one
/// project's, in order (production first), as `DefaultJustCloudOptions`,
/// written by the command with [args].
///
/// `currentPlatform` takes the environment `--dart-define=JUST_CLOUD_ENV`
/// names, through `forEnvironment`; without it, production, or the only
/// environment there is. Production's apps are `android`, `ios` and the
/// others, as with one config; another environment's are `devAndroid`,
/// `devIos` and so on.
String generateEnvironments(
  List<EnvironmentOptions> environments, {
  List<String> args = const [],
}) {
  final command = [
    'dart run just_cloud_services_flutter_sdk:configure',
    for (final arg in args.map(_comment)) arg.contains(' ') ? '"$arg"' : arg,
  ].join(' ');
  final project = environments.first.config.project;
  final names = [for (final e in environments) e.environment];
  final production = environments.first.config.isProduction;
  final single = environments.length == 1;
  final configs = _and([for (final e in environments) _comment(e.configName)]);
  const native = {
    JustCloudPlatform.android: 'android',
    JustCloudPlatform.ios: 'iOS',
    JustCloudPlatform.macos: 'macOS',
    JustCloudPlatform.windows: 'windows',
    JustCloudPlatform.linux: 'linux',
  };
  final anyNative = environments.any(
    (e) => native.keys.any(e.apps.containsKey),
  );
  final foundation = [
    'show ${anyNative ? 'TargetPlatform, ' : ''}defaultTargetPlatform,',
    'kIsWeb;',
  ].join(' ');
  final b = StringBuffer()
    ..writeln('// Written from $configs by:')
    ..writeln('//   $command')
    ..writeln(
      '// Don\'t change it here: download the config${single ? '' : 's'} '
      'again from the',
    )
    ..writeln('// dashboard, and run the command again.')
    ..writeln('// ignore_for_file: type=lint')
    ..writeln()
    ..writeln(_wrapped("import 'package:flutter/foundation.dart'", foundation))
    ..writeln(
      "import 'package:just_cloud_services_flutter_sdk/"
      "just_cloud_services_flutter_sdk.dart';",
    )
    ..writeln()
    ..writeln(
      '/// Just Cloud Services\' options for ${_comment(project)}: one app '
      'for each',
    );
  if (single && production) {
    b.writeln('/// platform the game is built for. As the game starts:');
  } else {
    b
      ..writeln('/// platform the game is built for, in each of the project\'s')
      ..writeln('/// environments here ([environments]). As the game starts:');
  }
  b
    ..writeln('///')
    ..writeln('/// ```dart')
    ..writeln(
      '/// JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);',
    )
    ..writeln('/// ```')
    ..writeln('///');
  if (!(single && production)) {
    final others = [
      for (final name in names)
        if (name != productionEnvironment) name,
    ];
    final other = others.first;
    final define = '`--dart-define=JUST_CLOUD_ENV=$other`';
    if (production) {
      b
        ..writeln('/// Build with $define for $other\'s')
        ..writeln('/// options, and without it for production\'s.');
    } else if (single) {
      b
        ..writeln(
          '/// There are no production options here: it takes $other\'s',
        )
        ..writeln('/// with or without $define.');
    } else {
      b
        ..writeln('/// Build with $define for $other\'s')
        ..writeln('/// options: there are no production options here to take')
        ..writeln('/// without it.');
    }
    b.writeln('///');
  }
  b
    ..writeln('/// Nothing here is secret: the API keys ship in the game, and')
    ..writeln('/// only say which of its apps is calling.')
    ..writeln('abstract final class DefaultJustCloudOptions {')
    ..writeln('  /// The environments it has options for.');
  final list = names.map(_string).join(', ');
  if ('  static const List<String> environments = [$list];'.length <= 80) {
    b.writeln('  static const List<String> environments = [$list];');
  } else {
    b
      ..writeln('  static const List<String> environments = [')
      ..writeAll([for (final name in names) '    ${_string(name)},\n'])
      ..writeln('  ];');
  }
  b
    ..writeln()
    ..writeln(
      '  /// The options for the platform the game runs on, in the '
      'environment',
    )
    ..writeln(
      '  /// it\'s built for: the one `--dart-define=JUST_CLOUD_ENV=…` '
      'names,',
    );
  if (production || single) {
    final fallback = production ? productionEnvironment : names.single;
    b
      ..writeln(
        '  /// or $fallback without it. Throws an [UnsupportedError] for an',
      )
      ..writeln('  /// environment or a platform it has no options for.')
      ..writeln('  static JustCloudOptions get currentPlatform {')
      ..writeln("    const chosen = String.fromEnvironment('JUST_CLOUD_ENV');")
      ..writeln(
        '    return forEnvironment(chosen.isEmpty ? '
        '${_string(fallback)} : chosen);',
      )
      ..writeln('  }');
  } else {
    b
      ..writeln('  /// which it needs: there are no production options here.')
      ..writeln(
        '  /// Throws an [UnsupportedError] without one, or for an '
        'environment',
      )
      ..writeln('  /// or a platform it has no options for.')
      ..writeln('  static JustCloudOptions get currentPlatform {')
      ..writeln("    const chosen = String.fromEnvironment('JUST_CLOUD_ENV');")
      ..writeln('    if (chosen.isEmpty) {')
      ..writeln('      throw UnsupportedError(')
      ..writeln("        '${_escape(project)} has options here for '")
      ..writeln("        '${_escape(_and(names))}, and none for production: '")
      ..writeln("        'choose one as the game is built, with '")
      ..writeln(
        "        '--dart-define=JUST_CLOUD_ENV=${_escape(names.first)}, say.',",
      )
      ..writeln('      );')
      ..writeln('    }')
      ..writeln('    return forEnvironment(chosen);')
      ..writeln('  }');
  }
  b
    ..writeln()
    ..writeln(
      '  /// The options for the platform the game runs on, in the '
      'environment',
    )
    ..writeln(
      '  /// [name], one of [environments]. Throws an [UnsupportedError] '
      'for',
    )
    ..writeln(
      '  /// another, or for a platform the environment has no app for.',
    )
    ..writeln('  static JustCloudOptions forEnvironment(String name) {')
    ..writeln('    switch (name) {');
  for (final name in names) {
    b
      ..writeln('      case ${_string(name)}:')
      ..writeln('        return _$name;');
  }
  b
    ..writeln('      default:')
    ..writeln('        throw UnsupportedError(')
    ..writeln(
      "          '${_escape(project)} has no options here for \"\$name\", "
      "only for '",
    )
    ..writeln("          '${_escape(_and(names))}: download '")
    ..writeln(
      "          'just_cloud_services.\$name.json from the project\\'s "
      "settings in '",
    )
    ..writeln("          'the dashboard, with \$name chosen, and run '")
    ..writeln(
      "          '`dart run just_cloud_services_flutter_sdk:configure`.',",
    )
    ..writeln('        );')
    ..writeln('    }')
    ..writeln('  }');
  for (final environment in environments) {
    _environment(b, environment, native);
  }
  b.writeln('}');
  return b.toString();
}

/// One environment's members: the getter `forEnvironment` returns for it,
/// and its apps' options.
void _environment(
  StringBuffer b,
  EnvironmentOptions environment,
  Map<JustCloudPlatform, String> native,
) {
  final file = environment.config;
  final name = environment.environment;
  final game = file.game;
  final configName = environment.configName;
  final picks = environment.apps;
  final cases = [
    for (final MapEntry(key: platform, value: target) in native.entries)
      if (picks.containsKey(platform)) (platform, target),
  ];
  b
    ..writeln()
    ..writeln(
      '  /// The options for the platform the game runs on, in $name. '
      'Throws',
    )
    ..writeln('  /// an [UnsupportedError] on one it has no app for.')
    ..writeln('  static JustCloudOptions get _$name {')
    ..writeln('    if (kIsWeb) {');
  if (picks.containsKey(JustCloudPlatform.web)) {
    b.writeln('      return ${_member(name, JustCloudPlatform.web)};');
  } else {
    _unsupported(b, '      ', game, configName, 'web');
  }
  b.writeln('    }');
  if (cases.isEmpty) {
    _unsupported(b, '    ', game, configName, null);
  } else {
    b.writeln('    switch (defaultTargetPlatform) {');
    for (final (platform, target) in cases) {
      b
        ..writeln('      case TargetPlatform.$target:')
        ..writeln('        return ${_member(name, platform)};');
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
        '  /// The ${platform.name} app'
        '${file.isProduction ? '' : ' in $name'}, ${_comment(app.nickname)}'
        '${what.isEmpty ? '' : ' (${_comment(what.join(', '))})'}.',
      )
      ..writeln(
        '  static const JustCloudOptions ${_member(name, platform)} = '
        'JustCloudOptions(',
      )
      ..writeln('    game: ${_string(game)},');
    if (!file.isProduction) {
      b.writeln('    environment: ${_string(name)},');
    }
    b
      ..writeln('    playersApi: ${_string(file.playersApi)},')
      ..writeln('    dataApi: ${_string(file.dataApi)},');
    if (file.playersGoogleClientId case final id?) {
      b.writeln('    playersGoogleClientId: ${_string(id)},');
    }
    if (file.appleServicesId case final id?) {
      b.writeln('    appleServicesId: ${_string(id)},');
    }
    b
      ..writeln('    appId: ${_string(app.appId)},')
      ..writeln('    apiKey: ${_string(app.apiKey)},')
      ..writeln('  );');
  }
}

/// The name of [environment]'s options for [platform]: production's are
/// the platform's own (`android`), another's start with the environment's
/// name (`devAndroid`). An environment's name is lowercase, so neither can
/// be the other's, nor a getter's (`_dev`).
String _member(String environment, JustCloudPlatform platform) =>
    environment == productionEnvironment
    ? platform.name
    : '$environment${platform.name[0].toUpperCase()}'
          '${platform.name.substring(1)}';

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
String _summary(List<EnvironmentOptions> environments, String out) {
  final single = environments.length == 1;
  final production = environments.first.config.isProduction;
  final width = environments
      .expand((e) => e.apps.keys)
      .map((p) => p.name.length)
      .reduce(_max);
  final names = [for (final e in environments) e.environment];
  final b = StringBuffer();
  var anyMissing = false;
  if (single && production) {
    final environment = environments.single;
    b.writeln('Wrote $out for ${environment.config.game}:');
    _apps(b, environment, width);
    final missing = _missing(environment);
    if (missing.isNotEmpty) {
      b.writeln(
        'No app for ${missing.join(', ')}: there, '
        'DefaultJustCloudOptions.currentPlatform throws an UnsupportedError.',
      );
    }
  } else {
    b.writeln(
      'Wrote $out for ${environments.first.config.project}, in '
      '${_and(names)}:',
    );
    for (final environment in environments) {
      b.writeln('${environment.environment}, from ${environment.configName}:');
      _apps(b, environment, width);
      final missing = _missing(environment);
      if (missing.isNotEmpty) {
        anyMissing = true;
        b.writeln('  No app for ${missing.join(', ')}.');
      }
    }
    if (anyMissing) {
      b.writeln(
        'Where an environment has no app, '
        'DefaultJustCloudOptions.currentPlatform throws an UnsupportedError.',
      );
    }
  }
  b
    ..writeln()
    ..writeln('As the game starts:')
    ..writeln("  import '${_baseName(out)}';")
    ..writeln(
      '  JustCloud.initialize(DefaultJustCloudOptions.currentPlatform);',
    );
  final others = [
    for (final name in names)
      if (name != productionEnvironment) name,
  ];
  if (others.isNotEmpty) {
    b.writeln(
      production
          ? 'Build with --dart-define=JUST_CLOUD_ENV=<environment> for '
                '${_or(others)}, and without it for production.'
          : single
          ? 'With no production config here, it takes ${others.single}\'s, '
                'with or without --dart-define=JUST_CLOUD_ENV=${others.single}.'
          : 'Build with --dart-define=JUST_CLOUD_ENV=<environment> for '
                '${_or(others)}: with no production config here, it needs '
                'one.',
    );
  }
  return b.toString();
}

/// [environment]'s apps, one a line, their platforms [width] wide.
void _apps(StringBuffer b, EnvironmentOptions environment, int width) {
  for (final MapEntry(key: platform, value: app) in environment.apps.entries) {
    b.writeln(
      '  ${platform.name.padRight(width)}  ${app.appId} (${app.label})',
    );
  }
}

List<String> _missing(EnvironmentOptions environment) => [
  for (final platform in JustCloudPlatform.values)
    if (!environment.apps.containsKey(platform)) platform.name,
];

int _max(int a, int b) => a > b ? a : b;

/// [items] as words: `a`, `a and b`, `a, b and c`.
String _and(List<String> items) => items.length < 2
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';

/// [items] as choices: `a`, `a or b`, `a, b or c`.
String _or(List<String> items) => items.length < 2
    ? items.join()
    : '${items.sublist(0, items.length - 1).join(', ')} or ${items.last}';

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

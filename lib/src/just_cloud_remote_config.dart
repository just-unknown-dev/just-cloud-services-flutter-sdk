/// Remote config: values a game's developer sets in the dashboard, which
/// the game reads as it runs, without a new build. Part of Cloud data: the
/// data API's `GET /v1/{game}/config`, with the app's API key and no
/// player (docs/design/remote-config.md).
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'address.dart';
import 'app_identity.dart';
import 'data_api.dart';
import 'options.dart';
import 'players_api.dart' show codeOf;
import 'session_store.dart';

/// Values the game's developer sets in the dashboard, which the game reads
/// as it runs: tuning, switches for features, an event's dates and the
/// like, changed without a new build. Each environment has its own.
///
/// ```dart
/// final config = JustCloudRemoteConfig(
///   defaults: {'speed': 1.0, 'show_event': false, 'welcome': 'Hello!'},
/// );
/// await config.start();
/// var speed = config.getDouble('speed');
/// config.changes.listen((keys) {
///   if (keys.contains('speed')) speed = config.getDouble('speed');
/// });
/// ```
///
/// The [defaults] given in code are what the getters answer until fetched
/// values arrive, and for keys the dashboard doesn't set. [start] loads the
/// values the last fetch kept on the device, so the game starts with them,
/// offline too; then fetches them when they're older than
/// [minimumFetchInterval]. [fetch] fetches them again when the game wants,
/// and [changes] says which keys a fetch changed. The last fetch is kept in
/// its [SessionStore] under `just_cloud.{game}.remote_config`.
///
/// It needs Cloud data on in the dashboard (and Player accounts, which
/// Cloud data needs), but no player: calls send the app's API key alone,
/// so a game reads its values before anyone signs in. A change made in the
/// dashboard reaches games within about 2 minutes, at their next fetch.
///
/// **Never put secrets in remote config**: anyone with the game's API key
/// can read every value, and the key ships in the game.
///
/// [fetch] throws [DataException]: 403 `service-off` or `accounts-off` when
/// Cloud data is off, and `api-key-invalid` for a build without a key the
/// game takes; 429 `too-many-requests`; 503 when the service stayed busy;
/// null when it couldn't be reached. [start] doesn't: it keeps the values
/// it has.
class JustCloudRemoteConfig {
  /// [game] is `JustCloud.initialize`'s unless given; without either, it
  /// throws a [StateError]. [apiUrl] and [apiKey] default to
  /// `JustCloud.initialize`'s options, then `JUST_CLOUD_DATA_API` and
  /// `JUST_CLOUD_API_KEY`; an empty [apiKey] sends none. The last fetch is
  /// kept in [store] (`shared_preferences` unless given). [now] tells the
  /// time and [wait] stands in for the pause between tries, in tests.
  JustCloudRemoteConfig({
    Map<String, Object?> defaults = const {},
    String? game,
    String? apiUrl,
    String? apiKey,
    http.Client? client,
    SessionStore? store,
    Duration minimumFetchInterval = const Duration(hours: 1),
    DateTime Function()? now,
    Future<void> Function(Duration)? wait,
  }) : this._(
         gameOr(game, 'JustCloudRemoteConfig'),
         defaults: defaults,
         apiUrl: apiUrl,
         apiKey: apiKey,
         client: client,
         store: store,
         minimumFetchInterval: minimumFetchInterval,
         now: now,
         wait: wait,
       );

  JustCloudRemoteConfig._(
    this.game, {
    required Map<String, Object?> defaults,
    required String? apiUrl,
    required String? apiKey,
    required http.Client? client,
    required SessionStore? store,
    required this.minimumFetchInterval,
    required DateTime Function()? now,
    required Future<void> Function(Duration)? wait,
  }) : defaults = Map.unmodifiable(defaults),
       apiUrl = apiUrl ?? defaultDataApi(),
       apiKey = apiKey == null
           ? defaultApiKey(game)
           : (apiKey.isEmpty ? null : apiKey),
       _store = store ?? SharedPreferencesSessionStore(),
       _client = client,
       _ownsClient = client == null,
       _now = now ?? DateTime.now,
       _wait = wait ?? Future<void>.delayed;

  /// The game's ID: its values are the game's own, and each environment's
  /// game has its own.
  final String game;

  /// The data API's address.
  final String apiUrl;

  /// The app's API key, sent with each fetch; null for none.
  final String? apiKey;

  /// What the getters answer for a key with no fetched value of the type
  /// asked for.
  final Map<String, Object?> defaults;

  /// How old the values may be before [start], or [fetch] without `force`,
  /// fetches them again.
  final Duration minimumFetchInterval;

  final SessionStore _store;
  final bool _ownsClient;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _wait;
  http.Client? _client;

  final _changes = StreamController<Set<String>>.broadcast();
  Map<String, Object?> _values = const {};
  int _version = 0;
  DateTime? _updated;
  DateTime? _lastFetched;
  Future<void>? _loading;
  Future<bool>? _fetching;
  bool _fetchedHere = false;
  bool _closed = false;

  /// The keys each fetch changed, by what the getters answer: a key the
  /// fetch set, changed or took away (its default's again). Only a fetch
  /// that changed something adds a set; values with the same content are
  /// no change, and neither are the values [start] loads from the device.
  Stream<Set<String>> get changes => _changes.stream;

  /// The version of the values fetched: 0 before any, and while the
  /// dashboard has set none.
  int get version => _version;

  /// When the developer set the values fetched; null before any, and while
  /// the dashboard has set none.
  DateTime? get updated => _updated;

  /// When the values were last fetched, on this device: in this run, or
  /// one whose values [start] loaded; null before any.
  DateTime? get lastFetched => _lastFetched;

  /// Every value: [defaults], with the fetched values over them. It can't
  /// be changed.
  Map<String, Object?> get all => Map.unmodifiable({...defaults, ..._values});

  /// Whether the fetched values have [key]: whether the dashboard set it,
  /// as of the last fetch.
  bool has(String key) => _values.containsKey(key);

  /// [key]'s value as a bool: the fetched value when it's one, else the
  /// default's when that's one, else false. Strings aren't read as bools.
  bool getBool(String key) => _pick(key, _bool) ?? false;

  /// [key]'s value as an int: the fetched value when it's a whole number
  /// (3.0 is 3), else the default's when that's one, else 0. Strings aren't
  /// read as numbers.
  int getInt(String key) => _pick(key, _int) ?? 0;

  /// [key]'s value as a double: the fetched value when it's a number, else
  /// the default's when that's one, else 0.0. Strings aren't read as
  /// numbers.
  double getDouble(String key) => _pick(key, _double) ?? 0.0;

  /// [key]'s value as a string: the fetched value when it's one, else the
  /// default's when that's one, else ''. Numbers and bools aren't written
  /// as strings.
  String getString(String key) => _pick(key, _string) ?? '';

  /// [key]'s value as decoded JSON (a map, list, string, number, bool or
  /// null): the fetched value when the dashboard set it, null included,
  /// else the default's, else null. Fetched maps and lists can't be
  /// changed.
  Object? getJson(String key) =>
      _values.containsKey(key) ? _values[key] : defaults[key];

  /// Loads the values the last fetch kept on the device (once a run), then
  /// fetches them when they're older than [minimumFetchInterval]. Await it
  /// before reading values to start with the newest. Calling it again,
  /// when the game comes back to the foreground say, fetches again once
  /// the values are that old.
  ///
  /// It never throws for the network or the server: the game goes on with
  /// the values kept on the device, or the [defaults]. Throws a
  /// [StateError] when the data API has no address, and after [close].
  Future<void> start() async {
    _checkOpen();
    await (_loading ??= _load());
    try {
      await fetch();
    } on DataException catch (e) {
      debugPrint(
        'JustCloudRemoteConfig: ${e.message} Using the '
        '${_lastFetched == null ? 'default' : 'kept'} values.',
      );
    }
  }

  /// Fetches the values, keeps them on the device, and answers whether any
  /// changed (as [changes] says). Without [force], when the last fetch was
  /// less than [minimumFetchInterval] ago, it does nothing and answers
  /// false. Calls made while one is on the way share its answer.
  ///
  /// Throws [DataException], keeping the values it had: for a refusal, for
  /// a server it couldn't reach, and for an answer it can't read. A busy
  /// service (503) is tried again a few times, a second or more apart.
  /// Throws a [StateError] when the data API has no address, and after
  /// [close].
  Future<bool> fetch({bool force = false}) async {
    _checkOpen();
    if (!force && _fresh) return false;
    return _fetching ??= _fetch().whenComplete(() => _fetching = null);
  }

  /// Closes [changes], and lets go of the HTTP client it made (not one it
  /// was given). It fetches nothing after.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_ownsClient) _client?.close();
    _client = null;
    await _changes.close();
  }

  // ── Inside ────────────────────────────────────────────────────────────────

  String get _key => 'just_cloud.$game.remote_config';

  /// How long a fetch waits for the data API.
  static const _timeout = Duration(seconds: 20);

  static const _unreadable =
      'The server sent back an answer this game can’t read.';

  /// Whether the last fetch was less than [minimumFetchInterval] ago (a
  /// clock set back since doesn't count).
  bool get _fresh {
    final last = _lastFetched;
    if (last == null) return false;
    final age = _now().difference(last);
    return !age.isNegative && age < minimumFetchInterval;
  }

  void _checkOpen() {
    if (_closed) throw StateError('This JustCloudRemoteConfig is closed.');
  }

  Uri get _base {
    if (apiUrl.isEmpty) {
      throw StateError(
        'The data API has no address: give an apiUrl, or build with '
        '--dart-define=JUST_CLOUD_DATA_API=<url>.',
      );
    }
    final base = apiAddress(apiUrl, 'The data API');
    return base.path.endsWith('/') ? base : base.replace(path: '${base.path}/');
  }

  /// The values the last fetch kept, unless a fetch in this run came
  /// first. One for another game, or that can't be read, is passed over.
  Future<void> _load() async {
    final String? text;
    try {
      text = await _store.read(_key);
    } on Object {
      debugPrint('JustCloudRemoteConfig: the kept values couldn’t be read.');
      return;
    }
    if (text == null || _fetchedHere) return;
    Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      json = null;
    }
    if (json is! Map<String, Object?> || json['game'] != game) return;
    final values = json['values'];
    final version = json['version'];
    final fetched = timeOf(json, 'fetched');
    if (values is! Map<String, Object?> || version is! num || fetched == null) {
      return;
    }
    _values = _frozen(values) as Map<String, Object?>;
    _version = version.toInt();
    _updated = timeOf(json, 'updated');
    _lastFetched = fetched;
  }

  Future<void> _save() async {
    try {
      await _store.write(
        _key,
        jsonEncode({
          'game': game,
          'values': _values,
          'version': _version,
          'updated': _updated?.toUtc().toIso8601String(),
          'fetched': _lastFetched?.toUtc().toIso8601String(),
        }),
      );
    } on Object {
      debugPrint('JustCloudRemoteConfig: the values couldn’t be kept.');
    }
  }

  Future<bool> _fetch() async {
    final answer = await _call();
    final values = _frozen(answer['values']) as Map<String, Object?>;
    final changed = _changed(_values, values);
    _values = values;
    _version = intOf(answer, 'version');
    _updated = timeOf(answer, 'updated');
    _lastFetched = _now();
    _fetchedHere = true;
    if (changed.isNotEmpty && !_changes.isClosed) {
      _changes.add(Set.unmodifiable(changed));
    }
    await _save();
    return changed.isNotEmpty;
  }

  /// `GET v1/{game}/config`: the answer, with its `values` an object.
  Future<Map<String, Object?>> _call() async {
    final url = _base.resolve('v1/${Uri.encodeComponent(game)}/config');
    for (var attempt = 1; ; attempt++) {
      final response = await _send(url);
      if (response.statusCode == 503 && attempt < DataApi.tries) {
        final seconds = int.tryParse(response.headers['retry-after'] ?? '');
        await _wait(Duration(seconds: (seconds ?? 1).clamp(1, 5)) * attempt);
        continue;
      }
      return _answer(response);
    }
  }

  /// [url] with the API key's headers, and no player's token.
  Future<http.Response> _send(Uri url) async {
    final request = http.Request('GET', url)
      ..headers.addAll(await keyHeaders(apiKey));
    try {
      return await http.Response.fromStream(
        await (_client ??= http.Client()).send(request).timeout(_timeout),
      );
    } on Exception {
      throw const DataException(null, [
        'Couldn’t reach Just Cloud Services. Check the connection and try again.',
      ]);
    }
  }

  static Map<String, Object?> _answer(http.Response response) {
    Object? json;
    try {
      json = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      json = null;
    }
    final status = response.statusCode;
    if (status >= 200 && status < 300) {
      if (json is Map<String, Object?> &&
          json['values'] is Map<String, Object?>) {
        return json;
      }
      throw DataException(status, const [_unreadable]);
    }
    final map = json is Map<String, Object?> ? json : const <String, Object?>{};
    final errors = map['errors'];
    throw DataException(
      status,
      errors is List && errors.isNotEmpty
          ? [for (final e in errors) '$e']
          : ['Just Cloud Services said $status. Try again.'],
      code: codeOf(map),
    );
  }

  /// What the getters answer for [key], by [as]: the fetched value when
  /// [as] takes it, else the default's when [as] takes that, else null.
  T? _pick<T extends Object>(String key, T? Function(Object?) as) {
    if (_values.containsKey(key)) {
      if (as(_values[key]) case final value?) return value;
    }
    return defaults.containsKey(key) ? as(defaults[key]) : null;
  }

  static bool? _bool(Object? value) => value is bool ? value : null;

  /// A whole number: an int, or a double with nothing after the point
  /// within ±2^53, where doubles hold whole numbers exactly.
  static int? _int(Object? value) => switch (value) {
    int() => value,
    double() when value.abs() <= 9007199254740992 && value % 1 == 0 =>
      value.toInt(),
    _ => null,
  };

  static double? _double(Object? value) =>
      value is num ? value.toDouble() : null;

  static String? _string(Object? value) => value is String ? value : null;

  /// The keys whose values the getters answer differ between the fetched
  /// values [before] and [after], with [defaults] under both.
  Set<String> _changed(
    Map<String, Object?> before,
    Map<String, Object?> after,
  ) => {
    for (final key in {...before.keys, ...after.keys})
      if (!_sameValue(key, before, after)) key,
  };

  bool _sameValue(
    String key,
    Map<String, Object?> before,
    Map<String, Object?> after,
  ) {
    final (hadOne, was) = _valueIn(key, before);
    final (hasOne, isNow) = _valueIn(key, after);
    return hadOne == hasOne && _same(was, isNow);
  }

  /// Whether [key] has a value with [values] over [defaults], and what.
  (bool, Object?) _valueIn(String key, Map<String, Object?> values) =>
      values.containsKey(key)
      ? (true, values[key])
      : (defaults.containsKey(key), defaults[key]);

  /// Whether [a] and [b] have the same content: maps and lists by their
  /// items, the rest by `==` (so 3 and 3.0 are the same).
  static bool _same(Object? a, Object? b) {
    if (a is Map && b is Map) {
      if (a.length != b.length) return false;
      for (final MapEntry(:key, :value) in a.entries) {
        if (!b.containsKey(key) || !_same(value, b[key])) return false;
      }
      return true;
    }
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (!_same(a[i], b[i])) return false;
      }
      return true;
    }
    return a == b;
  }

  /// [json] with its maps and lists made so they can't be changed.
  static Object? _frozen(Object? json) => switch (json) {
    final Map<String, Object?> map => Map<String, Object?>.unmodifiable({
      for (final MapEntry(:key, :value) in map.entries) key: _frozen(value),
    }),
    final List<Object?> list => List<Object?>.unmodifiable([
      for (final item in list) _frozen(item),
    ]),
    _ => json,
  };
}

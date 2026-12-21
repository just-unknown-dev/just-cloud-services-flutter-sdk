/// Push notifications, a trial: the player's devices, registered so the
/// game's developer can send them notifications from the dashboard
/// (docs/design/push.md in just_cloud_services).
library;

import 'package:http/http.dart' as http;

import 'data_api.dart';
import 'just_cloud_auth.dart';

/// How a device was registered with Firebase Cloud Messaging.
enum CloudPushKind {
  /// An FCM registration token: firebase_messaging's `getToken()`.
  token,

  /// A Firebase Installation ID: firebase_messaging's FID registration,
  /// which FCM is moving to.
  fid,
}

/// What registering or removing a device answered.
class CloudPushDevices {
  const CloudPushDevices({
    required this.devices,
    this.removed = false,
    this.topic,
  });

  factory CloudPushDevices.fromJson(Map<String, Object?> json) =>
      CloudPushDevices(
        devices: intOf(json, 'devices'),
        removed: json['removed'] == true,
        topic: json['topic'] is String ? json['topic'] as String : null,
      );

  /// The player's devices now, at most 5.
  final int devices;

  /// Whether a removal took one away: false for a device that wasn't
  /// theirs.
  final bool removed;

  /// The topic everyone who plays gets notifications on; only from
  /// registering.
  final String? topic;
}

/// The player's devices for push notifications, a trial for Android.
///
/// The game gets the device's registration from firebase_messaging, with
/// the game's own Firebase project, and registers it here once the player
/// signs in, and again when it changes. It also subscribes the device to
/// [topic], so sends to everyone reach it:
///
/// ```dart
/// final push = JustCloudPush(auth);
/// final messaging = FirebaseMessaging.instance;
/// await messaging.requestPermission();
/// final token = await messaging.getToken();
/// if (token != null) await push.register(token);
/// messaging.onTokenRefresh.listen(push.register);
/// await messaging.subscribeToTopic(push.topic);
/// ```
///
/// Before signing the player out, [unregister] the device, so their
/// notifications stop on it.
class JustCloudPush {
  /// [apiUrl] defaults to `JustCloud.initialize`'s options, then
  /// `JUST_CLOUD_DATA_API`. Calls send [auth]'s API key.
  JustCloudPush(JustCloudAuth auth, {String? apiUrl, http.Client? client})
    : _api = DataApi(auth, apiUrl: apiUrl, client: client);

  /// For tests: calls through [api].
  JustCloudPush.using(DataApi api) : _api = api;

  final DataApi _api;

  /// The sign-in whose player's devices these are.
  JustCloudAuth get auth => _api.auth;

  /// The FCM topic for everyone who plays this game, in its environment:
  /// `jcs-{game}`. Subscribe each device with firebase_messaging's
  /// `subscribeToTopic`.
  String get topic => 'jcs-${_api.game}';

  /// Lets go of the HTTP client it made; a client it was given stays open.
  Future<void> dispose() async => _api.close();

  /// Registers this device by its FCM registration [token] for the signed-in
  /// player. Again with the same token, it only notes the device is in use.
  /// A sixth device drops the one seen longest ago. A device another player
  /// registered becomes this player's alone. Refused (429 `too-soon`) more
  /// often than every 2 seconds.
  Future<CloudPushDevices> register(String token) =>
      _register(token, CloudPushKind.token);

  /// Registers this device by its Firebase Installation ID [fid], for a game
  /// that turned on firebase_messaging's FID registration.
  Future<CloudPushDevices> registerInstallation(String fid) =>
      _register(fid, CloudPushKind.fid);

  /// The signed-in player's device registered as [id], a token or an FID,
  /// gone: their notifications stop on it.
  Future<CloudPushDevices> unregister(String id) async =>
      CloudPushDevices.fromJson(
        await _api.call('POST', 'push/remove', body: {'id': id}),
      );

  Future<CloudPushDevices> _register(String id, CloudPushKind kind) async =>
      CloudPushDevices.fromJson(
        await _api.call(
          'POST',
          'push',
          body: {'id': id, 'kind': kind.name, 'platform': 'android'},
        ),
      );
}

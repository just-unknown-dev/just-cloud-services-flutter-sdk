/// What the players API and the data API check an app's API key against
/// (docs/design/apps-app-check.md, "Checking keys"): the key itself, and the
/// app the game runs as, read from the running app with `package_info_plus`
/// (off the web only: `app_info_io.dart`).
library;

import 'package:flutter/foundation.dart';
import 'app_info_web.dart' if (dart.library.io) 'app_info_io.dart';
import 'config_file.dart';

/// The app's API key: every build with a key sends it.
const keyHeader = 'x-just-key';

/// Android builds: the app's package name.
const androidPackageHeader = 'x-just-android-package';

/// Android builds: the signing certificate's SHA-256 fingerprint.
const androidCertHeader = 'x-just-android-cert';

/// iOS and macOS builds: the app's bundle ID.
const bundleHeader = 'x-just-bundle';

/// The headers a call to the players API or the data API carries with
/// [apiKey]: none without a key. With one, the key, and on Android the
/// app's package name and signing certificate, on iOS and macOS its bundle
/// ID. The web (whose browser sends its own `Origin`), Windows and Linux
/// send the key alone.
///
/// Never for the file storage's signed addresses, nor Play's game files:
/// they aren't the APIs'.
Future<Map<String, String>> keyHeaders(String? apiKey) async {
  if (apiKey == null || apiKey.isEmpty) return const {};
  return {keyHeader: apiKey, ...(await AppIdentity.current()).headers};
}

/// The platform the game runs on; null on one no app can be registered
/// for (Fuchsia).
JustCloudPlatform? runningPlatform() {
  if (debugPlatform case final platform?) return platform;
  if (kIsWeb) return JustCloudPlatform.web;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => JustCloudPlatform.android,
    TargetPlatform.iOS => JustCloudPlatform.ios,
    TargetPlatform.macOS => JustCloudPlatform.macos,
    TargetPlatform.windows => JustCloudPlatform.windows,
    TargetPlatform.linux => JustCloudPlatform.linux,
    _ => null,
  };
}

/// For tests: the platform [runningPlatform] gives instead of the real one
/// (the web included, which a test can't run on).
@visibleForTesting
JustCloudPlatform? debugPlatform;

/// For tests: how the app's package name (or bundle ID) and signing
/// certificate are read; `package_info_plus` off the web.
@visibleForTesting
Future<({String packageName, String buildSignature})> Function()
readPackageInfo = readAppInfo;

/// For tests: forgets the app read, and puts [debugPlatform] and
/// [readPackageInfo] back.
@visibleForTesting
void debugResetAppIdentity() {
  AppIdentity._current = null;
  debugPlatform = null;
  readPackageInfo = readAppInfo;
}

/// The app the game runs as, as the key check sees it.
class AppIdentity {
  const AppIdentity({this.androidPackage, this.androidCert, this.bundle});

  /// Android: the package name (`applicationId`).
  final String? androidPackage;

  /// Android: the SHA-256 fingerprint of the certificate the app is signed
  /// with, as 64 lowercase hex digits without colons: the form the key
  /// check keeps fingerprints in. See [fingerprintOf].
  final String? androidCert;

  /// iOS and macOS: the bundle ID.
  final String? bundle;

  /// What it adds to a call with a key.
  Map<String, String> get headers => {
    androidPackageHeader: ?androidPackage,
    androidCertHeader: ?androidCert,
    bundleHeader: ?bundle,
  };

  static Future<AppIdentity>? _current;

  /// The running app, read once and kept for the rest of the run. Only
  /// Android, iOS and macOS read anything; when reading fails, the calls
  /// go with the key alone.
  static Future<AppIdentity> current() => _current ??= _read();

  static Future<AppIdentity> _read() async {
    final platform = runningPlatform();
    final android = platform == JustCloudPlatform.android;
    if (!android &&
        platform != JustCloudPlatform.ios &&
        platform != JustCloudPlatform.macos) {
      return const AppIdentity();
    }
    try {
      final info = await readPackageInfo();
      final name = info.packageName.trim();
      return android
          ? AppIdentity(
              androidPackage: name.isEmpty ? null : name,
              androidCert: fingerprintOf(info.buildSignature),
            )
          : AppIdentity(bundle: name.isEmpty ? null : name);
    } on Object catch (e) {
      debugPrint(
        'Just Cloud Services couldn’t read this app’s '
        '${android ? 'package and signing certificate' : 'bundle ID'} ($e). '
        'Its calls send the API key alone, which a project that requires '
        'keys refuses.',
      );
      return const AppIdentity();
    }
  }
}

/// [signature], `package_info_plus`'s `buildSignature`, as the key check
/// keeps fingerprints: lowercase hex without colons. On Android,
/// `buildSignature` is the SHA-256 of the signing certificate (the first in
/// its rotation history, or the first signer's when there are several),
/// in uppercase hex without colons: the same digest as the "SHA-256
/// certificate fingerprint" Play Console and `keytool` show. So the app is
/// recognised by its SHA-256 fingerprint only, never its SHA-1. Null when
/// [signature] isn't a fingerprint (empty, off Android).
String? fingerprintOf(String signature) {
  final hex = signature.replaceAll(':', '').trim().toLowerCase();
  return _fingerprint.hasMatch(hex) ? hex : null;
}

final _fingerprint = RegExp(r'^[0-9a-f]{64}$');

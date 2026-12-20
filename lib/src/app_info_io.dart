/// The running app's package name and signing certificate, off the web —
/// not exported.
///
/// Imports `package_info_plus`, whose Linux code imports `dart:io`;
/// `app_identity.dart` reaches it only through a conditional import on
/// `dart.library.io`, so web builds (WASM among them) never see it.
library;

import 'package:package_info_plus/package_info_plus.dart';

/// The app's package name (Android) or bundle ID (iOS and macOS), and on
/// Android its `buildSignature`, read with `package_info_plus`.
Future<({String packageName, String buildSignature})> readAppInfo() async {
  final info = await PackageInfo.fromPlatform();
  return (packageName: info.packageName, buildSignature: info.buildSignature);
}

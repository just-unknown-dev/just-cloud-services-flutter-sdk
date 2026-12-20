/// The SDK's encrypted sessions on desktop and mobile — not exported.
///
/// Imports `dart:io` and `path_provider`; `session_store.dart` reaches it
/// only through a conditional import on `dart.library.io`, so web builds
/// never see it.
library;

import 'dart:io';

import 'package:just_storage/just_storage.dart';
import 'package:path_provider/path_provider.dart';

/// The folder, in the app's support directory, that holds the SDK's
/// `just_secure_storage.enc` and its key.
const sessionFolder = 'just_cloud_services';

/// The encrypted storage in `<application support>/just_cloud_services/`:
/// a file of the SDK's own, beside the one a game opens with
/// `JustStorage.encrypted()`, not in it.
Future<JustSecureStorage> openSessionStorage() async {
  final support = await getApplicationSupportDirectory();
  return JustStorage.encrypted(
    Directory('${support.path}${Platform.pathSeparator}$sessionFolder'),
  );
}

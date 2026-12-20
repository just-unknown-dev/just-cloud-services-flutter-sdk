/// The SDK's encrypted sessions on the web — not exported.
///
/// The web keeps sessions in `shared_preferences` by default; this is the
/// page's encrypted storage, for a game that gives `JustCloudAuthProvider`
/// an `EncryptedSessionStore` itself.
library;

import 'package:just_storage/just_storage.dart';

/// The page's encrypted storage.
Future<JustSecureStorage> openSessionStorage() => JustStorage.encrypted();

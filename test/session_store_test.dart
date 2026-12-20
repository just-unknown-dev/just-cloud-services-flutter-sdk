import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_cloud_services_flutter_sdk/just_cloud_services_flutter_sdk.dart';
import 'package:just_storage/just_storage.dart';

const key = 'just_cloud.dustline.session';
const session = '{"token":"session-token-1234567890","anonymous":true}';

void main() {
  late Directory dir;
  late MemorySessionStore old;

  EncryptedSessionStore store() => EncryptedSessionStore(
    open: () async => EncryptedFileStorage(dir),
    moveFrom: old,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('sessions_');
    old = MemorySessionStore();
  });

  tearDown(() => dir.deleteSync(recursive: true));

  group('defaultSessionStore', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      test('is encrypted on ${platform.name}', () {
        debugDefaultTargetPlatformOverride = platform;
        expect(defaultSessionStore(), isA<EncryptedSessionStore>());
      });
    }

    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    ]) {
      test('is shared_preferences on ${platform.name}', () {
        debugDefaultTargetPlatformOverride = platform;
        expect(defaultSessionStore(), isA<SharedPreferencesSessionStore>());
      });
    }
  });

  group('EncryptedSessionStore', () {
    test('keeps the session encrypted, and not in the old store', () async {
      await store().write(key, session);

      expect(await store().read(key), session);
      expect(old.values, isEmpty);
      final file = File(
        '${dir.path}${Platform.pathSeparator}${EncryptedFileStorage.fileName}',
      );
      expect(file.readAsStringSync(), isNot(contains('session-token')));
    });

    test('moves in a session an older SDK kept', () async {
      old.values[key] = session;

      expect(await store().read(key), session);
      expect(old.values, isEmpty);
      // Kept in the encrypted file now: read without the old store.
      final fresh = EncryptedSessionStore(
        open: () async => EncryptedFileStorage(dir),
        moveFrom: MemorySessionStore(),
      );
      expect(await fresh.read(key), session);
    });

    test('a write removes an older copy', () async {
      old.values[key] = 'older';

      await store().write(key, session);

      expect(old.values, isEmpty);
      expect(await store().read(key), session);
    });

    test('deletes from both', () async {
      final sessions = store();
      await sessions.write(key, session);
      old.values[key] = 'older';

      await sessions.delete(key);

      expect(old.values, isEmpty);
      expect(await store().read(key), isNull);
    });

    test('falls back to the old store when the file can’t open', () async {
      final broken = EncryptedSessionStore(
        open: () => Future.error(const FileSystemException('no folder')),
        moveFrom: old,
      );

      await broken.write(key, session);

      expect(old.values[key], session);
      expect(await broken.read(key), session);
      // Moved back in once the file works.
      expect(await store().read(key), session);
      expect(old.values, isEmpty);
    });

    test('a write that fails is read back, not the older copy', () async {
      final storage = _FailingWrites(EncryptedFileStorage(dir));
      final sessions = EncryptedSessionStore(
        open: () async => storage,
        moveFrom: old,
      );
      await sessions.write(key, 'first');

      storage.failing = true;
      await sessions.write(key, session);

      expect(await sessions.read(key), session);
    });

    test('starts the file over when its key is lost', () async {
      await store().write(key, 'lost');
      File('${dir.path}${Platform.pathSeparator}.storage.key').deleteSync();

      final sessions = store();
      expect(await sessions.read(key), isNull);
      await sessions.write(key, session);

      expect(await store().read(key), session);
      expect(old.values, isEmpty);
    });
  });
}

/// [inner], with writes that throw while [failing].
class _FailingWrites extends JustSecureStorage {
  _FailingWrites(this.inner);

  final JustSecureStorage inner;
  var failing = false;

  @override
  Future<String?> read(String key) => inner.read(key);

  @override
  Future<void> write(String key, String value) async {
    if (failing) throw const FileSystemException('disk full');
    await inner.write(key, value);
  }

  @override
  Future<void> delete(String key) => inner.delete(key);

  @override
  Future<void> clear() => inner.clear();

  @override
  Future<bool> containsKey(String key) => inner.containsKey(key);

  @override
  Future<Map<String, String>> readAll() => inner.readAll();

  @override
  Stream<String?> watch(String key) => inner.watch(key);

  @override
  Stream<StorageChange> get changes => inner.changes;
}

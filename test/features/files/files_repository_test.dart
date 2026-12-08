import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/platform/native_channel.dart';
import 'package:fotos/features/files/data/files_repository.dart';
import 'package:fotos/features/files/domain/file_entry.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late FilesRepository repo;

  FileEntry file(String dir, String name) {
    final File f = File(p.join(dir, name))..writeAsStringSync(name);
    return FileEntry(
      path: f.path,
      name: name,
      kind: kindOf(name, isDirectory: false),
      size: f.lengthSync(),
      modified: DateTime(2026, 11, 11),
    );
  }

  setUp(() {
    // Moves and copies ask Android to rescan; there is nothing to answer.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('my.minned.fotos/native'),
          (_) async => null,
        );
    root = Directory.systemTemp.createTempSync('fotos-files-');
    Directory(p.join(root.path, 'from')).createSync();
    Directory(p.join(root.path, 'other')).createSync();
    Directory(p.join(root.path, 'to')).createSync();
    repo = FilesRepository(NativeChannel());
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('namesIn lists every name, hidden ones too', () async {
    final String dir = p.join(root.path, 'from');
    file(dir, 'a.zip');
    file(dir, '.nomedia');
    expect(await repo.namesIn(dir), <String>{'a.zip', '.nomedia'});
  });
}

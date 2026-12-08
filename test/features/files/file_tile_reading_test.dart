import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/reading_progress.dart';
import 'package:fotos/features/files/domain/file_entry.dart';
import 'package:fotos/features/files/presentation/file_tile.dart';
import 'package:fotos/features/files/presentation/files_providers.dart';

class _Progress extends ReadingProgressNotifier {
  @override
  Future<Map<String, ChapterProgress>> build() async =>
      <String, ChapterProgress>{
        'comics/album/Haikyuu/Ch 001': ChapterProgress(
          page: 24,
          total: 25,
          read: true,
          at: DateTime(2026, 12, 8),
        ),
        'comics/album/Haikyuu/Ch 002': ChapterProgress(
          page: 4,
          total: 20,
          read: false,
          at: DateTime(2026, 12, 8),
        ),
      };
}

FileEntry _folder(String name) => FileEntry(
  path: '/storage/comics/album/Haikyuu/$name',
  name: name,
  kind: FileKind.folder,
  size: 0,
  modified: DateTime(2026, 12, 8),
);

void main() {
  testWidgets('in Files a finished chapter folder shows a tick, a started '
      'one its page, and an unopened one neither', (WidgetTester tester) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storageRootProvider.overrideWith((Ref ref) async => '/storage'),
          readingProgressProvider.overrideWith(_Progress.new),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Row(
              children: <Widget>[
                for (final String n in <String>['Ch 001', 'Ch 002', 'Ch 003'])
                  SizedBox(
                    width: 120,
                    child: FileTile(
                      entry: _folder(n),
                      onTap: () {},
                      onLongPress: () {},
                      onMore: () {},
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.checkmark_alt), findsOneWidget);
    expect(find.bySemanticsLabel('Ch 001, read'), findsOneWidget);
    expect(find.bySemanticsLabel('Ch 002, page 5 of 20'), findsOneWidget);
    expect(find.bySemanticsLabel('Ch 003'), findsOneWidget);
    semantics.dispose();
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:fotos/core/media/chapters.dart';
import 'package:fotos/core/media/reading_progress.dart';

void main() {
  const List<String> haikyuu = <String>[
    'Ch 010',
    'Ch 002',
    'Ch 001',
    'Extras',
    'Ch 2b',
  ];

  test('the next chapter is the next by number among names alike', () {
    expect(nextChapter(haikyuu, 'Ch 001'), 'Ch 002');
    expect(nextChapter(haikyuu, 'Ch 002'), 'Ch 010');
    expect(previousChapter(haikyuu, 'Ch 010'), 'Ch 002');
  });

  test('the first and last chapters have nothing before or after', () {
    expect(previousChapter(haikyuu, 'Ch 001'), isNull);
    expect(nextChapter(haikyuu, 'Ch 010'), isNull);
  });

  test('a folder named unlike the chapter is never next', () {
    expect(nextChapter(haikyuu, 'Extras'), isNull);
    expect(nextChapter(<String>['#1', 'Flash #2', '#3'], '#1'), '#3');
  });

  continueTests();

  test('a name with no number has no next', () {
    expect(nextChapter(<String>['Prologue', 'Epilogue'], 'Prologue'), isNull);
  });
}

ChapterProgress _p(int page, int total, int minute, {bool read = false}) =>
    ChapterProgress(
      page: page,
      total: total,
      read: read,
      at: DateTime(2026, 12, 8, 12, minute),
    );

void continueTests() {
  const List<String> names = <String>['Ch 001', 'Ch 002', 'Ch 003'];
  test('Continue reading opens the last chapter read at its page', () {
    final ({String folder, int page})? to = continueAt(
      <String, ChapterProgress>{
        'comics/Haikyuu/Ch 001': _p(24, 25, 0, read: true),
        'comics/Haikyuu/Ch 002': _p(11, 20, 5),
      },
      'comics/Haikyuu',
      names,
    );
    expect(to?.folder, 'comics/Haikyuu/Ch 002');
    expect(to?.page, 11);
  });

  test('after a finished chapter it opens the next one at the start', () {
    final ({String folder, int page})? to = continueAt(
      <String, ChapterProgress>{
        'comics/Haikyuu/Ch 002': _p(19, 20, 5, read: true),
      },
      'comics/Haikyuu',
      names,
    );
    expect(to?.folder, 'comics/Haikyuu/Ch 003');
    expect(to?.page, 0);
  });

  test('a next chapter already started opens at its own page', () {
    final ({String folder, int page})? to = continueAt(
      <String, ChapterProgress>{
        'comics/Haikyuu/Ch 001': _p(24, 25, 9, read: true),
        'comics/Haikyuu/Ch 002': _p(15, 25, 5),
      },
      'comics/Haikyuu',
      names,
    );
    expect(to?.folder, 'comics/Haikyuu/Ch 002');
    expect(to?.page, 15);
  });

  test('after a finished chapter it skips chapters already finished, as '
      'when an earlier chapter is read again', () {
    final ({String folder, int page})? to = continueAt(
      <String, ChapterProgress>{
        'comics/Haikyuu/Ch 001': _p(24, 25, 9, read: true),
        'comics/Haikyuu/Ch 002': _p(24, 25, 5, read: true),
      },
      'comics/Haikyuu',
      names,
    );
    expect(to?.folder, 'comics/Haikyuu/Ch 003');
    expect(to?.page, 0);
    expect(
      continueAt(
        <String, ChapterProgress>{
          'comics/Haikyuu/Ch 001': _p(24, 25, 9, read: true),
          'comics/Haikyuu/Ch 002': _p(24, 25, 5, read: true),
          'comics/Haikyuu/Ch 003': _p(19, 20, 1, read: true),
        },
        'comics/Haikyuu',
        names,
      ),
      isNull,
    );
  });

  test('nothing to continue before reading, or after the last chapter', () {
    expect(
      continueAt(const <String, ChapterProgress>{}, 'comics/Haikyuu', names),
      isNull,
    );
    expect(
      continueAt(
        <String, ChapterProgress>{
          'comics/Haikyuu/Ch 003': _p(19, 20, 5, read: true),
        },
        'comics/Haikyuu',
        names,
      ),
      isNull,
    );
  });
}

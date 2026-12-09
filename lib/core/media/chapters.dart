import '../format/natural_sort.dart';
import 'reading_progress.dart';

/// A chapter's name with each run of digits stood in for, so "Ch 038" and
/// "Ch 039" match and "Extras" or "Ch 2b" do not.
String _stem(String name) => name.replaceAll(RegExp(r'\d+'), '#');

/// [current]'s fellow chapters in [names] (its sibling folders), in
/// reading order: those named the same apart from their numbers. A name
/// with no number has none.
List<String> _series(List<String> names, String current) {
  final String stem = _stem(current);
  if (stem == current) return const <String>[];
  return <String>[
    for (final String n in names)
      if (_stem(n) == stem) n,
  ]..sort(naturalCompare);
}

/// The chapter after [current] among its sibling folders [names], or null
/// at the last one. Only a folder named the same apart from the number
/// counts, so one series never runs on into another.
String? nextChapter(List<String> names, String current) {
  final List<String> s = _series(names, current);
  final int i = s.indexOf(current);
  return i < 0 || i + 1 >= s.length ? null : s[i + 1];
}

/// The chapter before [current], by the same rule as [nextChapter].
String? previousChapter(List<String> names, String current) {
  final List<String> s = _series(names, current);
  final int i = s.indexOf(current);
  return i <= 0 ? null : s[i - 1];
}

/// Where Continue reading opens in [series] (a readingKey) whose chapters
/// are the folders [names]: the chapter read last at its page, or, once
/// that one is finished, the first chapter after it not yet finished,
/// where it was left (its first page if never opened). Null before any
/// chapter is read and when every chapter after it is finished.
({String folder, int page})? continueAt(
  Map<String, ChapterProgress> all,
  String series,
  List<String> names,
) {
  final String? last = lastReadIn(all, series);
  if (last == null) return null;
  final ChapterProgress p = all[last]!;
  if (!p.read) return (folder: last, page: p.page);
  // Rereading an earlier chapter must not send Continue reading back
  // through chapters already finished.
  String? next = last.substring(series.length + 1);
  while ((next = nextChapter(names, next!)) != null) {
    final ChapterProgress? started = all['$series/$next'];
    if (started == null || !started.read) {
      return (folder: '$series/$next', page: started?.page ?? 0);
    }
  }
  return null;
}

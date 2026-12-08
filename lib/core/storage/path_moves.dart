/// Where [path] is now after [moves] (old path to new, for files and
/// folders renamed or moved): its own new path, or its place inside a
/// moved folder; unchanged when nothing it sits in moved.
String movedPath(String path, Map<String, String> moves) {
  final String? own = moves[path];
  if (own != null) return own;
  // Walks up the folders above [path]; a moved one carries it along.
  for (int i = path.lastIndexOf('/'); i > 0; i = path.lastIndexOf('/', i - 1)) {
    final String? to = moves[path.substring(0, i)];
    if (to != null) return '$to${path.substring(i)}';
  }
  return path;
}

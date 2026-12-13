/// One unit of work assigned by the Java Coordinator.
///
/// The range is half-open: [start, end). This matches `HashCracker.crackRange`
/// and `ChunkManager` in the Java project.
class ChunkTask {
  const ChunkTask({
    required this.start,
    required this.end,
    required this.targetHash,
    required this.charset,
    required this.length,
  });

  final int start;
  final int end;
  final String targetHash;
  final String charset;
  final int length;

  int get size => end - start;

  /// The coordinator protocol has no chunk id, so the range identifies a chunk.
  String get id => '$start-$end';

  String get rangeLabel => '$start - $end';
}

/// Outcome of hashing one [ChunkTask].
class ChunkRunResult {
  const ChunkRunResult({
    required this.found,
    required this.password,
    required this.hashesComputed,
    required this.cancelled,
  });

  const ChunkRunResult.notFound(this.hashesComputed)
    : found = false,
      password = null,
      cancelled = false;

  const ChunkRunResult.found(this.password, this.hashesComputed)
    : found = true,
      cancelled = false;

  const ChunkRunResult.cancelled(this.hashesComputed)
    : found = false,
      password = null,
      cancelled = true;

  final bool found;
  final String? password;
  final int hashesComputed;
  final bool cancelled;
}

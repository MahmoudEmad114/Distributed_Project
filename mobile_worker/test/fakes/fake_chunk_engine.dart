import 'dart:async';

import 'package:mobile_worker/features/worker/data/datasources/hash_cracker_engine.dart';
import 'package:mobile_worker/features/worker/data/models/chunk.dart';

class FakeChunkEngine extends HashCrackerEngine {
  FakeChunkEngine({this.autoComplete = true}) : super(maxIsolates: 1);

  bool autoComplete;
  ChunkRunResult result = const ChunkRunResult.notFound(5);
  int processCalls = 0;
  int progressValue = 5;
  ChunkCancellation? lastCancellation;
  Completer<ChunkRunResult>? _pending;

  @override
  Future<ChunkRunResult> process(
    ChunkTask task, {
    required void Function(int hashesDone) onProgress,
    required ChunkCancellation cancellation,
  }) {
    processCalls++;
    lastCancellation = cancellation;
    onProgress(progressValue);

    if (autoComplete) {
      return Future<ChunkRunResult>.value(result);
    }

    final Completer<ChunkRunResult> completer = Completer<ChunkRunResult>();
    _pending = completer;
    cancellation.addListener(() {
      if (!completer.isCompleted) {
        completer.complete(const ChunkRunResult.cancelled(0));
      }
    });
    return completer.future;
  }

  void complete(ChunkRunResult value) {
    final Completer<ChunkRunResult>? pending = _pending;
    if (pending != null && !pending.isCompleted) {
      pending.complete(value);
    }
  }
}

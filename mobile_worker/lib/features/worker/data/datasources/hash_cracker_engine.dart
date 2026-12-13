import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import '../models/chunk.dart';
import 'keyspace_util.dart';

/// Cancellation signal shared by the Cubit and the hash engine.
///
/// The engine kills its isolates when [cancel] is called, so the UI isolate
/// never keeps working on a chunk that the coordinator aborted.
class ChunkCancellation {
  bool _cancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) {
      return;
    }
    _cancelled = true;
    final List<void Function()> listeners = List<void Function()>.of(
      _listeners,
    );
    _listeners.clear();
    for (final void Function() listener in listeners) {
      listener();
    }
  }

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

/// SHA-256 brute-force executor.
///
/// The chunk range is split exactly like `HashCracker.crackRange` in the Java
/// project, but each sub-range runs on a Dart isolate. The UI isolate only
/// aggregates progress and receives the final result.
class HashCrackerEngine {
  HashCrackerEngine({int? maxIsolates})
    : maxIsolates = maxIsolates ?? _defaultIsolateCount();

  final int maxIsolates;

  static int _defaultIsolateCount() {
    return Platform.numberOfProcessors.clamp(1, 4).toInt();
  }

  Future<ChunkRunResult> process(
    ChunkTask task, {
    required void Function(int hashesDone) onProgress,
    required ChunkCancellation cancellation,
  }) async {
    if (cancellation.isCancelled) {
      return const ChunkRunResult.cancelled(0);
    }

    final int rangeSize = task.size;
    if (rangeSize <= 0) {
      return const ChunkRunResult.notFound(0);
    }

    final int isolateCount = math.min(math.max(maxIsolates, 1), rangeSize);
    final int per =
        rangeSize ~/ isolateCount + (rangeSize % isolateCount == 0 ? 0 : 1);

    final ReceivePort receivePort = ReceivePort();
    final List<int> counts = List<int>.filled(isolateCount, 0);
    final List<Isolate> isolates = <Isolate>[];
    final Completer<ChunkRunResult> completer = Completer<ChunkRunResult>();

    int completedIsolates = 0;
    bool found = false;

    int totalHashes() => counts.fold(0, (int sum, int count) => sum + count);

    void complete(ChunkRunResult result) {
      if (!completer.isCompleted) {
        completer.complete(result);
      }
    }

    void killAll() {
      for (final Isolate isolate in isolates) {
        isolate.kill(priority: Isolate.immediate);
      }
    }

    void emitProgress() {
      if (!completer.isCompleted) {
        onProgress(totalHashes());
      }
    }

    final StreamSubscription<dynamic> subscription = receivePort.listen((
      dynamic message,
    ) {
      if (completer.isCompleted) {
        return;
      }

      if (message is _HashProgress) {
        counts[message.index] = message.count;
        emitProgress();
      } else if (message is _HashFound) {
        counts[message.index] = message.count;
        found = true;
        emitProgress();
        killAll();
        complete(ChunkRunResult.found(message.password, totalHashes()));
      } else if (message is _HashDone) {
        counts[message.index] = message.count;
        completedIsolates++;
        emitProgress();
        if (!found && completedIsolates >= isolateCount) {
          complete(ChunkRunResult.notFound(totalHashes()));
        }
      }
    });

    void onCancel() {
      if (!completer.isCompleted) {
        killAll();
        complete(ChunkRunResult.cancelled(totalHashes()));
      }
    }

    cancellation.addListener(onCancel);

    try {
      final List<Future<Isolate>> spawns = <Future<Isolate>>[];
      for (int t = 0; t < isolateCount; t++) {
        final int subStart = task.start + t * per;
        if (subStart >= task.end) {
          break;
        }
        final int subEnd = subStart + math.min(per, task.end - subStart);

        spawns.add(
          Isolate.spawn(
            _hashIsolate,
            _HashIsolateRequest(
              index: t,
              start: subStart,
              end: subEnd,
              targetHash: task.targetHash.toLowerCase(),
              charset: task.charset,
              length: task.length,
              sendPort: receivePort.sendPort,
            ),
          ),
        );
      }

      final List<Isolate> spawned = await Future.wait(spawns);
      if (completer.isCompleted) {
        for (final Isolate isolate in spawned) {
          isolate.kill(priority: Isolate.immediate);
        }
      } else {
        isolates.addAll(spawned);
      }

      return await completer.future;
    } finally {
      cancellation.removeListener(onCancel);
      await subscription.cancel();
      receivePort.close();
      killAll();
    }
  }
}

// ---------------------------------------------------------------------------
// Isolate-side code
// ---------------------------------------------------------------------------

class _HashIsolateRequest {
  const _HashIsolateRequest({
    required this.index,
    required this.start,
    required this.end,
    required this.targetHash,
    required this.charset,
    required this.length,
    required this.sendPort,
  });

  final int index;
  final int start;
  final int end;
  final String targetHash;
  final String charset;
  final int length;
  final SendPort sendPort;
}

class _HashProgress {
  const _HashProgress(this.index, this.count);

  final int index;
  final int count;
}

class _HashFound {
  const _HashFound(this.index, this.count, this.password);

  final int index;
  final int count;
  final String password;
}

class _HashDone {
  const _HashDone(this.index, this.count);

  final int index;
  final int count;
}

void _hashIsolate(_HashIsolateRequest request) {
  int localCount = 0;

  for (int i = request.start; i < request.end; i++) {
    if (localCount > 0 && (localCount & 0x3FFF) == 0) {
      request.sendPort.send(_HashProgress(request.index, localCount));
    }

    final String candidate = KeyspaceUtil.indexToString(
      i,
      request.charset,
      request.length,
    );
    final String digest = sha256.convert(utf8.encode(candidate)).toString();
    localCount++;

    if (digest == request.targetHash) {
      request.sendPort.send(_HashFound(request.index, localCount, candidate));
      return;
    }
  }

  request.sendPort.send(_HashDone(request.index, localCount));
}

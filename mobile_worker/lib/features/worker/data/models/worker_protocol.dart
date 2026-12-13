import '../datasources/keyspace_util.dart';
import 'chunk.dart';
import 'coordinator_event.dart';

/// Encoder/decoder for the existing `hashcracker.common.Protocol` line format.
///
/// No field names or message types are invented here: every value comes from
/// the Java `Protocol` class and the coordinator's actual switch statement.
abstract final class WorkerProtocol {
  static const String register = 'REGISTER';
  static const String requestChunk = 'REQUEST_CHUNK';
  static const String heartbeat = 'HEARTBEAT';
  static const String result = 'RESULT';
  static const String disconnect = 'DISCONNECT';

  static const String chunk = 'CHUNK';
  static const String registerOk = 'REGISTER_OK';
  static const String noMoreWork = 'NO_MORE_WORK';
  static const String searchComplete = 'SEARCH_COMPLETE';
  static const String abort = 'ABORT';

  static String buildRegister(String workerId, String hostname, int cores) {
    return <String>[register, workerId, hostname, cores.toString()].join('|');
  }

  static String buildRequestChunk() => requestChunk;

  static String buildHeartbeat(ChunkTask task, int hashesDone) {
    return <String>[
      heartbeat,
      task.start.toString(),
      task.end.toString(),
      hashesDone.toString(),
    ].join('|');
  }

  static String buildResult(ChunkTask task, ChunkRunResult runResult) {
    if (runResult.cancelled) {
      throw ArgumentError('A cancelled chunk must not be reported as complete');
    }

    if (runResult.found) {
      final String? password = runResult.password;
      if (password == null) {
        throw ArgumentError('A FOUND result must contain a password');
      }
      return <String>[
        result,
        task.start.toString(),
        task.end.toString(),
        'FOUND',
        password,
        runResult.hashesComputed.toString(),
      ].join('|');
    }

    return <String>[
      result,
      task.start.toString(),
      task.end.toString(),
      'NOT_FOUND',
      runResult.hashesComputed.toString(),
    ].join('|');
  }

  static String buildDisconnect() => disconnect;

  static CoordinatorEvent parseServerMessage(String line) {
    if (line.isEmpty) {
      return const ProtocolFailure('Received an empty coordinator message');
    }

    final List<String> parts = line.split('|');

    switch (parts[0]) {
      case registerOk:
        return const RegistrationAccepted();
      case chunk:
        return _parseChunk(parts);
      case noMoreWork:
        return const NoMoreWork();
      case searchComplete:
        return SearchCompleted(parts.length > 1 ? parts[1] : 'NOT_FOUND');
      case abort:
        return AbortRequested(parts.length > 1 ? parts[1] : null);
      default:
        return ProtocolFailure('Unknown coordinator message: ${parts[0]}');
    }
  }

  static CoordinatorEvent _parseChunk(List<String> parts) {
    if (parts.length < 6) {
      return const ProtocolFailure('CHUNK message is missing fields');
    }

    final int? start = int.tryParse(parts[1]);
    final int? end = int.tryParse(parts[2]);
    final String target = parts[3].toLowerCase();
    final String charset = parts[4];
    final int? length = int.tryParse(parts[5]);

    if (start == null || end == null || length == null) {
      return const ProtocolFailure(
        'CHUNK contains non-numeric range or length',
      );
    }
    if (start < 0 || end <= start) {
      return const ProtocolFailure('CHUNK has an invalid [start, end) range');
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(target)) {
      return const ProtocolFailure('CHUNK target is not a SHA-256 hex digest');
    }
    if (charset.isEmpty) {
      return const ProtocolFailure('CHUNK charset is empty');
    }
    if (length <= 0) {
      return const ProtocolFailure('CHUNK password length must be positive');
    }

    try {
      final int keyspace = KeyspaceUtil.keyspaceSize(charset, length);
      if (end > keyspace) {
        return ProtocolFailure(
          'CHUNK range $end exceeds the keyspace ($keyspace)',
        );
      }
    } on StateError catch (error) {
      return ProtocolFailure('CHUNK keyspace is invalid: ${error.message}');
    }

    return ChunkAssigned(
      ChunkTask(
        start: start,
        end: end,
        targetHash: target,
        charset: charset,
        length: length,
      ),
    );
  }
}

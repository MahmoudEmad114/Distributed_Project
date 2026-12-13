import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_worker/features/worker/data/models/chunk.dart';
import 'package:mobile_worker/features/worker/data/models/coordinator_event.dart';
import 'package:mobile_worker/features/worker/data/models/worker_protocol.dart';

void main() {
  const ChunkTask task = ChunkTask(
    start: 100,
    end: 200,
    targetHash:
        'ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2',
    charset: 'abcdefghijklmnopqrstuvwxyz0123456789',
    length: 5,
  );

  group('Protocol encoding', () {
    test('REGISTER matches the Java field order', () {
      expect(
        WorkerProtocol.buildRegister('mobile-android-abc', 'mobile-android', 4),
        'REGISTER|mobile-android-abc|mobile-android|4',
      );
    });

    test('HEARTBEAT uses start, end, hashesDone', () {
      expect(
        WorkerProtocol.buildHeartbeat(task, 1234),
        'HEARTBEAT|100|200|1234',
      );
    });

    test('FOUND result matches the Java format', () {
      expect(
        WorkerProtocol.buildResult(task, const ChunkRunResult.found('cab', 42)),
        'RESULT|100|200|FOUND|cab|42',
      );
    });

    test('NOT_FOUND result matches the Java format', () {
      expect(
        WorkerProtocol.buildResult(task, const ChunkRunResult.notFound(42)),
        'RESULT|100|200|NOT_FOUND|42',
      );
    });

    test('a cancelled result is never encoded as a completion', () {
      expect(
        () => WorkerProtocol.buildResult(
          task,
          const ChunkRunResult.cancelled(10),
        ),
        throwsArgumentError,
      );
    });
  });

  group('Server message parsing', () {
    test('parses REGISTER_OK', () {
      expect(
        WorkerProtocol.parseServerMessage('REGISTER_OK'),
        isA<RegistrationAccepted>(),
      );
    });

    test('parses CHUNK job configuration', () {
      final CoordinatorEvent event = WorkerProtocol.parseServerMessage(
        'CHUNK|10|20|ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2|abc|3',
      );

      expect(event, isA<ChunkAssigned>());
      final ChunkAssigned assigned = event as ChunkAssigned;
      expect(assigned.task.start, 10);
      expect(assigned.task.end, 20);
      expect(assigned.task.targetHash, startsWith('ed968e'));
      expect(assigned.task.charset, 'abc');
      expect(assigned.task.length, 3);
      expect(assigned.task.size, 10);
    });

    test('parses NO_MORE_WORK', () {
      expect(
        WorkerProtocol.parseServerMessage('NO_MORE_WORK'),
        isA<NoMoreWork>(),
      );
    });

    test('parses SEARCH_COMPLETE', () {
      final CoordinatorEvent event = WorkerProtocol.parseServerMessage(
        'SEARCH_COMPLETE|NOT_FOUND',
      );
      expect(event, isA<SearchCompleted>());
      expect((event as SearchCompleted).outcome, 'NOT_FOUND');
    });

    test('parses ABORT with a password', () {
      final CoordinatorEvent event = WorkerProtocol.parseServerMessage(
        'ABORT|secret',
      );
      expect(event, isA<AbortRequested>());
      expect((event as AbortRequested).password, 'secret');
    });

    test('rejects malformed and unsafe CHUNK messages', () {
      final List<String> invalid = <String>[
        'CHUNK|1|2',
        'CHUNK|10|5|ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2|abc|3',
        'CHUNK|0|5|not-a-hash|abc|3',
        'CHUNK|0|5|ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2||3',
        'CHUNK|0|5|ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2|abc|0',
        'CHUNK|0|28|ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2|abc|3',
      ];

      for (final String line in invalid) {
        expect(
          WorkerProtocol.parseServerMessage(line),
          isA<ProtocolFailure>(),
          reason: line,
        );
      }
    });

    test('reports unknown message types instead of failing silently', () {
      expect(
        WorkerProtocol.parseServerMessage('SOMETHING_NEW|1'),
        isA<ProtocolFailure>(),
      );
      expect(WorkerProtocol.parseServerMessage(''), isA<ProtocolFailure>());
    });
  });
}

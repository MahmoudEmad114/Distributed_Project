import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_worker/features/worker/data/datasources/hash_cracker_engine.dart';
import 'package:mobile_worker/features/worker/data/datasources/worker_socket_datasource.dart';
import 'package:mobile_worker/features/worker/data/models/chunk.dart';
import 'package:mobile_worker/features/worker/data/models/coordinator_event.dart';
import 'package:mobile_worker/features/worker/data/worker_repository.dart';

/// End-to-end check against a real Java Coordinator.
///
/// Start the coordinator first, then run:
///   $env:HASHCRACKER_WS_HOST='127.0.0.1'
///   $env:HASHCRACKER_WS_PORT='5001'
///   flutter test test/integration/coordinator_ws_integration_test.dart
///
/// The coordinator should use a small demo keyspace (the test does not assume
/// a password; it accepts FOUND, ABORT or a cluster-wide NOT_FOUND).
void main() {
  final String? host = Platform.environment['HASHCRACKER_WS_HOST'];
  final int port =
      int.tryParse(Platform.environment['HASHCRACKER_WS_PORT'] ?? '') ?? 5001;

  test(
    'mobile transport registers, receives chunks and reports results',
    () async {
      final WorkerSocketDataSource socket = WorkerSocketDataSource();
      final WorkerRepository repository = WorkerRepository(socket);
      final HashCrackerEngine engine = HashCrackerEngine(maxIsolates: 2);
      final Completer<String> finalResult = Completer<String>();

      bool busy = false;
      int chunksProcessed = 0;

      Future<void> handleChunk(ChunkTask task) async {
        if (busy) {
          return;
        }
        busy = true;
        chunksProcessed++;

        final result = await engine.process(
          task,
          onProgress: (_) {},
          cancellation: ChunkCancellation(),
        );

        if (result.cancelled) {
          busy = false;
          return;
        }

        repository.reportResult(task: task, result: result);
        busy = false;

        if (result.found) {
          if (!finalResult.isCompleted) {
            finalResult.complete('FOUND:${result.password}');
          }
        } else {
          Timer(const Duration(milliseconds: 50), repository.requestChunk);
        }
      }

      final StreamSubscription<CoordinatorEvent>
      subscription = repository.events.listen((CoordinatorEvent event) {
        switch (event) {
          case RegistrationAccepted():
            break;
          case ChunkAssigned(:final ChunkTask task):
            unawaited(handleChunk(task));
          case NoMoreWork():
            if (!busy) {
              Timer(const Duration(milliseconds: 100), repository.requestChunk);
            }
          case SearchCompleted(:final String outcome):
            if (!finalResult.isCompleted) {
              finalResult.complete('COMPLETE:$outcome');
            }
          case AbortRequested(:final String? password):
            if (!finalResult.isCompleted) {
              finalResult.complete('ABORT:${password ?? ''}');
            }
          case ServerDisconnected(:final String reason):
            if (!finalResult.isCompleted) {
              finalResult.completeError(StateError('Disconnected: $reason'));
            }
          case ProtocolFailure(:final String message):
            if (!finalResult.isCompleted) {
              finalResult.completeError(
                StateError('Protocol failure: $message'),
              );
            }
        }
      });

      try {
        await repository.connect(host: host!, port: port);
        await repository.register(
          workerId:
              'mobile-integration-${DateTime.now().millisecondsSinceEpoch}',
          hostname: 'mobile-integration-test',
          cores: 2,
        );
        repository.requestChunk();

        final String result = await finalResult.future.timeout(
          const Duration(seconds: 60),
        );

        if (!result.startsWith('ABORT:')) {
          expect(chunksProcessed, greaterThan(0));
        }
        expect(
          result,
          anyOf(
            startsWith('FOUND:'),
            startsWith('ABORT:'),
            startsWith('COMPLETE:'),
          ),
        );
      } finally {
        await subscription.cancel();
        await repository.dispose();
      }
    },
    skip: host == null
        ? 'Set HASHCRACKER_WS_HOST (and optionally HASHCRACKER_WS_PORT) to run '
              'against a live Java Coordinator.'
        : false,
    timeout: const Timeout(Duration(seconds: 90)),
  );
}

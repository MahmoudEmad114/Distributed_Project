import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_worker/features/worker/data/datasources/hash_cracker_engine.dart';
import 'package:mobile_worker/features/worker/data/datasources/worker_socket_datasource.dart';
import 'package:mobile_worker/features/worker/data/worker_repository.dart';
import 'package:mobile_worker/features/worker/logic/worker_cubit.dart';
import 'package:mobile_worker/features/worker/logic/worker_state.dart';

/// Full mobile-worker flow against a real coordinator: repository + Cubit +
/// isolate hash engine. Skipped unless HASHCRACKER_WS_HOST is set.
void main() {
  final String? host = Platform.environment['HASHCRACKER_WS_HOST'];
  final int port =
      int.tryParse(Platform.environment['HASHCRACKER_WS_PORT'] ?? '') ?? 5001;

  test(
    'Cubit connects, works and reaches a final state',
    () async {
      final WorkerSocketDataSource socket = WorkerSocketDataSource();
      final WorkerRepository repository = WorkerRepository(socket);
      final WorkerCubit cubit = WorkerCubit(
        repository,
        HashCrackerEngine(maxIsolates: 2),
      );

      final Completer<WorkerState> finalState = Completer<WorkerState>();
      final StreamSubscription<WorkerState> subscription = cubit.stream.listen((
        WorkerState state,
      ) {
        if (!finalState.isCompleted &&
            (state.status == WorkerStatus.completed ||
                state.status == WorkerStatus.cancelled)) {
          finalState.complete(state);
        }
        if (!finalState.isCompleted && state.status == WorkerStatus.error) {
          finalState.completeError(
            StateError('Worker error: ${state.errorMessage}'),
          );
        }
      });

      try {
        await cubit.connect(host: host!, port: port);
        final WorkerState state = await finalState.future.timeout(
          const Duration(seconds: 60),
        );

        expect(
          state.status,
          anyOf(WorkerStatus.completed, WorkerStatus.cancelled),
        );
        expect(state.workerId, isNotNull);
      } finally {
        await subscription.cancel();
        await cubit.disconnect();
        await cubit.close();
      }
    },
    skip: host == null
        ? 'Set HASHCRACKER_WS_HOST (and optionally HASHCRACKER_WS_PORT) to run '
              'against a live Java Coordinator.'
        : false,
    timeout: const Timeout(Duration(seconds: 90)),
  );
}

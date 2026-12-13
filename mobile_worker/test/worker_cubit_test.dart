import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_worker/features/worker/data/models/chunk.dart';
import 'package:mobile_worker/features/worker/data/models/coordinator_event.dart';
import 'package:mobile_worker/features/worker/logic/worker_cubit.dart';
import 'package:mobile_worker/features/worker/logic/worker_state.dart';

import 'fakes/fake_chunk_engine.dart';
import 'fakes/fake_worker_repository.dart';
import 'fakes/test_cubit_factory.dart';

const ChunkTask task = ChunkTask(
  start: 0,
  end: 27,
  targetHash:
      '6548d955790a22925c1e23508ec4e2bffb8e45d80261b4b2c1f9d8c9b0d152b6',
  charset: 'abc',
  length: 3,
);

Future<void> settle([int milliseconds = 20]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  late FakeWorkerRepository repository;
  late FakeChunkEngine engine;
  late WorkerCubit cubit;

  setUp(() {
    repository = FakeWorkerRepository();
    engine = FakeChunkEngine();
    cubit = buildTestCubit(repository: repository, engine: engine);
  });

  tearDown(() async {
    await cubit.close();
  });

  test('connect registers and requests work', () async {
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    final WorkerState state = cubit.state;
    expect(state.status, WorkerStatus.connected);
    expect(state.isConnected, isTrue);
    expect(state.workerId, startsWith('mobile-'));
    expect(repository.host, '127.0.0.1');
    expect(repository.port, 5001);
    expect(repository.workerId, state.workerId);
    expect(repository.registerCalls, 1);
    expect(repository.requestChunkCalls, 1);
  });

  test(
    'connection moves through connecting, registering and connected',
    () async {
      final List<WorkerStatus> statuses = <WorkerStatus>[];
      final StreamSubscription<WorkerState> subscription = cubit.stream.listen(
        (WorkerState state) => statuses.add(state.status),
      );
      addTearDown(subscription.cancel);

      await cubit.connect(host: '127.0.0.1', port: 5001);
      await settle();

      expect(statuses, contains(WorkerStatus.connecting));
      expect(statuses, contains(WorkerStatus.registering));
      expect(statuses.last, WorkerStatus.connected);
    },
  );

  test('empty host and invalid port are rejected before connecting', () async {
    await cubit.connect(host: '  ', port: 5001);
    expect(cubit.state.status, WorkerStatus.error);
    expect(cubit.state.errorMessage, contains('IP address'));

    await cubit.connect(host: '127.0.0.1', port: 70000);
    expect(cubit.state.status, WorkerStatus.error);
    expect(cubit.state.errorMessage, contains('between 1 and 65535'));
    expect(repository.connectCalls, 0);
  });

  test(
    'a hanging handshake times out and returns to a retryable error',
    () async {
      cubit = buildTestCubit(
        repository: repository,
        engine: engine,
        connectionTimeout: const Duration(milliseconds: 80),
      );
      repository.connectGate = Completer<void>();

      await cubit.connect(host: '127.0.0.1', port: 5001);

      expect(cubit.state.status, WorkerStatus.error);
      expect(cubit.state.isConnected, isFalse);
      expect(cubit.state.errorMessage, contains('Timed out'));
      expect(cubit.state.host, '127.0.0.1');
      expect(cubit.state.port, 5001);
      expect(repository.disconnectCalls, 1);
    },
  );

  test(
    'a registration timeout closes the connection and reports the stage',
    () async {
      cubit = buildTestCubit(
        repository: repository,
        engine: engine,
        registrationTimeout: const Duration(milliseconds: 80),
      );
      repository.registerGate = Completer<void>();

      await cubit.connect(host: '127.0.0.1', port: 5001);

      expect(cubit.state.status, WorkerStatus.error);
      expect(cubit.state.isConnected, isFalse);
      expect(cubit.state.errorMessage, contains('acknowledge registration'));
      expect(repository.registerCalls, 1);
      expect(repository.disconnectCalls, 1);
    },
  );

  test('registration failures become a connection error', () async {
    repository.registerError = StateError('Coordinator rejected registration');

    await cubit.connect(host: '127.0.0.1', port: 5001);

    expect(cubit.state.status, WorkerStatus.error);
    expect(cubit.state.isConnected, isFalse);
    expect(cubit.state.errorMessage, contains('Coordinator rejected'));
    expect(repository.disconnectCalls, 1);
  });

  test('connection failures become an error state', () async {
    repository.connectError = Exception('connection refused');

    await cubit.connect(host: '127.0.0.1', port: 5001);

    expect(cubit.state.status, WorkerStatus.error);
    expect(cubit.state.isConnected, isFalse);
    expect(cubit.state.errorMessage, contains('connection refused'));
  });

  test(
    'duplicate connect attempts are ignored while an attempt is running',
    () async {
      repository.connectGate = Completer<void>();

      final Future<void> first = cubit.connect(host: '127.0.0.1', port: 5001);
      await settle();
      await cubit.connect(host: '127.0.0.1', port: 5001);

      expect(repository.connectCalls, 1);

      repository.connectGate!.complete();
      await first;
      await settle();
      expect(cubit.state.status, WorkerStatus.connected);
    },
  );

  test('an unexpected idle disconnect reconnects automatically', () async {
    cubit = buildTestCubit(
      repository: repository,
      engine: engine,
      reconnectDelays: const <Duration>[
        Duration(milliseconds: 10),
        Duration(milliseconds: 10),
      ],
    );
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    repository.emit(const ServerDisconnected('Coordinator went away'));
    await settle(80);

    expect(cubit.state.status, WorkerStatus.connected);
    expect(repository.connectCalls, 2);
    expect(repository.registerCalls, 2);
  });

  test('a disconnect while working is not restarted automatically', () async {
    engine.autoComplete = false;
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    repository.emit(const ChunkAssigned(task));
    await settle();
    expect(cubit.state.status, WorkerStatus.working);

    repository.emit(const ServerDisconnected('Network lost'));
    await settle(80);

    expect(cubit.state.status, WorkerStatus.error);
    expect(cubit.state.isConnected, isFalse);
    expect(cubit.state.errorMessage, contains('lease timeout'));
    expect(engine.lastCancellation!.isCancelled, isTrue);
    expect(repository.connectCalls, 1);
  });

  test('reconnect attempts stop after the configured limit', () async {
    cubit = buildTestCubit(
      repository: repository,
      engine: engine,
      reconnectDelays: const <Duration>[
        Duration(milliseconds: 10),
        Duration(milliseconds: 10),
      ],
    );
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();
    repository.connectError = Exception('refused');

    repository.emit(const ServerDisconnected('Coordinator went away'));
    await settle(120);

    expect(cubit.state.status, WorkerStatus.error);
    expect(cubit.state.errorMessage, contains('Could not reconnect after 2'));
    expect(repository.connectCalls, 3);
  });

  test('manual disconnect cancels a pending reconnect', () async {
    cubit = buildTestCubit(
      repository: repository,
      engine: engine,
      reconnectDelays: const <Duration>[
        Duration(milliseconds: 40),
        Duration(milliseconds: 40),
      ],
    );
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    repository.emit(const ServerDisconnected('Coordinator went away'));
    await settle(5);
    expect(cubit.state.status, WorkerStatus.reconnecting);

    await cubit.disconnect();
    await settle(80);

    expect(cubit.state.status, WorkerStatus.disconnected);
    expect(repository.connectCalls, 1);
  });

  test('a disconnect after a completed search does not reconnect', () async {
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    repository.emit(const SearchCompleted('NOT_FOUND'));
    await settle();
    repository.emit(const ServerDisconnected('Coordinator closed'));
    await settle(40);

    expect(cubit.state.status, WorkerStatus.completed);
    expect(cubit.state.isConnected, isFalse);
    expect(repository.connectCalls, 1);
  });

  test('a found chunk is reported exactly once', () async {
    engine.autoComplete = false;
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    repository.emit(const ChunkAssigned(task));
    await settle();
    expect(cubit.state.status, WorkerStatus.working);
    expect(cubit.state.chunk, task);

    engine.complete(const ChunkRunResult.found('cab', 21));
    await settle();

    expect(cubit.state.status, WorkerStatus.completed);
    expect(cubit.state.foundPassword, 'cab');
    expect(cubit.state.progress, 1);
    expect(repository.reportedTask, task);
    expect(repository.reportedResult!.found, isTrue);
    expect(repository.reportedResult!.password, 'cab');
  });

  test('an exhausted chunk reports NOT_FOUND and requests more work', () async {
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();
    final int before = repository.requestChunkCalls;

    repository.emit(const ChunkAssigned(task));
    await settle();
    expect(cubit.state.status, WorkerStatus.idle);
    expect(repository.reportedResult, isNotNull);
    expect(repository.reportedResult!.found, isFalse);

    // The next REQUEST_CHUNK is deliberately delayed to avoid a hot loop.
    await Future<void>.delayed(const Duration(milliseconds: 320));
    expect(repository.requestChunkCalls, before + 1);
  });

  test('ABORT cancels the active chunk without reporting it', () async {
    engine.autoComplete = false;
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    repository.emit(const ChunkAssigned(task));
    await settle();
    expect(cubit.state.status, WorkerStatus.working);

    repository.emit(const AbortRequested('cab'));
    await settle();

    expect(cubit.state.status, WorkerStatus.cancelled);
    expect(engine.lastCancellation!.isCancelled, isTrue);
    expect(repository.reportedResult, isNull);
  });

  test('duplicate chunks are ignored while one is running', () async {
    engine.autoComplete = false;
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    repository.emit(const ChunkAssigned(task));
    await settle();
    repository.emit(
      const ChunkAssigned(
        ChunkTask(
          start: 27,
          end: 54,
          targetHash: 'ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2',
          charset: 'abc',
          length: 3,
        ),
      ),
    );
    await settle();

    expect(engine.processCalls, 1);
    expect(cubit.state.chunk, task);
    expect(cubit.state.activity.first.message, contains('Ignored duplicate'));
  });

  test('sends periodic heartbeats while a chunk is active', () async {
    engine.autoComplete = false;
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    repository.emit(const ChunkAssigned(task));
    await settle();
    expect(cubit.state.status, WorkerStatus.working);

    await Future<void>.delayed(const Duration(milliseconds: 1200));

    expect(repository.heartbeats, isNotEmpty);
    expect(repository.heartbeats.last.task, task);
    expect(repository.heartbeats.last.hashesDone, engine.progressValue);
  });

  test('SEARCH_COMPLETE ends the session cleanly', () async {
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    repository.emit(const SearchCompleted('NOT_FOUND'));
    await settle();

    expect(cubit.state.status, WorkerStatus.completed);
    expect(cubit.state.foundPassword, isNull);
    expect(cubit.state.isConnected, isTrue);
  });

  test('disconnect sends DISCONNECT through the repository', () async {
    await cubit.connect(host: '127.0.0.1', port: 5001);
    await settle();

    await cubit.disconnect();

    expect(repository.disconnectCalls, 1);
    expect(cubit.state.status, WorkerStatus.disconnected);
    expect(cubit.state.isConnected, isFalse);
  });
}

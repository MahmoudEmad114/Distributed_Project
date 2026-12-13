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

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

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
    expect(repository.requestChunkCalls, 1);
  });

  test('connection failures become an error state', () async {
    repository.connectError = Exception('connection refused');

    await cubit.connect(host: '127.0.0.1', port: 5001);

    expect(cubit.state.status, WorkerStatus.error);
    expect(cubit.state.isConnected, isFalse);
    expect(cubit.state.errorMessage, contains('connection refused'));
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

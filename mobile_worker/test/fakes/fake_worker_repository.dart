import 'dart:async';

import 'package:mobile_worker/features/worker/data/datasources/worker_socket_datasource.dart';
import 'package:mobile_worker/features/worker/data/models/chunk.dart';
import 'package:mobile_worker/features/worker/data/models/coordinator_event.dart';
import 'package:mobile_worker/features/worker/data/worker_repository.dart';

class FakeWorkerRepository extends WorkerRepository {
  FakeWorkerRepository() : super(WorkerSocketDataSource());

  final StreamController<CoordinatorEvent> _events =
      StreamController<CoordinatorEvent>.broadcast();

  String? host;
  int? port;
  String? workerId;
  String? hostname;
  int? cores;
  Object? connectError;
  Object? registerError;
  Completer<void>? connectGate;
  Completer<void>? registerGate;
  bool connected = false;
  int connectCalls = 0;
  int registerCalls = 0;
  int requestChunkCalls = 0;
  int disconnectCalls = 0;
  bool disposed = false;
  final List<({ChunkTask task, int hashesDone})> heartbeats =
      <({ChunkTask task, int hashesDone})>[];
  ChunkTask? reportedTask;
  ChunkRunResult? reportedResult;

  @override
  Stream<CoordinatorEvent> get events => _events.stream;

  @override
  Future<void> connect({required String host, required int port}) async {
    connectCalls++;
    final Completer<void>? gate = connectGate;
    if (gate != null) {
      await gate.future;
    }
    if (connectError != null) {
      throw connectError!;
    }
    this.host = host;
    this.port = port;
    connected = true;
  }

  @override
  Future<void> register({
    required String workerId,
    required String hostname,
    required int cores,
  }) async {
    registerCalls++;
    final Completer<void>? gate = registerGate;
    if (gate != null) {
      await gate.future;
    }
    if (registerError != null) {
      throw registerError!;
    }
    this.workerId = workerId;
    this.hostname = hostname;
    this.cores = cores;
  }

  @override
  void requestChunk() {
    requestChunkCalls++;
  }

  @override
  void sendHeartbeat({required ChunkTask task, required int hashesDone}) {
    heartbeats.add((task: task, hashesDone: hashesDone));
  }

  @override
  void reportResult({required ChunkTask task, required ChunkRunResult result}) {
    if (result.cancelled) {
      throw StateError('Cancelled result must not be reported');
    }
    reportedTask = task;
    reportedResult = result;
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls++;
    connected = false;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    connected = false;
    await _events.close();
  }

  void emit(CoordinatorEvent event) {
    _events.add(event);
  }
}

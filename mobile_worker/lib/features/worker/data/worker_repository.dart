import 'dart:async';

import 'datasources/worker_socket_datasource.dart';
import 'models/chunk.dart';
import 'models/coordinator_event.dart';
import 'models/worker_protocol.dart';

/// Connects the WebSocket transport to the coordinator protocol and exposes
/// typed events to the Cubit.
class WorkerRepository {
  WorkerRepository(this._socket);

  final WorkerSocketDataSource _socket;
  final StreamController<CoordinatorEvent> _events =
      StreamController<CoordinatorEvent>.broadcast();

  StreamSubscription<String>? _subscription;
  bool _disconnectNotified = false;

  Stream<CoordinatorEvent> get events => _events.stream;

  Future<void> connect({
    required String host,
    required int port,
    required String workerId,
    required String hostname,
    required int cores,
  }) async {
    if (_socket.isConnected) {
      throw StateError('The worker is already connected');
    }

    await _subscription?.cancel();
    _subscription = null;

    await _socket.connect(host: host, port: port);

    _disconnectNotified = false;
    _subscription = _socket.messages.listen(
      _onLine,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: false,
    );

    _socket.sendLine(WorkerProtocol.buildRegister(workerId, hostname, cores));
  }

  void requestChunk() {
    _socket.sendLine(WorkerProtocol.buildRequestChunk());
  }

  void sendHeartbeat({required ChunkTask task, required int hashesDone}) {
    _socket.sendLine(WorkerProtocol.buildHeartbeat(task, hashesDone));
  }

  void reportResult({required ChunkTask task, required ChunkRunResult result}) {
    _socket.sendLine(WorkerProtocol.buildResult(task, result));
  }

  Future<void> disconnect() async {
    if (!_socket.isConnected) {
      return;
    }

    try {
      _socket.sendLine(WorkerProtocol.buildDisconnect());
    } catch (_) {
      // The socket may already be gone; still clean up below.
    }

    await _subscription?.cancel();
    _subscription = null;
    await _socket.close();
  }

  Future<void> dispose() async {
    await disconnect();
    if (!_events.isClosed) {
      await _events.close();
    }
  }

  void _onLine(String line) {
    try {
      _events.add(WorkerProtocol.parseServerMessage(line));
    } catch (error) {
      _events.add(ProtocolFailure('Malformed coordinator message: $error'));
    }
  }

  void _onError(Object error, StackTrace stackTrace) {
    _notifyDisconnected(error.toString());
  }

  void _onDone() {
    _notifyDisconnected('Coordinator closed the connection');
  }

  void _notifyDisconnected(String reason) {
    if (_disconnectNotified) {
      return;
    }
    _disconnectNotified = true;
    _events.add(ServerDisconnected(reason));
  }
}

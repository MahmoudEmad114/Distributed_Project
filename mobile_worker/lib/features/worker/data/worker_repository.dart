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
  final List<CoordinatorEvent> _pendingEvents = <CoordinatorEvent>[];

  StreamSubscription<String>? _subscription;
  Completer<void>? _registration;
  bool _registered = false;
  bool _disconnectNotified = false;

  Stream<CoordinatorEvent> get events => _events.stream;

  Future<void> connect({required String host, required int port}) async {
    if (_socket.isConnected) {
      throw StateError('The worker is already connected');
    }

    await _subscription?.cancel();
    _subscription = null;

    _registered = false;
    _pendingEvents.clear();
    await _socket.connect(host: host, port: port);

    _disconnectNotified = false;
    _subscription = _socket.messages.listen(
      _onLine,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: false,
    );
  }

  Future<void> register({
    required String workerId,
    required String hostname,
    required int cores,
  }) async {
    if (_registration != null) {
      throw StateError('Registration is already in progress');
    }

    final Completer<void> completer = Completer<void>();
    _registration = completer;
    try {
      _socket.sendLine(WorkerProtocol.buildRegister(workerId, hostname, cores));
      await completer.future;
    } finally {
      if (identical(_registration, completer)) {
        _registration = null;
      }
    }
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
    final Completer<void>? pending = _registration;
    _registration = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(StateError('Disconnected before registration'));
    }

    _registered = false;
    _pendingEvents.clear();

    try {
      if (_socket.isConnected) {
        _socket.sendLine(WorkerProtocol.buildDisconnect());
      }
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
    CoordinatorEvent event;
    try {
      event = WorkerProtocol.parseServerMessage(line);
    } catch (error) {
      event = ProtocolFailure('Malformed coordinator message: $error');
    }

    if (event is RegistrationAccepted) {
      _acceptRegistration();
      return;
    }

    if (!_registered) {
      _pendingEvents.add(event);
      return;
    }

    _events.add(event);
  }

  void _acceptRegistration() {
    final Completer<void>? pending = _registration;
    if (pending == null || pending.isCompleted) {
      return;
    }

    _registered = true;
    pending.complete();

    for (final CoordinatorEvent event in _pendingEvents) {
      _events.add(event);
    }
    _pendingEvents.clear();
  }

  void _onError(Object error, StackTrace stackTrace) {
    _notifyDisconnected(error.toString());
  }

  void _onDone() {
    _notifyDisconnected('Coordinator closed the connection');
  }

  void _notifyDisconnected(String reason) {
    final Completer<void>? pending = _registration;
    if (pending != null && !pending.isCompleted) {
      _registration = null;
      _registered = false;
      _pendingEvents.clear();
      pending.completeError(StateError(reason));
      return;
    }

    if (_disconnectNotified) {
      return;
    }
    _disconnectNotified = true;
    _registered = false;
    _events.add(ServerDisconnected(reason));
  }
}

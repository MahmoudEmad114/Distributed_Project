// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/formatters.dart';
import '../data/datasources/hash_cracker_engine.dart';
import '../data/models/chunk.dart';
import '../data/models/coordinator_event.dart';
import '../data/worker_repository.dart';
import 'worker_state.dart';

/// Coordinates the mobile worker: connection lifecycle, chunk execution,
/// heartbeats, results and cancellation.
class WorkerCubit extends Cubit<WorkerState> {
  WorkerCubit(
    this._repository,
    this._engine, {
    Duration connectionTimeout = AppConstants.connectionTimeout,
    Duration registrationTimeout = AppConstants.registrationTimeout,
    List<Duration> reconnectDelays = AppConstants.reconnectDelays,
  }) : _connectionTimeout = connectionTimeout,
       _registrationTimeout = registrationTimeout,
       _reconnectDelays = List<Duration>.unmodifiable(reconnectDelays),
       super(const WorkerState.initial());

  final WorkerRepository _repository;
  final HashCrackerEngine _engine;
  final Duration _connectionTimeout;
  final Duration _registrationTimeout;
  final List<Duration> _reconnectDelays;

  StreamSubscription<CoordinatorEvent>? _eventSubscription;
  Timer? _heartbeatTimer;
  Timer? _requestTimer;
  Timer? _reconnectTimer;
  ChunkCancellation? _cancellation;
  ChunkTask? _activeTask;
  Stopwatch? _chunkStopwatch;
  DateTime _lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);
  final List<CoordinatorEvent> _pendingEvents = <CoordinatorEvent>[];

  bool _searchFinished = false;
  bool _attemptInProgress = false;
  bool _manualDisconnect = false;
  int _attemptId = 0;
  int _reconnectAttempt = 0;
  String? _workerId;
  int _cores = 1;

  Future<void> connect({required String host, required int port}) async {
    if (_attemptInProgress || state.isConnected) {
      return;
    }

    final String cleanHost = host.trim();

    if (cleanHost.isEmpty) {
      _emitConnectionError(
        'Enter the coordinator IP address or hostname.',
        cleanHost,
        port,
      );
      return;
    }
    if (port < 1 || port > 65535) {
      _emitConnectionError(
        'The port must be between 1 and 65535.',
        cleanHost,
        port,
      );
      return;
    }

    _manualDisconnect = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempt = 0;
    _workerId = _newWorkerId();
    _cores = Platform.numberOfProcessors.clamp(1, 8).toInt();

    await _attempt(host: cleanHost, port: port, reconnect: false);
  }

  Future<void> _attempt({
    required String host,
    required int port,
    required bool reconnect,
  }) async {
    final int attemptId = ++_attemptId;
    _attemptInProgress = true;
    _searchFinished = false;
    _pendingEvents.clear();
    _cancelActive();
    _stopTimers();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    await _eventSubscription?.cancel();
    _eventSubscription = null;

    if (isClosed) {
      return;
    }

    final String workerId = _workerId ?? _newWorkerId();
    _workerId = workerId;

    _log(
      '${reconnect ? 'Reconnecting' : 'Connecting'} to ws://$host:$port/ '
      'as $workerId',
    );

    emit(
      WorkerState.initial().copyWith(
        status: reconnect ? WorkerStatus.reconnecting : WorkerStatus.connecting,
        host: host,
        port: port,
        cores: _cores,
        workerId: workerId,
        activity: <ActivityEntry>[
          ActivityEntry.now(
            '${reconnect ? 'Reconnecting' : 'Connecting'} to '
            'ws://$host:$port/...',
          ),
        ],
      ),
    );

    _eventSubscription = _repository.events.listen(
      _onCoordinatorEvent,
      onError: (Object error, StackTrace stackTrace) {
        _onCoordinatorEvent(
          ServerDisconnected(
            'Connection stream error: ${_friendlyError(error)}',
          ),
        );
      },
    );

    try {
      await _repository
          .connect(host: host, port: port)
          .timeout(_connectionTimeout);
    } catch (error) {
      if (attemptId != _attemptId || isClosed) {
        return;
      }
      await _handleAttemptFailure(
        error,
        host: host,
        port: port,
        reconnect: reconnect,
        stage: 'connection',
      );
      return;
    }

    if (attemptId != _attemptId || isClosed) {
      return;
    }

    emit(
      state.copyWith(
        status: reconnect
            ? WorkerStatus.reconnecting
            : WorkerStatus.registering,
        activity: _withActivity(
          'WebSocket connected; registering as $workerId...',
        ),
      ),
    );

    try {
      await _repository
          .register(
            workerId: workerId,
            hostname: 'mobile-${Platform.operatingSystem}',
            cores: _cores,
          )
          .timeout(_registrationTimeout);
    } catch (error) {
      if (attemptId != _attemptId || isClosed) {
        return;
      }
      await _handleAttemptFailure(
        error,
        host: host,
        port: port,
        reconnect: reconnect,
        stage: 'registration',
      );
      return;
    }

    if (attemptId != _attemptId || isClosed) {
      return;
    }

    _attemptInProgress = false;
    _reconnectAttempt = 0;
    _log('Registered with coordinator as $workerId');

    emit(
      state.copyWith(
        status: WorkerStatus.connected,
        isConnected: true,
        workerId: workerId,
        cores: _cores,
        connectedAt: DateTime.now(),
        errorMessage: null,
        activity: _withActivity('Registered with coordinator as $workerId'),
      ),
    );

    _flushPendingEvents();
    _requestChunkSoon();
  }

  Future<void> _handleAttemptFailure(
    Object error, {
    required String host,
    required int port,
    required bool reconnect,
    required String stage,
  }) async {
    _attemptInProgress = false;
    _pendingEvents.clear();

    await _eventSubscription?.cancel();
    _eventSubscription = null;

    try {
      await _repository.disconnect();
    } catch (_) {
      // The connection is already unusable; the error below is the useful one.
    }

    if (isClosed || _manualDisconnect) {
      return;
    }

    final String message = _describeFailure(error, host, port, stage);
    _log('Connection attempt failed: $message');

    if (reconnect) {
      _scheduleReconnect(host, port, message);
      return;
    }

    _emitConnectionError(message, host, port);
  }

  String _describeFailure(Object error, String host, int port, String stage) {
    if (error is TimeoutException) {
      if (stage == 'registration') {
        return 'Connected to ws://$host:$port/ but the Coordinator did not '
            'acknowledge registration within ${_registrationTimeout.inSeconds}s. '
            'Check that this is the mobile WebSocket port and that the '
            'Coordinator was rebuilt with REGISTER_OK support.';
      }
      return 'Timed out after ${_connectionTimeout.inSeconds}s connecting to '
          'ws://$host:$port/. Check the IP, the WebSocket port, the Wi-Fi '
          'network and the Coordinator firewall.';
    }

    final String friendly = _friendlyError(error);
    if (stage == 'registration') {
      return 'The WebSocket opened but registration failed: $friendly';
    }
    return friendly;
  }

  void _scheduleReconnect(String host, int port, String reason) {
    if (isClosed || _manualDisconnect) {
      return;
    }
    if (_reconnectAttempt >= _reconnectDelays.length) {
      _emitConnectionError(
        'Could not reconnect after ${_reconnectDelays.length} attempts. $reason',
        host,
        port,
      );
      return;
    }

    final Duration delay = _reconnectDelays[_reconnectAttempt];
    _reconnectAttempt++;

    _log(
      'Scheduling reconnect attempt $_reconnectAttempt/'
      '${_reconnectDelays.length} in ${delay.inSeconds}s',
    );

    emit(
      state.copyWith(
        status: WorkerStatus.reconnecting,
        isConnected: false,
        chunk: null,
        hashRate: 0,
        progress: 0,
        errorMessage: null,
        activity: _withActivity(
          '$reason Reconnecting in ${delay.inSeconds}s '
          '(attempt $_reconnectAttempt/${_reconnectDelays.length})...',
        ),
      ),
    );

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (isClosed ||
          _manualDisconnect ||
          state.status != WorkerStatus.reconnecting) {
        return;
      }
      unawaited(_attempt(host: host, port: port, reconnect: true));
    });
  }

  Future<void> disconnect() async {
    _manualDisconnect = true;
    _attemptId++;
    _attemptInProgress = false;
    _pendingEvents.clear();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempt = 0;
    _searchFinished = true;

    _cancelActive();
    _stopTimers();

    await _eventSubscription?.cancel();
    _eventSubscription = null;

    String? disconnectError;
    try {
      await _repository.disconnect().timeout(
        AppConstants.closeTimeout + const Duration(seconds: 1),
      );
    } catch (error) {
      disconnectError = _friendlyError(error);
    }

    if (isClosed) {
      return;
    }

    _log('Disconnected from coordinator');

    emit(
      WorkerState.initial().copyWith(
        status: WorkerStatus.disconnected,
        host: state.host,
        port: state.port,
        cores: state.cores,
        errorMessage: disconnectError,
        activity: <ActivityEntry>[
          ActivityEntry.now(
            disconnectError == null
                ? 'Disconnected from coordinator'
                : 'Disconnected with an error: $disconnectError',
          ),
        ],
      ),
    );
  }

  void _onCoordinatorEvent(CoordinatorEvent event) {
    if (isClosed) {
      return;
    }

    if (_attemptInProgress) {
      _pendingEvents.add(event);
      return;
    }

    switch (event) {
      case RegistrationAccepted():
        break;
      case ChunkAssigned(:final ChunkTask task):
        _handleChunkAssigned(task);
      case NoMoreWork():
        _handleNoMoreWork();
      case SearchCompleted(:final String outcome):
        _handleSearchCompleted(outcome);
      case AbortRequested(:final String? password):
        _handleAbort(password);
      case ServerDisconnected(:final String reason):
        _markDisconnected(reason);
      case ProtocolFailure(:final String message):
        emit(
          state.copyWith(
            errorMessage: message,
            activity: _withActivity('Protocol error: $message'),
          ),
        );
    }
  }

  void _flushPendingEvents() {
    if (_pendingEvents.isEmpty) {
      return;
    }

    final List<CoordinatorEvent> events = List<CoordinatorEvent>.of(
      _pendingEvents,
    );
    _pendingEvents.clear();

    for (final CoordinatorEvent event in events) {
      if (isClosed) {
        return;
      }
      _onCoordinatorEvent(event);
    }
  }

  void _handleChunkAssigned(ChunkTask task) {
    if (!state.isConnected || _searchFinished) {
      return;
    }
    if (_activeTask != null) {
      emit(
        state.copyWith(
          activity: _withActivity(
            'Ignored duplicate chunk ${task.rangeLabel} while '
            '${_activeTask!.rangeLabel} is still running',
          ),
        ),
      );
      return;
    }

    _requestTimer?.cancel();
    unawaited(_runChunk(task));
  }

  void _handleNoMoreWork() {
    if (!state.isConnected || _searchFinished || _activeTask != null) {
      return;
    }

    if (state.status != WorkerStatus.idle) {
      emit(
        state.copyWith(
          status: WorkerStatus.idle,
          errorMessage: null,
          activity: _withActivity('Coordinator has no free chunks; waiting...'),
        ),
      );
    }
    _requestChunkSoon(AppConstants.idleRequestDelay);
  }

  void _handleSearchCompleted(String outcome) {
    if (_searchFinished) {
      return;
    }

    _searchFinished = true;
    _cancelActive();
    _stopTimers();

    emit(
      state.copyWith(
        status: WorkerStatus.completed,
        chunk: null,
        hashRate: 0,
        progress: 0,
        foundPassword: null,
        errorMessage: null,
        activity: _withActivity('Cluster-wide search complete: $outcome'),
      ),
    );
  }

  void _handleAbort(String? password) {
    if (_searchFinished) {
      if (state.foundPassword != null) {
        emit(
          state.copyWith(
            activity: _withActivity(
              'ABORT confirmed by coordinator (password was found)',
            ),
          ),
        );
      }
      return;
    }

    _searchFinished = true;
    _cancelActive();
    _stopTimers();

    emit(
      state.copyWith(
        status: WorkerStatus.cancelled,
        hashRate: 0,
        errorMessage: null,
        activity: _withActivity(
          password == null || password.isEmpty
              ? 'ABORT received from coordinator'
              : 'ABORT received: another worker found "$password"',
        ),
      ),
    );
  }

  Future<void> _runChunk(ChunkTask task) async {
    final ChunkCancellation cancellation = ChunkCancellation();

    _activeTask = task;
    _cancellation = cancellation;
    _chunkStopwatch = Stopwatch()..start();
    _lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);

    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(
      AppConstants.heartbeatInterval,
      (_) => _sendHeartbeat(),
    );

    emit(
      state.copyWith(
        status: WorkerStatus.working,
        chunk: task,
        hashesDone: 0,
        hashRate: 0,
        progress: 0,
        foundPassword: null,
        errorMessage: null,
        activity: _withActivity(
          'Chunk [${task.start}, ${task.end}) assigned '
          '(${formatCount(task.size)} candidates)',
        ),
      ),
    );

    ChunkRunResult result;
    try {
      result = await _engine.process(
        task,
        onProgress: _onProgress,
        cancellation: cancellation,
      );
    } catch (error) {
      _stopHeartbeat();
      final bool wasCancelled = cancellation.isCancelled || _searchFinished;
      _cleanupActive();

      if (isClosed) {
        return;
      }
      if (wasCancelled) {
        if (state.status == WorkerStatus.working) {
          emit(
            state.copyWith(
              status: WorkerStatus.cancelled,
              hashRate: 0,
              activity: _withActivity('Chunk execution interrupted'),
            ),
          );
        }
        return;
      }

      final String message = 'Chunk execution failed: ${_friendlyError(error)}';
      emit(
        state.copyWith(
          status: WorkerStatus.error,
          errorMessage: message,
          activity: _withActivity(message),
        ),
      );
      _requestChunkSoon(const Duration(seconds: 2));
      return;
    }

    if (isClosed) {
      return;
    }
    _finishChunk(task, result);
  }

  void _onProgress(int hashesDone) {
    final ChunkTask? task = _activeTask;
    if (task == null || isClosed || _searchFinished) {
      return;
    }

    final int elapsedMs = _chunkStopwatch?.elapsedMilliseconds ?? 0;
    final double rate = elapsedMs > 250
        ? hashesDone * 1000 / elapsedMs
        : state.hashRate;
    final double progress = task.size > 0
        ? (hashesDone / task.size).clamp(0.0, 1.0)
        : 0.0;
    final DateTime now = DateTime.now();

    if (now.difference(_lastProgressEmit).inMilliseconds < 200 &&
        hashesDone < task.size) {
      return;
    }
    _lastProgressEmit = now;

    emit(
      state.copyWith(
        hashesDone: hashesDone,
        hashRate: rate,
        progress: progress,
      ),
    );
  }

  void _finishChunk(ChunkTask task, ChunkRunResult result) {
    final double rate = state.hashRate;
    _stopHeartbeat();

    final bool wasCancelled =
        result.cancelled || (_cancellation?.isCancelled ?? false);
    _cleanupActive();

    if (wasCancelled || _searchFinished) {
      if (state.status == WorkerStatus.working) {
        emit(
          state.copyWith(
            status: WorkerStatus.cancelled,
            hashRate: 0,
            activity: _withActivity('Chunk execution cancelled'),
          ),
        );
      }
      return;
    }

    if (result.found) {
      try {
        _repository.reportResult(task: task, result: result);
      } catch (error) {
        _markDisconnected(
          'Could not report the found password: ${_friendlyError(error)}',
        );
        return;
      }

      _searchFinished = true;
      emit(
        state.copyWith(
          status: WorkerStatus.completed,
          chunk: task,
          hashesDone: result.hashesComputed,
          hashRate: rate,
          progress: 1,
          foundPassword: result.password,
          errorMessage: null,
          activity: _withActivity('Password found: ${result.password}'),
        ),
      );
      return;
    }

    try {
      _repository.reportResult(task: task, result: result);
    } catch (error) {
      _markDisconnected(
        'Could not report the finished chunk: ${_friendlyError(error)}',
      );
      return;
    }

    emit(
      state.copyWith(
        status: WorkerStatus.idle,
        chunk: null,
        hashesDone: result.hashesComputed,
        hashRate: 0,
        progress: 0,
        errorMessage: null,
        activity: _withActivity(
          'Chunk ${task.rangeLabel} finished: NOT_FOUND '
          '(${formatCount(result.hashesComputed)} hashes)',
        ),
      ),
    );
    _requestChunkSoon(AppConstants.nextChunkDelay);
  }

  void _sendHeartbeat() {
    final ChunkTask? task = _activeTask;
    if (task == null || _searchFinished || !state.isConnected) {
      return;
    }

    try {
      _repository.sendHeartbeat(task: task, hashesDone: state.hashesDone);
    } catch (error) {
      _markDisconnected('Heartbeat failed: ${_friendlyError(error)}');
    }
  }

  void _requestChunkSoon([Duration delay = Duration.zero]) {
    if (!state.isConnected || _searchFinished) {
      return;
    }

    _requestTimer?.cancel();
    _requestTimer = Timer(delay, () {
      if (isClosed || !state.isConnected || _searchFinished) {
        return;
      }
      try {
        _repository.requestChunk();
      } catch (error) {
        _markDisconnected('Could not request work: ${_friendlyError(error)}');
      }
    });
  }

  void _markDisconnected(String reason) {
    if (isClosed || _manualDisconnect) {
      return;
    }

    final WorkerStatus previous = state.status;
    final bool wasWorking =
        _activeTask != null || previous == WorkerStatus.working;
    final bool searchFinished =
        _searchFinished ||
        previous == WorkerStatus.completed ||
        previous == WorkerStatus.cancelled;
    final String host = state.host;
    final int port = state.port;
    final String? activeRange = _activeTask?.rangeLabel;

    _searchFinished = true;
    _cancelActive();
    _stopTimers();

    unawaited(_eventSubscription?.cancel());
    _eventSubscription = null;

    if (previous == WorkerStatus.completed ||
        previous == WorkerStatus.cancelled) {
      emit(
        state.copyWith(
          isConnected: false,
          errorMessage: null,
          activity: _withActivity('Coordinator closed the connection: $reason'),
        ),
      );
      return;
    }

    if (wasWorking) {
      final String message =
          'Connection lost while processing chunk $activeRange: $reason '
          'The coordinator will re-queue that chunk after its lease timeout. '
          'Tap Connect to rejoin.';
      emit(
        state.copyWith(
          status: WorkerStatus.error,
          isConnected: false,
          chunk: null,
          hashRate: 0,
          progress: 0,
          errorMessage: message,
          activity: _withActivity(message),
        ),
      );
      return;
    }

    if (searchFinished || host.isEmpty || port <= 0) {
      emit(
        state.copyWith(
          status: WorkerStatus.disconnected,
          isConnected: false,
          chunk: null,
          hashRate: 0,
          progress: 0,
          errorMessage: reason,
          activity: _withActivity('Disconnected: $reason'),
        ),
      );
      return;
    }

    _reconnectAttempt = 0;
    _scheduleReconnect(host, port, reason);
  }

  void _stopTimers() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _requestTimer?.cancel();
    _requestTimer = null;
  }

  void _stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  void _cancelActive() {
    _cancellation?.cancel();
    _cleanupActive();
  }

  void _cleanupActive() {
    _cancellation = null;
    _activeTask = null;
    _chunkStopwatch = null;
  }

  void _emitConnectionError(String message, String host, int port) {
    if (isClosed) {
      return;
    }
    emit(
      state.copyWith(
        status: WorkerStatus.error,
        isConnected: false,
        host: host,
        port: port,
        cores: _cores,
        chunk: null,
        hashRate: 0,
        progress: 0,
        errorMessage: message,
        activity: _withActivity(message),
      ),
    );
  }

  List<ActivityEntry> _withActivity(String message) {
    return <ActivityEntry>[
      ActivityEntry.now(message),
      ...state.activity,
    ].take(AppConstants.maxActivityEntries).toList();
  }

  String _friendlyError(Object error) {
    if (error is TimeoutException) {
      return 'The operation timed out.';
    }
    if (error is SocketException) {
      return 'Network error: ${error.message}';
    }
    if (error is StateError) {
      return error.message;
    }
    final String text = error.toString();
    return text.startsWith('Exception: ') ? text.substring(11) : text;
  }

  String _newWorkerId() {
    final Random random = Random.secure();
    final String suffix = List<String>.generate(
      3,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'mobile-${Platform.operatingSystem}-$suffix';
  }

  void _log(String message) {
    if (kDebugMode) {
      debugPrint('[WorkerCubit] $message');
    }
  }

  @override
  Future<void> close() async {
    _manualDisconnect = true;
    _attemptId++;
    _searchFinished = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _cancelActive();
    _stopTimers();
    await _eventSubscription?.cancel();
    _eventSubscription = null;
    try {
      await _repository.dispose();
    } catch (_) {
      // Closing the app should never throw.
    }
    return super.close();
  }
}

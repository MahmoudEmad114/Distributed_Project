import 'dart:async';
import 'dart:io';
import 'dart:math';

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
  WorkerCubit(this._repository, this._engine)
    : super(const WorkerState.initial());

  final WorkerRepository _repository;
  final HashCrackerEngine _engine;

  StreamSubscription<CoordinatorEvent>? _eventSubscription;
  Timer? _heartbeatTimer;
  Timer? _requestTimer;
  ChunkCancellation? _cancellation;
  ChunkTask? _activeTask;
  Stopwatch? _chunkStopwatch;
  DateTime _lastProgressEmit = DateTime.fromMillisecondsSinceEpoch(0);
  bool _searchFinished = false;

  Future<void> connect({required String host, required int port}) async {
    final String cleanHost = host.trim();

    if (cleanHost.isEmpty) {
      _emitConnectionError(
        'Enter the coordinator IP address.',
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
    if (state.status == WorkerStatus.connecting || state.isConnected) {
      return;
    }

    _searchFinished = false;
    _cancelActive();
    _stopTimers();

    final String workerId = _newWorkerId();

    emit(
      WorkerState.initial().copyWith(
        status: WorkerStatus.connecting,
        host: cleanHost,
        port: port,
        activity: <ActivityEntry>[
          ActivityEntry.now('Connecting to $cleanHost:$port...'),
        ],
      ),
    );

    await _eventSubscription?.cancel();
    _eventSubscription = _repository.events.listen(
      _onCoordinatorEvent,
      onError: (Object error, StackTrace stackTrace) {
        _markDisconnected(_friendlyError(error));
      },
    );

    try {
      await _repository.connect(
        host: cleanHost,
        port: port,
        workerId: workerId,
        hostname: 'mobile-${Platform.operatingSystem}',
        cores: Platform.numberOfProcessors.clamp(1, 8).toInt(),
      );
    } catch (error) {
      await _eventSubscription?.cancel();
      _eventSubscription = null;
      _emitConnectionError(_friendlyError(error), cleanHost, port);
      return;
    }

    if (isClosed) {
      return;
    }

    emit(
      state.copyWith(
        status: WorkerStatus.connected,
        isConnected: true,
        workerId: workerId,
        connectedAt: DateTime.now(),
        errorMessage: null,
        activity: <ActivityEntry>[
          ActivityEntry.now('Registered with coordinator as $workerId'),
          ...state.activity,
        ].take(AppConstants.maxActivityEntries).toList(),
      ),
    );

    _requestChunkSoon();
  }

  Future<void> disconnect() async {
    _searchFinished = true;
    _cancelActive();
    _stopTimers();

    await _eventSubscription?.cancel();
    _eventSubscription = null;

    String? disconnectError;
    try {
      await _repository.disconnect();
    } catch (error) {
      disconnectError = _friendlyError(error);
    }

    if (isClosed) {
      return;
    }

    emit(
      WorkerState.initial().copyWith(
        status: WorkerStatus.disconnected,
        host: state.host,
        port: state.port,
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

    switch (event) {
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
    if (isClosed) {
      return;
    }

    final bool alreadyDisconnected =
        state.status == WorkerStatus.disconnected && !state.isConnected;
    _searchFinished = true;
    _cancelActive();
    _stopTimers();

    unawaited(_eventSubscription?.cancel());
    _eventSubscription = null;

    if (alreadyDisconnected) {
      return;
    }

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
      WorkerState.initial().copyWith(
        status: WorkerStatus.error,
        host: host,
        port: port,
        errorMessage: message,
        activity: <ActivityEntry>[ActivityEntry.now(message)],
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

  @override
  Future<void> close() async {
    _searchFinished = true;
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

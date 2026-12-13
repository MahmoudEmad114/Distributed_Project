import '../data/models/chunk.dart';

enum WorkerStatus {
  initial,
  disconnected,
  connecting,
  registering,
  connected,
  reconnecting,
  idle,
  working,
  completed,
  cancelled,
  error,
}

class ActivityEntry {
  const ActivityEntry({required this.time, required this.message});

  factory ActivityEntry.now(String message) {
    return ActivityEntry(time: DateTime.now(), message: message);
  }

  final DateTime time;
  final String message;
}

class WorkerState {
  const WorkerState({
    required this.status,
    required this.isConnected,
    required this.host,
    required this.port,
    required this.cores,
    required this.workerId,
    required this.chunk,
    required this.hashesDone,
    required this.hashRate,
    required this.progress,
    required this.foundPassword,
    required this.errorMessage,
    required this.activity,
    required this.connectedAt,
  });

  const WorkerState.initial()
    : status = WorkerStatus.initial,
      isConnected = false,
      host = '',
      port = 0,
      cores = 0,
      workerId = null,
      chunk = null,
      hashesDone = 0,
      hashRate = 0,
      progress = 0,
      foundPassword = null,
      errorMessage = null,
      activity = const <ActivityEntry>[],
      connectedAt = null;

  final WorkerStatus status;
  final bool isConnected;
  final String host;
  final int port;
  final int cores;
  final String? workerId;
  final ChunkTask? chunk;
  final int hashesDone;
  final double hashRate;
  final double progress;
  final String? foundPassword;
  final String? errorMessage;
  final List<ActivityEntry> activity;
  final DateTime? connectedAt;

  bool get isDashboardVisible =>
      isConnected ||
      status == WorkerStatus.completed ||
      status == WorkerStatus.cancelled;

  String get coordinatorAddress => port > 0 ? '$host:$port' : host;

  static const Object _unset = Object();

  WorkerState copyWith({
    WorkerStatus? status,
    bool? isConnected,
    String? host,
    int? port,
    int? cores,
    Object? workerId = _unset,
    Object? chunk = _unset,
    int? hashesDone,
    double? hashRate,
    double? progress,
    Object? foundPassword = _unset,
    Object? errorMessage = _unset,
    List<ActivityEntry>? activity,
    Object? connectedAt = _unset,
  }) {
    return WorkerState(
      status: status ?? this.status,
      isConnected: isConnected ?? this.isConnected,
      host: host ?? this.host,
      port: port ?? this.port,
      cores: cores ?? this.cores,
      workerId: identical(workerId, _unset)
          ? this.workerId
          : workerId as String?,
      chunk: identical(chunk, _unset) ? this.chunk : chunk as ChunkTask?,
      hashesDone: hashesDone ?? this.hashesDone,
      hashRate: hashRate ?? this.hashRate,
      progress: progress ?? this.progress,
      foundPassword: identical(foundPassword, _unset)
          ? this.foundPassword
          : foundPassword as String?,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
      activity: activity ?? this.activity,
      connectedAt: identical(connectedAt, _unset)
          ? this.connectedAt
          : connectedAt as DateTime?,
    );
  }
}

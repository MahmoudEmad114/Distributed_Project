import 'chunk.dart';

/// Messages the coordinator can send to a worker, decoded from the Java line
/// protocol or produced by the WebSocket lifecycle.
sealed class CoordinatorEvent {
  const CoordinatorEvent();
}

class ChunkAssigned extends CoordinatorEvent {
  const ChunkAssigned(this.task);

  final ChunkTask task;
}

class RegistrationAccepted extends CoordinatorEvent {
  const RegistrationAccepted();
}

class NoMoreWork extends CoordinatorEvent {
  const NoMoreWork();
}

class SearchCompleted extends CoordinatorEvent {
  const SearchCompleted(this.outcome);

  final String outcome;
}

class AbortRequested extends CoordinatorEvent {
  const AbortRequested(this.password);

  final String? password;
}

class ServerDisconnected extends CoordinatorEvent {
  const ServerDisconnected(this.reason);

  final String reason;
}

class ProtocolFailure extends CoordinatorEvent {
  const ProtocolFailure(this.message);

  final String message;
}

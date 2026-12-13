import 'package:mobile_worker/features/worker/logic/worker_cubit.dart';

import 'fake_chunk_engine.dart';
import 'fake_worker_repository.dart';

WorkerCubit buildTestCubit({
  required FakeWorkerRepository repository,
  required FakeChunkEngine engine,
  Duration? connectionTimeout,
  Duration? registrationTimeout,
  List<Duration>? reconnectDelays,
}) {
  return WorkerCubit(
    repository,
    engine,
    connectionTimeout: connectionTimeout ?? const Duration(seconds: 10),
    registrationTimeout: registrationTimeout ?? const Duration(seconds: 10),
    reconnectDelays:
        reconnectDelays ??
        const <Duration>[Duration(seconds: 1), Duration(seconds: 2)],
  );
}

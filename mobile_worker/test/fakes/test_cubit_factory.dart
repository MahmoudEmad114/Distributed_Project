import 'package:mobile_worker/features/worker/logic/worker_cubit.dart';

import 'fake_chunk_engine.dart';
import 'fake_worker_repository.dart';

WorkerCubit buildTestCubit({
  required FakeWorkerRepository repository,
  required FakeChunkEngine engine,
}) {
  return WorkerCubit(repository, engine);
}

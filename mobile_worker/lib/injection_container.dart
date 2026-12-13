import 'features/worker/data/datasources/hash_cracker_engine.dart';
import 'features/worker/data/datasources/worker_socket_datasource.dart';
import 'features/worker/data/worker_repository.dart';
import 'features/worker/logic/worker_cubit.dart';

WorkerCubit createWorkerCubit() {
  return WorkerCubit(
    WorkerRepository(WorkerSocketDataSource()),
    HashCrackerEngine(),
  );
}

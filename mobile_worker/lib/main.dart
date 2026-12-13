import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'features/worker/logic/worker_cubit.dart';
import 'features/worker/logic/worker_state.dart';
import 'features/worker/ui/screens/connection_screen.dart';
import 'features/worker/ui/screens/worker_screen.dart';
import 'injection_container.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MobileWorkerApp(workerCubit: createWorkerCubit()));
}

class MobileWorkerApp extends StatelessWidget {
  const MobileWorkerApp({super.key, required this.workerCubit});

  final WorkerCubit workerCubit;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<WorkerCubit>.value(
      value: workerCubit,
      child: MaterialApp(
        title: AppConstants.appName,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: const WorkerRootScreen(),
      ),
    );
  }
}

class WorkerRootScreen extends StatelessWidget {
  const WorkerRootScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WorkerCubit, WorkerState>(
      builder: (BuildContext context, WorkerState state) {
        if (state.isDashboardVisible) {
          return WorkerScreen(state: state);
        }
        return ConnectionScreen(state: state);
      },
    );
  }
}

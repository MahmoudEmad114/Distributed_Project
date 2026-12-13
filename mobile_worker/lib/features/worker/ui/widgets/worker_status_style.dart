import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../logic/worker_state.dart';

extension WorkerStatusStyle on WorkerStatus {
  String get label => switch (this) {
    WorkerStatus.initial => 'Not connected',
    WorkerStatus.connecting => 'Connecting',
    WorkerStatus.connected => 'Connected',
    WorkerStatus.idle => 'Waiting for work',
    WorkerStatus.working => 'Working',
    WorkerStatus.completed => 'Completed',
    WorkerStatus.cancelled => 'Cancelled',
    WorkerStatus.disconnected => 'Disconnected',
    WorkerStatus.error => 'Error',
  };

  Color get color => switch (this) {
    WorkerStatus.initial => AppColors.textSecondary,
    WorkerStatus.connecting => AppColors.warning,
    WorkerStatus.connected => AppColors.success,
    WorkerStatus.idle => AppColors.success,
    WorkerStatus.working => AppColors.success,
    WorkerStatus.completed => AppColors.primary,
    WorkerStatus.cancelled => AppColors.warning,
    WorkerStatus.disconnected => AppColors.danger,
    WorkerStatus.error => AppColors.danger,
  };

  Color get softColor => switch (this) {
    WorkerStatus.initial => AppColors.surfaceMuted,
    WorkerStatus.connecting => AppColors.warningSoft,
    WorkerStatus.connected => AppColors.successSoft,
    WorkerStatus.idle => AppColors.successSoft,
    WorkerStatus.working => AppColors.successSoft,
    WorkerStatus.completed => AppColors.primarySoft,
    WorkerStatus.cancelled => AppColors.warningSoft,
    WorkerStatus.disconnected => AppColors.dangerSoft,
    WorkerStatus.error => AppColors.dangerSoft,
  };
}

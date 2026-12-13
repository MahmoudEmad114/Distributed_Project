import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../logic/worker_state.dart';

extension WorkerStatusStyle on WorkerStatus {
  String get label => switch (this) {
    WorkerStatus.initial => 'Not connected',
    WorkerStatus.disconnected => 'Disconnected',
    WorkerStatus.connecting => 'Connecting',
    WorkerStatus.registering => 'Registering',
    WorkerStatus.connected => 'Connected',
    WorkerStatus.reconnecting => 'Reconnecting',
    WorkerStatus.idle => 'Waiting for work',
    WorkerStatus.working => 'Working',
    WorkerStatus.completed => 'Completed',
    WorkerStatus.cancelled => 'Cancelled',
    WorkerStatus.error => 'Error',
  };

  Color get color => switch (this) {
    WorkerStatus.initial => AppColors.textSecondary,
    WorkerStatus.disconnected => AppColors.danger,
    WorkerStatus.connecting => AppColors.warning,
    WorkerStatus.registering => AppColors.warning,
    WorkerStatus.connected => AppColors.success,
    WorkerStatus.reconnecting => AppColors.warning,
    WorkerStatus.idle => AppColors.textSecondary,
    WorkerStatus.working => AppColors.success,
    WorkerStatus.completed => AppColors.info,
    WorkerStatus.cancelled => AppColors.warning,
    WorkerStatus.error => AppColors.danger,
  };

  Color get softColor => switch (this) {
    WorkerStatus.initial => AppColors.surfaceMuted,
    WorkerStatus.disconnected => AppColors.dangerSoft,
    WorkerStatus.connecting => AppColors.warningSoft,
    WorkerStatus.registering => AppColors.warningSoft,
    WorkerStatus.connected => AppColors.successSoft,
    WorkerStatus.reconnecting => AppColors.warningSoft,
    WorkerStatus.idle => AppColors.surfaceMuted,
    WorkerStatus.working => AppColors.successSoft,
    WorkerStatus.completed => AppColors.infoSoft,
    WorkerStatus.cancelled => AppColors.warningSoft,
    WorkerStatus.error => AppColors.dangerSoft,
  };
}

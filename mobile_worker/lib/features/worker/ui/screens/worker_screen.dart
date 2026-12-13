import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/responsive/app_responsive.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_styles.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_status_badge.dart';
import '../../../../core/widgets/info_row.dart';
import '../../../../core/widgets/metric_tile.dart';
import '../../data/models/chunk.dart';
import '../../logic/worker_cubit.dart';
import '../../logic/worker_state.dart';
import '../widgets/worker_status_style.dart';

class WorkerScreen extends StatelessWidget {
  const WorkerScreen({super.key, required this.state});

  final WorkerState state;

  @override
  Widget build(BuildContext context) {
    final AppResponsive r = AppResponsive.of(context);

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: r.w(18), vertical: r.h(18)),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: r.w(560)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _Header(state: state, r: r),
                  SizedBox(height: r.h(16)),
                  _ConnectionCard(state: state, r: r),
                  SizedBox(height: r.h(12)),
                  _TaskCard(state: state, r: r),
                  if (state.status == WorkerStatus.completed ||
                      state.status == WorkerStatus.cancelled) ...<Widget>[
                    SizedBox(height: r.h(12)),
                    _ResultCard(state: state, r: r),
                  ],
                  SizedBox(height: r.h(12)),
                  _ActivityCard(activity: state.activity, r: r),
                  SizedBox(height: r.h(16)),
                  SizedBox(
                    width: double.infinity,
                    height: r.h(50),
                    child: OutlinedButton.icon(
                      onPressed: () {
                        context.read<WorkerCubit>().disconnect();
                      },
                      icon: Icon(
                        Icons.logout_rounded,
                        size: r.w(19),
                        color: AppColors.danger,
                      ),
                      label: Text(
                        'Disconnect',
                        style: AppStyles.bodyStrong.copyWith(
                          color: AppColors.danger,
                          fontSize: r.sp(14.5),
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.dangerSoft),
                      ),
                    ),
                  ),
                  SizedBox(height: r.h(8)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.state, required this.r});

  final WorkerState state;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Mobile Worker',
                style: AppStyles.headline.copyWith(fontSize: r.sp(22)),
              ),
              SizedBox(height: r.h(4)),
              Text(
                state.coordinatorAddress,
                style: AppStyles.body.copyWith(fontSize: r.sp(12.5)),
              ),
            ],
          ),
        ),
        SizedBox(width: r.w(10)),
        AppStatusBadge(
          label: state.status.label,
          color: state.status.color,
          background: state.status.softColor,
        ),
      ],
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.state, required this.r});

  final WorkerState state;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    final DateTime? connectedAt = state.connectedAt;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.hub_outlined, size: r.w(19), color: AppColors.primary),
              SizedBox(width: r.w(8)),
              Text(
                'Connection',
                style: AppStyles.title.copyWith(fontSize: r.sp(15.5)),
              ),
            ],
          ),
          SizedBox(height: r.h(10)),
          InfoRow(
            label: 'Coordinator',
            value: state.coordinatorAddress,
            monospace: true,
          ),
          InfoRow(
            label: 'Worker ID',
            value: state.workerId ?? '—',
            monospace: true,
          ),
          InfoRow(
            label: 'Status',
            value: state.status.label,
            valueStyle: AppStyles.bodyStrong.copyWith(
              color: state.status.color,
            ),
          ),
          if (connectedAt != null)
            InfoRow(
              label: 'Connected at',
              value: formatClock(connectedAt),
              monospace: true,
            ),
          if (state.errorMessage != null &&
              state.errorMessage!.isNotEmpty) ...<Widget>[
            SizedBox(height: r.h(8)),
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: r.w(10),
                vertical: r.h(8),
              ),
              decoration: BoxDecoration(
                color: AppColors.warningSoft,
                borderRadius: BorderRadius.circular(r.w(10)),
              ),
              child: Text(
                state.errorMessage!,
                style: AppStyles.body.copyWith(
                  color: AppColors.warning,
                  fontSize: r.sp(12.5),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.state, required this.r});

  final WorkerState state;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    final ChunkTask? task = state.chunk;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.grid_view_rounded,
                size: r.w(19),
                color: AppColors.primary,
              ),
              SizedBox(width: r.w(8)),
              Text(
                task == null ? 'Chunk activity' : 'Current chunk',
                style: AppStyles.title.copyWith(fontSize: r.sp(15.5)),
              ),
            ],
          ),
          SizedBox(height: r.h(12)),
          if (task == null)
            _WaitingBody(state: state, r: r)
          else
            _ChunkBody(task: task, state: state, r: r),
        ],
      ),
    );
  }
}

class _WaitingBody extends StatelessWidget {
  const _WaitingBody({required this.state, required this.r});

  final WorkerState state;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    final bool busy = state.status == WorkerStatus.idle;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (busy)
              SizedBox(
                width: r.w(16),
                height: r.w(16),
                child: const CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                Icons.check_circle_outline_rounded,
                size: r.w(17),
                color: AppColors.textMuted,
              ),
            SizedBox(width: r.w(9)),
            Expanded(
              child: Text(
                state.status == WorkerStatus.completed
                    ? 'The search has finished on this worker.'
                    : state.status == WorkerStatus.cancelled
                    ? 'The search was cancelled by the coordinator.'
                    : 'Waiting for the coordinator to assign a chunk.',
                style: AppStyles.body.copyWith(fontSize: r.sp(13)),
              ),
            ),
          ],
        ),
        if (state.hashesDone > 0) ...<Widget>[
          SizedBox(height: r.h(12)),
          Text(
            'Last chunk reported ${formatCount(state.hashesDone)} hashes.',
            style: AppStyles.caption.copyWith(fontSize: r.sp(12)),
          ),
        ],
      ],
    );
  }
}

class _ChunkBody extends StatelessWidget {
  const _ChunkBody({required this.task, required this.state, required this.r});

  final ChunkTask task;
  final WorkerState state;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    final bool active = state.status == WorkerStatus.working;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        InfoRow(label: 'Chunk ID', value: task.id, monospace: true),
        InfoRow(
          label: 'Range [start, end)',
          value: task.rangeLabel,
          monospace: true,
        ),
        InfoRow(
          label: 'Candidates',
          value: formatCount(task.size),
          monospace: true,
        ),
        InfoRow(
          label: 'Charset / length',
          value: '${task.charset} · ${task.length}',
          monospace: true,
        ),
        SizedBox(height: r.h(14)),
        ClipRRect(
          borderRadius: BorderRadius.circular(r.w(8)),
          child: LinearProgressIndicator(
            value: state.progress.clamp(0, 1).toDouble(),
            minHeight: r.h(8),
          ),
        ),
        SizedBox(height: r.h(7)),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              active ? 'Hashing candidates...' : 'Finished',
              style: AppStyles.caption.copyWith(fontSize: r.sp(11.5)),
            ),
            Text(
              formatPercent(state.progress),
              style: AppStyles.label.copyWith(
                color: AppColors.primary,
                fontSize: r.sp(11.5),
              ),
            ),
          ],
        ),
        SizedBox(height: r.h(14)),
        Row(
          children: <Widget>[
            Expanded(
              child: MetricTile(
                label: 'Hashes done',
                value: formatCount(state.hashesDone),
              ),
            ),
            SizedBox(width: r.w(8)),
            Expanded(
              child: MetricTile(
                label: 'Hash rate',
                value: formatRate(state.hashRate),
                accent: AppColors.success,
              ),
            ),
            SizedBox(width: r.w(8)),
            Expanded(
              child: MetricTile(
                label: 'Progress',
                value: formatPercent(state.progress),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.state, required this.r});

  final WorkerState state;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    final bool found =
        state.status == WorkerStatus.completed && state.foundPassword != null;
    final bool cancelled = state.status == WorkerStatus.cancelled;

    final Color color = found
        ? AppColors.success
        : cancelled
        ? AppColors.warning
        : AppColors.warning;
    final Color background = found
        ? AppColors.successSoft
        : AppColors.warningSoft;
    final IconData icon = found
        ? Icons.key_rounded
        : cancelled
        ? Icons.stop_circle_outlined
        : Icons.search_off_rounded;

    final String title = found
        ? 'Password recovered'
        : cancelled
        ? 'Search cancelled'
        : 'Search complete';
    final String message = found
        ? 'The password was reported to the coordinator.'
        : cancelled
        ? 'The coordinator ended the search. The interrupted chunk was '
              'not reported as completed.'
        : 'No matching password was found in the keyspace.';

    return AppCard(
      color: background,
      borderColor: background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: r.w(20), color: color),
              SizedBox(width: r.w(8)),
              Text(
                title,
                style: AppStyles.title.copyWith(
                  color: color,
                  fontSize: r.sp(15),
                ),
              ),
            ],
          ),
          SizedBox(height: r.h(10)),
          if (found)
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: r.w(12),
                vertical: r.h(10),
              ),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(r.w(10)),
              ),
              child: Text(
                state.foundPassword!,
                style: AppStyles.mono.copyWith(
                  fontSize: r.sp(16),
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  letterSpacing: 1,
                ),
              ),
            ),
          if (found) SizedBox(height: r.h(10)),
          Text(message, style: AppStyles.body.copyWith(fontSize: r.sp(12.5))),
        ],
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.activity, required this.r});

  final List<ActivityEntry> activity;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    final List<ActivityEntry> entries = activity.take(10).toList();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.receipt_long_outlined,
                size: r.w(19),
                color: AppColors.primary,
              ),
              SizedBox(width: r.w(8)),
              Text(
                'Recent activity',
                style: AppStyles.title.copyWith(fontSize: r.sp(15.5)),
              ),
            ],
          ),
          SizedBox(height: r.h(10)),
          if (entries.isEmpty)
            Text(
              'No activity yet.',
              style: AppStyles.body.copyWith(fontSize: r.sp(12.5)),
            )
          else
            ...entries.map(
              (ActivityEntry entry) => Padding(
                padding: EdgeInsets.symmetric(vertical: r.h(4)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      formatClock(entry.time),
                      style: AppStyles.mono.copyWith(
                        fontSize: r.sp(10.5),
                        color: AppColors.textMuted,
                      ),
                    ),
                    SizedBox(width: r.w(8)),
                    Expanded(
                      child: Text(
                        entry.message,
                        style: AppStyles.body.copyWith(
                          fontSize: r.sp(12),
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

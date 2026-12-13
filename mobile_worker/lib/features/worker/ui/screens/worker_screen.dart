import 'dart:io';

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
          padding: EdgeInsets.symmetric(horizontal: r.w(16), vertical: r.h(16)),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: r.w(560)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _Header(state: state, r: r),
                  SizedBox(height: r.h(16)),
                  if (state.status == WorkerStatus.completed ||
                      state.status == WorkerStatus.cancelled) ...<Widget>[
                    _ResultCard(state: state, r: r),
                    SizedBox(height: r.h(12)),
                  ],
                  _MetricsRow(state: state, r: r),
                  SizedBox(height: r.h(12)),
                  _ProgressCard(state: state, r: r),
                  SizedBox(height: r.h(12)),
                  _TaskCard(state: state, r: r),
                  SizedBox(height: r.h(12)),
                  _ConnectionCard(state: state, r: r),
                  SizedBox(height: r.h(12)),
                  _ActivityCard(activity: state.activity, r: r),
                  SizedBox(height: r.h(14)),
                  SizedBox(
                    width: double.infinity,
                    height: r.h(46),
                    child: OutlinedButton.icon(
                      onPressed: () {
                        context.read<WorkerCubit>().disconnect();
                      },
                      icon: Icon(
                        Icons.logout_rounded,
                        size: r.w(18),
                        color: AppColors.danger,
                      ),
                      label: Text(
                        'Disconnect',
                        style: AppStyles.bodyStrong.copyWith(
                          color: AppColors.danger,
                          fontSize: r.sp(14),
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: AppColors.danger.withValues(alpha: 0.45),
                        ),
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
        Container(
          margin: EdgeInsets.only(top: r.h(5)),
          width: r.w(9),
          height: r.w(9),
          decoration: BoxDecoration(
            color: state.status.color,
            shape: BoxShape.circle,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: state.status.color.withValues(alpha: 0.4),
                blurRadius: r.w(7),
                spreadRadius: r.w(1),
              ),
            ],
          ),
        ),
        SizedBox(width: r.w(9)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Mobile Worker',
                style: AppStyles.headline.copyWith(fontSize: r.sp(20)),
              ),
              SizedBox(height: r.h(3)),
              Text(
                state.coordinatorAddress,
                style: AppStyles.mono.copyWith(
                  fontSize: r.sp(11.5),
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: r.w(8)),
        AppStatusBadge(
          label: state.status.label,
          color: state.status.color,
          background: state.status.softColor,
        ),
      ],
    );
  }
}

class _MetricsRow extends StatelessWidget {
  const _MetricsRow({required this.state, required this.r});

  final WorkerState state;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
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
            label: 'Hashes done',
            value: formatCount(state.hashesDone),
          ),
        ),
        SizedBox(width: r.w(8)),
        Expanded(
          child: MetricTile(
            label: 'Progress',
            value: state.chunk == null ? '—' : formatPercent(state.progress),
            accent: state.chunk == null
                ? AppColors.textMuted
                : AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.state, required this.r});

  final WorkerState state;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    final ChunkTask? task = state.chunk;
    final double value = state.progress.clamp(0.0, 1.0).toDouble();
    final String detail = task == null
        ? 'No chunk assigned'
        : '${formatCount(state.hashesDone)} of '
              '${formatCount(task.size)} candidates';

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                'Chunk progress',
                style: AppStyles.title.copyWith(fontSize: r.sp(13.5)),
              ),
              const Spacer(),
              Text(
                task == null ? '—' : formatPercent(value),
                style: AppStyles.bodyStrong.copyWith(
                  color: task == null ? AppColors.textMuted : AppColors.primary,
                  fontSize: r.sp(13),
                ),
              ),
            ],
          ),
          SizedBox(height: r.h(10)),
          ClipRRect(
            borderRadius: BorderRadius.circular(r.w(4)),
            child: LinearProgressIndicator(
              value: task == null ? 0 : value,
              minHeight: r.h(9),
              color: AppColors.primary,
              backgroundColor: AppColors.barTrack,
            ),
          ),
          SizedBox(height: r.h(7)),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  detail,
                  style: AppStyles.caption.copyWith(fontSize: r.sp(11.5)),
                ),
              ),
              if (task != null)
                Text(
                  task.rangeLabel,
                  style: AppStyles.mono.copyWith(fontSize: r.sp(10.5)),
                ),
            ],
          ),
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
          Text(
            'Current chunk',
            style: AppStyles.title.copyWith(fontSize: r.sp(13.5)),
          ),
          SizedBox(height: r.h(9)),
          if (task == null)
            _WaitingBody(state: state, r: r)
          else ...<Widget>[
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
            InfoRow(label: 'Charset', value: task.charset, monospace: true),
            InfoRow(
              label: 'Password length',
              value: task.length.toString(),
              monospace: true,
            ),
            InfoRow(
              label: 'Target SHA-256',
              value: _shortHash(task.targetHash),
              monospace: true,
            ),
          ],
        ],
      ),
    );
  }

  String _shortHash(String hash) {
    if (hash.length <= 22) {
      return hash;
    }
    return '${hash.substring(0, 10)}…${hash.substring(hash.length - 8)}';
  }
}

class _WaitingBody extends StatelessWidget {
  const _WaitingBody({required this.state, required this.r});

  final WorkerState state;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    final bool idle = state.status == WorkerStatus.idle;
    final String message = switch (state.status) {
      WorkerStatus.completed => 'The cluster-wide search has finished.',
      WorkerStatus.cancelled => 'The coordinator cancelled the search.',
      WorkerStatus.idle => 'Waiting for the coordinator to assign a chunk.',
      _ => 'Waiting for the coordinator to assign a chunk.',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            if (idle)
              SizedBox(
                width: r.w(14),
                height: r.w(14),
                child: const CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                Icons.circle_outlined,
                size: r.w(14),
                color: AppColors.textMuted,
              ),
            SizedBox(width: r.w(8)),
            Expanded(
              child: Text(
                message,
                style: AppStyles.body.copyWith(fontSize: r.sp(12.5)),
              ),
            ),
          ],
        ),
        if (state.hashesDone > 0) ...<Widget>[
          SizedBox(height: r.h(7)),
          Text(
            'Last snapshot: ${formatCount(state.hashesDone)} hashes.',
            style: AppStyles.caption.copyWith(fontSize: r.sp(11.5)),
          ),
        ],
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
    final String device = state.cores > 0
        ? '${_capitalize(Platform.operatingSystem)} · '
              '${state.cores} logical cores'
        : _capitalize(Platform.operatingSystem);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Connection',
            style: AppStyles.title.copyWith(fontSize: r.sp(13.5)),
          ),
          SizedBox(height: r.h(7)),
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
            label: 'Worker status',
            value: state.status.label,
            valueStyle: AppStyles.bodyStrong.copyWith(
              color: state.status.color,
            ),
          ),
          InfoRow(label: 'Device', value: device),
          if (connectedAt != null)
            InfoRow(
              label: 'Connected at',
              value: formatClock(connectedAt),
              monospace: true,
            ),
        ],
      ),
    );
  }

  String _capitalize(String value) {
    if (value.isEmpty) {
      return value;
    }
    return '${value[0].toUpperCase()}${value.substring(1)}';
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
        : AppColors.danger;
    final Color background = found
        ? AppColors.successSoft
        : cancelled
        ? AppColors.warningSoft
        : AppColors.dangerSoft;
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
        ? 'The coordinator ended the search. The interrupted chunk was not '
              'reported as completed.'
        : 'No matching password was found in the keyspace.';

    return AppCard(
      color: background,
      borderColor: color.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: r.w(18), color: color),
              SizedBox(width: r.w(8)),
              Text(
                title,
                style: AppStyles.title.copyWith(
                  color: color,
                  fontSize: r.sp(14),
                ),
              ),
            ],
          ),
          SizedBox(height: r.h(8)),
          if (found)
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: r.w(12),
                vertical: r.h(9),
              ),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(r.w(8)),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                state.foundPassword!,
                style: AppStyles.mono.copyWith(
                  fontSize: r.sp(16),
                  fontWeight: FontWeight.w700,
                  color: AppColors.success,
                  letterSpacing: 1,
                ),
              ),
            ),
          if (found) SizedBox(height: r.h(8)),
          Text(
            message,
            style: AppStyles.body.copyWith(
              fontSize: r.sp(12),
              color: AppColors.textSecondary,
            ),
          ),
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
    final List<ActivityEntry> entries = activity.take(12).toList();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Recent activity',
            style: AppStyles.title.copyWith(fontSize: r.sp(13.5)),
          ),
          SizedBox(height: r.h(8)),
          if (entries.isEmpty)
            Text(
              'No activity yet.',
              style: AppStyles.body.copyWith(fontSize: r.sp(12)),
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
                        fontSize: r.sp(10),
                        color: AppColors.textMuted,
                      ),
                    ),
                    SizedBox(width: r.w(8)),
                    Expanded(
                      child: Text(
                        entry.message,
                        style: AppStyles.body.copyWith(
                          fontSize: r.sp(11.5),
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

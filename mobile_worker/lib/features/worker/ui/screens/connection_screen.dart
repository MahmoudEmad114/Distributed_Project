import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/responsive/app_responsive.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_primary_button.dart';
import '../../../../core/widgets/app_status_badge.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../logic/worker_cubit.dart';
import '../../logic/worker_state.dart';
import '../widgets/worker_status_style.dart';

class ConnectionScreen extends StatefulWidget {
  const ConnectionScreen({super.key, required this.state});

  final WorkerState state;

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _hostController = TextEditingController(text: widget.state.host);
    _portController = TextEditingController(
      text: widget.state.port > 0
          ? widget.state.port.toString()
          : AppConstants.defaultCoordinatorPort,
    );
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    super.dispose();
  }

  void _connect() {
    final String host = _hostController.text.trim();
    final int? port = int.tryParse(_portController.text.trim());

    if (host.isEmpty) {
      setState(() => _localError = 'Enter the coordinator IP address.');
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      setState(() => _localError = 'Enter a valid port between 1 and 65535.');
      return;
    }

    setState(() => _localError = null);
    context.read<WorkerCubit>().connect(host: host, port: port);
  }

  @override
  Widget build(BuildContext context) {
    final AppResponsive r = AppResponsive.of(context);
    final WorkerState state = widget.state;
    final bool isBusy =
        state.status == WorkerStatus.connecting ||
        state.status == WorkerStatus.registering ||
        state.status == WorkerStatus.reconnecting;
    final String? error = _localError ?? state.errorMessage;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: r.w(18),
                vertical: r.h(22),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: r.w(460),
                    minHeight: constraints.maxHeight - r.h(44),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      _Header(r: r),
                      SizedBox(height: r.h(22)),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Coordinator connection',
                              style: AppStyles.title.copyWith(
                                fontSize: r.sp(15),
                              ),
                            ),
                            SizedBox(height: r.h(5)),
                            Text(
                              'Use the LAN address of the machine running the '
                              'Java Coordinator and its mobile WebSocket port.',
                              style: AppStyles.body.copyWith(
                                fontSize: r.sp(12.5),
                              ),
                            ),
                            SizedBox(height: r.h(16)),
                            AppTextField(
                              controller: _hostController,
                              label: 'Coordinator IP address',
                              hint: '192.168.1.10',
                              keyboardType: TextInputType.url,
                              textInputAction: TextInputAction.next,
                              enabled: !isBusy,
                              prefixIcon: Icons.lan_outlined,
                            ),
                            SizedBox(height: r.h(12)),
                            AppTextField(
                              controller: _portController,
                              label: 'Port',
                              hint: AppConstants.defaultCoordinatorPort,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.done,
                              inputFormatters: <TextInputFormatter>[
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              enabled: !isBusy,
                              prefixIcon: Icons.settings_ethernet_rounded,
                              onSubmitted: (_) => _connect(),
                            ),
                            SizedBox(height: r.h(6)),
                            Text(
                              'Endpoint: ws://<coordinator-ip>:'
                              '${AppConstants.defaultCoordinatorPort}/',
                              style: AppStyles.mono.copyWith(
                                fontSize: r.sp(10.5),
                                color: AppColors.textMuted,
                              ),
                            ),
                            SizedBox(height: r.h(14)),
                            _ConnectionStatus(
                              state: state,
                              isBusy: isBusy,
                              r: r,
                            ),
                            if (error != null && error.isNotEmpty) ...<Widget>[
                              SizedBox(height: r.h(10)),
                              _ErrorBanner(message: error, r: r),
                            ],
                            SizedBox(height: r.h(16)),
                            AppPrimaryButton(
                              label: switch (state.status) {
                                WorkerStatus.connecting => 'Connecting...',
                                WorkerStatus.registering => 'Registering...',
                                WorkerStatus.reconnecting => 'Reconnecting...',
                                _ => 'Connect',
                              },
                              isLoading: isBusy,
                              icon: Icons.play_arrow_rounded,
                              onPressed: isBusy ? null : _connect,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: r.h(14)),
                      Text(
                        'The phone and the Coordinator must be on the same '
                        'Wi-Fi or LAN. The Coordinator assigns chunks '
                        'automatically, so no hash or password length is '
                        'entered here.',
                        textAlign: TextAlign.center,
                        style: AppStyles.caption.copyWith(fontSize: r.sp(11)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.r});

  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Container(
          width: r.w(10),
          height: r.w(10),
          decoration: BoxDecoration(
            color: AppColors.success,
            shape: BoxShape.circle,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: AppColors.success.withValues(alpha: 0.45),
                blurRadius: r.w(8),
                spreadRadius: r.w(2),
              ),
            ],
          ),
        ),
        SizedBox(width: r.w(10)),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Mobile Worker',
                style: AppStyles.display.copyWith(fontSize: r.sp(27)),
              ),
              SizedBox(height: r.h(3)),
              Text(
                'Distributed SHA-256 hash cracker',
                style: AppStyles.body.copyWith(fontSize: r.sp(12.5)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ConnectionStatus extends StatelessWidget {
  const _ConnectionStatus({
    required this.state,
    required this.isBusy,
    required this.r,
  });

  final WorkerState state;
  final bool isBusy;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    final String message = switch (state.status) {
      WorkerStatus.connecting =>
        'Opening WebSocket to ws://${state.host}:${state.port}/...',
      WorkerStatus.registering =>
        'WebSocket open. Sending REGISTER and waiting for REGISTER_OK...',
      WorkerStatus.reconnecting =>
        'Connection lost. Retrying with bounded backoff...',
      WorkerStatus.disconnected => 'Disconnected. Ready to reconnect.',
      WorkerStatus.error => 'Connection failed. Check the error below.',
      _ => 'Enter the Coordinator address to begin.',
    };

    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: r.w(12), vertical: r.h(10)),
      decoration: BoxDecoration(
        color: AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(r.w(8)),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: <Widget>[
          if (isBusy) ...<Widget>[
            SizedBox(
              width: r.w(14),
              height: r.w(14),
              child: const CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: r.w(9)),
          ],
          AppStatusBadge(
            label: state.status.label,
            color: state.status.color,
            background: state.status.softColor,
          ),
          SizedBox(width: r.w(9)),
          Expanded(
            child: Text(
              message,
              style: AppStyles.caption.copyWith(fontSize: r.sp(11.5)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.r});

  final String message;
  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: r.w(12), vertical: r.h(9)),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(r.w(8)),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.error_outline_rounded,
            size: r.w(17),
            color: AppColors.danger,
          ),
          SizedBox(width: r.w(8)),
          Expanded(
            child: Text(
              message,
              style: AppStyles.body.copyWith(
                color: AppColors.danger,
                fontSize: r.sp(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

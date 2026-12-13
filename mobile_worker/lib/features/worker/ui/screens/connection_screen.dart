import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/responsive/app_responsive.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_styles.dart';
import '../../../../core/widgets/app_card.dart';
import '../../../../core/widgets/app_primary_button.dart';
import '../../../../core/widgets/app_text_field.dart';
import '../../logic/worker_cubit.dart';
import '../../logic/worker_state.dart';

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
    final bool isConnecting = widget.state.status == WorkerStatus.connecting;
    final String? error = _localError ?? widget.state.errorMessage;

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: r.w(22),
                vertical: r.h(26),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: r.w(460),
                    minHeight: constraints.maxHeight - r.h(52),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      _Header(r: r),
                      SizedBox(height: r.h(26)),
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Coordinator connection',
                              style: AppStyles.title.copyWith(
                                fontSize: r.sp(16),
                              ),
                            ),
                            SizedBox(height: r.h(6)),
                            Text(
                              'Enter the LAN address of the machine running the '
                              'Java Coordinator and its mobile WebSocket port.',
                              style: AppStyles.body.copyWith(
                                fontSize: r.sp(13.5),
                              ),
                            ),
                            SizedBox(height: r.h(18)),
                            AppTextField(
                              controller: _hostController,
                              label: 'Coordinator IP address',
                              hint: '192.168.1.10',
                              keyboardType: TextInputType.url,
                              textInputAction: TextInputAction.next,
                              enabled: !isConnecting,
                              prefixIcon: Icons.lan_outlined,
                            ),
                            SizedBox(height: r.h(14)),
                            AppTextField(
                              controller: _portController,
                              label: 'Port',
                              hint: '5001',
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.done,
                              inputFormatters: <TextInputFormatter>[
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              enabled: !isConnecting,
                              prefixIcon: Icons.settings_ethernet_rounded,
                              onSubmitted: (_) => _connect(),
                            ),
                            if (error != null && error.isNotEmpty) ...<Widget>[
                              SizedBox(height: r.h(14)),
                              _ErrorBanner(message: error, r: r),
                            ],
                            SizedBox(height: r.h(20)),
                            AppPrimaryButton(
                              label: isConnecting ? 'Connecting...' : 'Connect',
                              isLoading: isConnecting,
                              icon: Icons.play_arrow_rounded,
                              onPressed: _connect,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: r.h(16)),
                      _HowItWorks(r: r),
                      SizedBox(height: r.h(18)),
                      Text(
                        'The phone and the coordinator must be on the same '
                        'Wi-Fi or LAN. The coordinator assigns work automatically; '
                        'you do not need to enter a hash or password length.',
                        textAlign: TextAlign.center,
                        style: AppStyles.caption.copyWith(fontSize: r.sp(11.5)),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: r.w(58),
          height: r.w(58),
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: BorderRadius.circular(r.w(18)),
          ),
          child: Icon(
            Icons.bolt_rounded,
            color: AppColors.primary,
            size: r.w(30),
          ),
        ),
        SizedBox(height: r.h(18)),
        Text(
          'Mobile Worker',
          style: AppStyles.display.copyWith(fontSize: r.sp(30)),
        ),
        SizedBox(height: r.h(8)),
        Text(
          'Contribute this phone’s CPU to a distributed SHA-256 search.',
          style: AppStyles.body.copyWith(fontSize: r.sp(14)),
        ),
      ],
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
      padding: EdgeInsets.symmetric(horizontal: r.w(12), vertical: r.h(10)),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(r.w(12)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            Icons.error_outline_rounded,
            size: r.w(18),
            color: AppColors.danger,
          ),
          SizedBox(width: r.w(8)),
          Expanded(
            child: Text(
              message,
              style: AppStyles.body.copyWith(
                color: AppColors.danger,
                fontSize: r.sp(12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks({required this.r});

  final AppResponsive r;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.surfaceMuted,
      borderColor: AppColors.surfaceMuted,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'How it works',
            style: AppStyles.label.copyWith(
              color: AppColors.textPrimary,
              fontSize: r.sp(12.5),
            ),
          ),
          SizedBox(height: r.h(12)),
          _Step(
            r: r,
            icon: Icons.assignment_outlined,
            text: 'The coordinator assigns a chunk of the keyspace.',
          ),
          SizedBox(height: r.h(10)),
          _Step(
            r: r,
            icon: Icons.memory_rounded,
            text: 'This device hashes candidates in parallel isolates.',
          ),
          SizedBox(height: r.h(10)),
          _Step(
            r: r,
            icon: Icons.sync_rounded,
            text: 'Progress, heartbeats and results are reported back.',
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.r, required this.icon, required this.text});

  final AppResponsive r;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: r.w(17), color: AppColors.primary),
        SizedBox(width: r.w(9)),
        Expanded(
          child: Text(
            text,
            style: AppStyles.body.copyWith(fontSize: r.sp(12.5)),
          ),
        ),
      ],
    );
  }
}

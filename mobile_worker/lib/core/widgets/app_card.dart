import 'package:flutter/material.dart';

import '../responsive/app_responsive.dart';
import '../theme/app_colors.dart';

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding,
    this.color = AppColors.surface,
    this.borderColor = AppColors.border,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color color;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    final AppResponsive r = AppResponsive.of(context);

    return Container(
      width: double.infinity,
      padding:
          padding ??
          EdgeInsets.symmetric(horizontal: r.w(16), vertical: r.h(16)),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(r.w(18)),
        border: Border.all(color: borderColor),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.textPrimary.withValues(alpha: 0.035),
            blurRadius: r.w(18),
            offset: Offset(0, r.h(6)),
          ),
        ],
      ),
      child: child,
    );
  }
}

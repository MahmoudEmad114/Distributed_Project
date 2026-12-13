import 'package:flutter/material.dart';

import '../responsive/app_responsive.dart';
import '../theme/app_colors.dart';
import '../theme/app_styles.dart';

class AppPrimaryButton extends StatelessWidget {
  const AppPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.isLoading = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isLoading;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final AppResponsive r = AppResponsive.of(context);

    return SizedBox(
      width: double.infinity,
      height: r.h(46),
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        child: isLoading
            ? SizedBox(
                width: r.w(18),
                height: r.w(18),
                child: const CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.background,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: r.w(18)),
                    SizedBox(width: r.w(8)),
                  ],
                  Text(
                    label,
                    style: AppStyles.bodyStrong.copyWith(
                      color: AppColors.background,
                      fontSize: r.sp(14),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../responsive/app_responsive.dart';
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
      height: r.h(52),
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        child: isLoading
            ? SizedBox(
                width: r.w(20),
                height: r.w(20),
                child: const CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: r.w(19)),
                    SizedBox(width: r.w(8)),
                  ],
                  Text(
                    label,
                    style: AppStyles.bodyStrong.copyWith(
                      color: Colors.white,
                      fontSize: r.sp(15),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../responsive/app_responsive.dart';
import '../theme/app_styles.dart';

class AppStatusBadge extends StatelessWidget {
  const AppStatusBadge({
    super.key,
    required this.label,
    required this.color,
    this.background,
  });

  final String label;
  final Color color;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final AppResponsive r = AppResponsive.of(context);

    return Container(
      padding: EdgeInsets.symmetric(horizontal: r.w(9), vertical: r.h(5)),
      decoration: BoxDecoration(
        color: background ?? color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(r.w(100)),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: r.w(6),
            height: r.w(6),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          SizedBox(width: r.w(5)),
          Text(
            label.toUpperCase(),
            style: AppStyles.label.copyWith(
              color: color,
              fontSize: r.sp(10),
              letterSpacing: 0.7,
            ),
          ),
        ],
      ),
    );
  }
}

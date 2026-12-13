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
      padding: EdgeInsets.symmetric(horizontal: r.w(10), vertical: r.h(6)),
      decoration: BoxDecoration(
        color: background ?? color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(r.w(100)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: r.w(7),
            height: r.w(7),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          SizedBox(width: r.w(6)),
          Text(
            label,
            style: AppStyles.label.copyWith(color: color, fontSize: r.sp(12)),
          ),
        ],
      ),
    );
  }
}

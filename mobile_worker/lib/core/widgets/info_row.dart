import 'package:flutter/material.dart';

import '../responsive/app_responsive.dart';
import '../theme/app_colors.dart';
import '../theme/app_styles.dart';

class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    required this.value,
    this.valueStyle,
    this.monospace = false,
  });

  final String label;
  final String value;
  final TextStyle? valueStyle;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final AppResponsive r = AppResponsive.of(context);

    return Padding(
      padding: EdgeInsets.symmetric(vertical: r.h(4)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: r.w(112),
            child: Text(
              label,
              style: AppStyles.caption.copyWith(fontSize: r.sp(12)),
            ),
          ),
          SizedBox(width: r.w(10)),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: (valueStyle ?? AppStyles.bodyStrong).copyWith(
                fontSize: r.sp(12.5),
                color: valueStyle?.color ?? AppColors.textPrimary,
                fontFamily: monospace ? 'monospace' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

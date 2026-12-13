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
      padding: EdgeInsets.symmetric(vertical: r.h(5)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: r.w(116),
            child: Text(
              label,
              style: AppStyles.body.copyWith(fontSize: r.sp(13)),
            ),
          ),
          SizedBox(width: r.w(10)),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: (valueStyle ?? AppStyles.bodyStrong).copyWith(
                fontSize: r.sp(13.5),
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

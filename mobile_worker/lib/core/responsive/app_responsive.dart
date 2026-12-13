import 'package:flutter/widgets.dart';

/// Single responsive scale used across the app.
///
/// The design was made for a 390 x 844 reference screen. [w] scales
/// horizontal values, [h] scales vertical values and [sp] scales text.
/// Scales are clamped so tablets do not get absurdly large spacing while
/// still keeping the same proportions on common Android phones.
class AppResponsive {
  const AppResponsive._(this.width, this.height);

  static const double baseWidth = 390;
  static const double baseHeight = 844;

  final double width;
  final double height;

  factory AppResponsive.of(BuildContext context) {
    final Size size = MediaQuery.sizeOf(context);
    return AppResponsive._(size.width, size.height);
  }

  double get _widthScale => (width / baseWidth).clamp(0.82, 1.35).toDouble();

  double get _heightScale => (height / baseHeight).clamp(0.82, 1.45).toDouble();

  double w(double value) => value * _widthScale;

  double h(double value) => value * _heightScale;

  double sp(double value) => value * _widthScale;

  bool get isCompact => width < 360;
}

String formatCount(int value) {
  final String digits = value.abs().toString();
  final StringBuffer buffer = StringBuffer();

  for (int i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(digits[i]);
  }

  return value < 0 ? '-$buffer' : buffer.toString();
}

String formatRate(double hashesPerSecond) {
  if (!hashesPerSecond.isFinite || hashesPerSecond <= 0) {
    return '0 H/s';
  }
  if (hashesPerSecond >= 1000000) {
    return '${(hashesPerSecond / 1000000).toStringAsFixed(2)} MH/s';
  }
  if (hashesPerSecond >= 1000) {
    return '${(hashesPerSecond / 1000).toStringAsFixed(1)} kH/s';
  }
  return '${hashesPerSecond.toStringAsFixed(0)} H/s';
}

String formatPercent(double fraction) {
  if (!fraction.isFinite) {
    return '0.0%';
  }
  return '${(fraction * 100).clamp(0, 100).toStringAsFixed(1)}%';
}

String formatClock(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
}

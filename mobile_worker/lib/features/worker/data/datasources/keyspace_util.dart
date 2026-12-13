/// Dart port of `hashcracker.common.KeyspaceUtil`.
///
/// The candidate space of length-L strings over an N-character alphabet is
/// the integer interval [0, N^L - 1] using plain positional (base-N) encoding:
///
///   index 0       -> charset[0] repeated L times   (e.g. "aaaaa")
///   index N^L - 1 -> charset[N-1] repeated L times (e.g. "99999")
abstract final class KeyspaceUtil {
  static int keyspaceSize(String charset, int length) {
    if (charset.isEmpty) {
      throw ArgumentError('Charset cannot be empty');
    }
    if (length <= 0) {
      throw ArgumentError('Password length must be greater than zero');
    }

    final int n = charset.length;
    int size = 1;
    for (int i = 0; i < length; i++) {
      if (size > 0x7FFFFFFFFFFFFFFF ~/ n) {
        throw StateError(
          'Keyspace N^L overflows a 64-bit signed integer for N=$n, L=$length',
        );
      }
      size *= n;
    }
    return size;
  }

  static String indexToString(int index, String charset, int length) {
    final int n = charset.length;
    final List<String> buffer = List<String>.filled(length, '');
    int idx = index;

    for (int pos = length - 1; pos >= 0; pos--) {
      final int digit = idx % n;
      buffer[pos] = charset[digit];
      idx ~/= n;
    }

    return buffer.join();
  }
}

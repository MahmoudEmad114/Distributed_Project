import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_worker/features/worker/data/datasources/keyspace_util.dart';

void main() {
  const String defaultCharset = 'abcdefghijklmnopqrstuvwxyz0123456789';

  group('KeyspaceUtil (matches Java KeyspaceUtil)', () {
    test('keyspace size is N^L', () {
      expect(KeyspaceUtil.keyspaceSize(defaultCharset, 5), 60466176);
      expect(KeyspaceUtil.keyspaceSize('abc', 3), 27);
      expect(KeyspaceUtil.keyspaceSize('abc', 1), 3);
    });

    test('index 0 is the lower bound', () {
      expect(KeyspaceUtil.indexToString(0, defaultCharset, 5), 'aaaaa');
    });

    test('N^L - 1 is the upper bound', () {
      final int lastIndex = KeyspaceUtil.keyspaceSize(defaultCharset, 5) - 1;
      expect(KeyspaceUtil.indexToString(lastIndex, defaultCharset, 5), '99999');
    });

    test('positional base-N encoding', () {
      expect(KeyspaceUtil.indexToString(0, 'abc', 3), 'aaa');
      expect(KeyspaceUtil.indexToString(1, 'abc', 3), 'aab');
      expect(KeyspaceUtil.indexToString(5, 'abc', 3), 'abc');
      expect(KeyspaceUtil.indexToString(26, 'abc', 3), 'ccc');
    });

    test('the medium Java test vector maps to z9x2a', () {
      const String charset = 'abcdefghijklmnopqrstuvwxyz0123456789';
      int index = 0;
      for (final String digit in 'z9x2a'.split('')) {
        index = index * charset.length + charset.indexOf(digit);
      }
      expect(KeyspaceUtil.indexToString(index, charset, 5), 'z9x2a');
    });

    test('overflow is rejected instead of wrapping', () {
      expect(
        () => KeyspaceUtil.keyspaceSize(defaultCharset, 13),
        throwsStateError,
      );
    });
  });
}

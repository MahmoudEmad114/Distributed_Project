package hashcracker.common;

public class KeyspaceUtil {

    public static long keyspaceSize(String charset, int length) {
        long n = charset.length();
        long size = 1;
        for (int i = 0; i < length; i++) {
            if (size > Long.MAX_VALUE / n) {
                throw new ArithmeticException("Keyspace N^L overflows a 64-bit long for N=" + n + ", L=" + length);
            }
            size *= n;
        }
        return size;
    }

    public static String indexToString(long index, String charset, int length) {
        int n = charset.length();
        char[] buf = new char[length];
        long idx = index;
        for (int pos = length - 1; pos >= 0; pos--) {
            int digit = (int) (idx % n);
            buf[pos] = charset.charAt(digit);
            idx /= n;
        }
        return new String(buf);
    }
}

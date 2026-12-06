package hashcracker.common;

/**
 * Treats the candidate space of length-L strings over an N-character alphabet
 * as the integer interval [0, N^L - 1], exactly as the spec describes.
 *
 * index 0            -> charset[0] repeated L times   (e.g. "aaaaa")
 * index N^L - 1       -> charset[N-1] repeated L times (e.g. "99999")
 *
 * This is a plain positional (base-N) encoding, which is why the lower-bound
 * and upper-bound test vectors land exactly on "aaaaa" and "99999".
 */
public class KeyspaceUtil {

    /** N^length, computed with an overflow guard. Assumes the result fits in a signed long,
     *  true for every test vector in the spec (36^6 ≈ 2.18 billion) and for any realistic
     *  classroom-scale demo. */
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

package hashcracker.common;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.concurrent.*;
import java.util.concurrent.atomic.*;

/**
 * Requirement 1 (Thread-Safe, Lock-Free Parallelism): every worker thread
 * allocates its own MessageDigest instance -- java.security.MessageDigest is
 * NOT thread-safe, so none is ever shared, and no thread ever blocks on a lock
 * held by another. Each thread also keeps a private loop counter and only
 * touches shared memory through a couple of lock-free atomics
 * (AtomicBoolean / AtomicLong), so there is no synchronized/contention path
 * at all on the hot loop.
 *
 * Requirement 3 (Low-Latency Global Cancellation): the cancellation flag is
 * polled every 256 iterations (cheap: a branch, not a hash), so a flag flip
 * is observed by every thread within a handful of milliseconds -- comfortably
 * inside the mandated 1-second budget.
 */
public class HashCracker {

    public static final class ChunkResult {
        public final boolean found;
        public final String password;
        public final long hashesComputed; // cumulative counter value at completion
        public ChunkResult(boolean found, String password, long hashesComputed) {
            this.found = found;
            this.password = password;
            this.hashesComputed = hashesComputed;
        }
    }

    /**
     * Splits [start, end) evenly across every local physical core (Requirement 1:
     * "demonstrate measurable multi-core speedup on a single machine") and
     * brute-forces each sub-range until either the target hash is matched or
     * cancelFlag is externally flipped to true (set locally on a local match,
     * or by the Worker the instant a cluster-wide ABORT arrives).
     *
     * @param hashCounter shared, continuously-updated counter the caller can
     *                    read concurrently from another thread to drive
     *                    live heartbeats / throughput reporting.
     */
    public static ChunkResult crackRange(long start, long end, String targetHex, String charset, int length,
                                          AtomicBoolean cancelFlag, AtomicLong hashCounter) throws InterruptedException {
        long rangeSize = end - start;
        if (rangeSize <= 0) return new ChunkResult(false, null, hashCounter.get());

        int threads = Math.max(1, Runtime.getRuntime().availableProcessors());
        long per = (long) Math.ceil((double) rangeSize / threads);

        ExecutorService pool = Executors.newFixedThreadPool(threads);
        AtomicReference<String> foundPassword = new AtomicReference<>(null);
        AtomicBoolean localFound = new AtomicBoolean(false);
        CountDownLatch latch = new CountDownLatch(threads);
        String targetLower = targetHex.toLowerCase();

        for (int t = 0; t < threads; t++) {
            final long subStart = start + (long) t * per;
            final long subEnd = Math.min(end, subStart + per);
            pool.submit(() -> {
                try {
                    if (subStart >= subEnd) return;
                    MessageDigest md;
                    try {
                        md = MessageDigest.getInstance("SHA-256");
                    } catch (NoSuchAlgorithmException e) {
                        throw new RuntimeException(e);
                    }
                    long localCount = 0;
                    for (long i = subStart; i < subEnd; i++) {
                        if ((i & 0xFF) == 0 && (cancelFlag.get() || localFound.get())) {
                            break; // cancellation observed well under 1s (Requirement 3)
                        }
                        String candidate = KeyspaceUtil.indexToString(i, charset, length);
                        md.reset();
                        byte[] digest = md.digest(candidate.getBytes(java.nio.charset.StandardCharsets.UTF_8));
                        localCount++;
                        if ((localCount & 0xFF) == 0) {
                            hashCounter.addAndGet(256);
                        }
                        if (hexEquals(digest, targetLower)) {
                            foundPassword.set(candidate);
                            localFound.set(true);
                            cancelFlag.set(true);
                            break;
                        }
                    }
                    long remaining = localCount & 0xFF;
                    if (remaining > 0) {
                        hashCounter.addAndGet(remaining);
                    }
                } finally {
                    latch.countDown();
                }
            });
        }
        latch.await();
        pool.shutdown();

        if (localFound.get()) {
            return new ChunkResult(true, foundPassword.get(), hashCounter.get());
        }
        return new ChunkResult(false, null, hashCounter.get());
    }

    private static final char[] HEX = "0123456789abcdef".toCharArray();

    private static boolean hexEquals(byte[] digest, String targetHexLower) {
        if (targetHexLower.length() != digest.length * 2) return false;
        for (int i = 0; i < digest.length; i++) {
            int hi = (digest[i] >> 4) & 0xF;
            int lo = digest[i] & 0xF;
            if (HEX[hi] != targetHexLower.charAt(i * 2)) return false;
            if (HEX[lo] != targetHexLower.charAt(i * 2 + 1)) return false;
        }
        return true;
    }
}


package hashcracker.common;

import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.*;
import java.util.concurrent.atomic.*;

public class HashCracker {

    public static final class ChunkResult {
        public final boolean found;
        public final String password;
        public final long hashesComputed;

        public ChunkResult(boolean found, String password, long hashesComputed) {
            this.found = found;
            this.password = password;
            this.hashesComputed = hashesComputed;
        }
    }

    public static ChunkResult crackRange(
            long start,
            long end,
            String targetHex,
            String charset,
            int length,
            AtomicBoolean cancelFlag,
            AtomicLong hashCounter
    ) throws InterruptedException {

        long rangeSize = end - start;

        if (rangeSize <= 0) {
            return new ChunkResult(false, null, 0);
        }

        int availableThreads = Runtime.getRuntime().availableProcessors();

        // Avoid creating more threads than the number of candidates.
        int threads = (int) Math.min(availableThreads, rangeSize);

        long per = rangeSize / threads
                + (rangeSize % threads == 0 ? 0 : 1);

        ExecutorService pool = Executors.newFixedThreadPool(threads);

        AtomicReference<String> foundPassword = new AtomicReference<>(null);
        AtomicBoolean localFound = new AtomicBoolean(false);

        CountDownLatch latch = new CountDownLatch(threads);
        List<Future<?>> futures = new ArrayList<>();

        String targetLower = targetHex.toLowerCase();

        try {

            for (int t = 0; t < threads; t++) {

                final long subStart = start + (long) t * per;

                if (subStart >= end) {
                    break;
                }

                final long subEnd = subStart
                        + Math.min(per, end - subStart);

                Future<?> future = pool.submit(() -> {

                    long localCount = 0;

                    try {

                        MessageDigest md;

                        try {
                            // Each thread owns its own MessageDigest.
                            md = MessageDigest.getInstance("SHA-256");

                        } catch (NoSuchAlgorithmException e) {
                            throw new IllegalStateException(
                                    "SHA-256 is not available", e
                            );
                        }

                        for (long i = subStart; i < subEnd; i++) {

                            // Check cancellation every 256 candidates.
                            if ((localCount & 0xFF) == 0
                                    && (cancelFlag.get() || localFound.get())) {
                                break;
                            }

                            String candidate = KeyspaceUtil.indexToString(
                                    i, charset, length
                            );

                            md.reset();

                            byte[] digest = md.digest(
                                    candidate.getBytes(StandardCharsets.UTF_8)
                            );

                            localCount++;

                            // Publish progress every 256 hashes.
                            if ((localCount & 0xFF) == 0) {
                                hashCounter.addAndGet(256);
                            }

                            if (hexEquals(digest, targetLower)) {

                                if (foundPassword.compareAndSet(null, candidate)) {
                                    localFound.set(true);
                                    cancelFlag.set(true);
                                }

                                break;
                            }
                        }

                    } finally {

                        // Flush the remaining hashes, even on cancellation
                        // or an exception.
                        long remaining = localCount & 0xFF;

                        if (remaining > 0) {
                            hashCounter.addAndGet(remaining);
                        }

                        latch.countDown();
                    }
                });

                futures.add(future);
            }

            // Wait until all worker threads finish.
            latch.await();

            // Propagate exceptions from submitted tasks.
            for (Future<?> future : futures) {
                try {
                    future.get();

                } catch (ExecutionException e) {
                    throw new IllegalStateException(
                            "A cracking thread failed", e.getCause()
                    );
                }
            }

            return new ChunkResult(
                    localFound.get(),
                    foundPassword.get(),
                    hashCounter.get()
            );

        } catch (InterruptedException e) {

            cancelFlag.set(true);
            pool.shutdownNow();

            throw e;

        } catch (RuntimeException e) {

            cancelFlag.set(true);
            pool.shutdownNow();

            throw e;

        } finally {

            if (!pool.isShutdown()) {
                pool.shutdown();
            }
        }
    }

    private static final char[] HEX =
            "0123456789abcdef".toCharArray();

    private static boolean hexEquals(byte[] digest, String targetHexLower) {

        if (targetHexLower.length() != digest.length * 2) {
            return false;
        }

        for (int i = 0; i < digest.length; i++) {

            int hi = (digest[i] >> 4) & 0xF;
            int lo = digest[i] & 0xF;

            if (HEX[hi] != targetHexLower.charAt(i * 2)) {
                return false;
            }

            if (HEX[lo] != targetHexLower.charAt(i * 2 + 1)) {
                return false;
            }
        }

        return true;
    }
}

package hashcracker.coordinator;

import java.util.*;
import java.util.concurrent.*;

/**
 * Requirement 2 (Fault Tolerance): every handed-out chunk becomes a "lease".
 * If a worker crashes, closes its lid, or loses Wi-Fi, its heartbeats stop
 * arriving; the lease watchdog (driven from Coordinator) notices the expired
 * lease and re-queues that exact [start, end) range for another device --
 * no work is silently lost.
 */
public class ChunkManager {

    public static final class Chunk {
        public final long start, end;
        public Chunk(long start, long end) { this.start = start; this.end = end; }
    }

    private static final class Lease {
        final Chunk chunk;
        volatile String workerId;
        volatile long lastHeartbeat;
        Lease(Chunk chunk, String workerId) {
            this.chunk = chunk;
            this.workerId = workerId;
            this.lastHeartbeat = System.currentTimeMillis();
        }
    }

    private final Deque<Chunk> pending = new ArrayDeque<>();
    private final Map<String, Lease> leased = new ConcurrentHashMap<>(); // key "start:end"
    private final long totalKeyspace;
    private final long chunkSize;
    private final long totalChunks;
    private long nextChunkStart = 0;
    private long completedChunks = 0;

    public ChunkManager(long totalKeyspace, long chunkSize) {
        this.totalKeyspace = totalKeyspace;
        this.chunkSize = chunkSize;
        this.totalChunks = (long) Math.ceil((double) totalKeyspace / chunkSize);
    }

    /** Dynamically hands out the next piece of work: a previously re-queued
     *  chunk first (keeps fault-recovered ranges prioritized), otherwise a
     *  fresh slice of the untouched keyspace. Returns null if nothing is
     *  available *right now* (caller should check isExhausted()). */
    public synchronized Chunk nextChunk(String workerId) {
        Chunk c = pending.poll();
        if (c == null && nextChunkStart < totalKeyspace) {
            long end = Math.min(totalKeyspace, nextChunkStart + chunkSize);
            c = new Chunk(nextChunkStart, end);
            nextChunkStart = end;
        }
        if (c == null) return null;
        leased.put(key(c.start, c.end), new Lease(c, workerId));
        return c;
    }

    /** Refreshes a lease only when the sender really owns that chunk. */
    public synchronized boolean heartbeat(long start, long end, String workerId) {
        Lease l = leased.get(key(start, end));
        if (l == null || !l.workerId.equals(workerId)) {
            return false;
        }
        l.lastHeartbeat = System.currentTimeMillis();
        return true;
    }

    /** Completes a lease only when the sender really owns that chunk. */
    public synchronized boolean complete(long start, long end, String workerId) {
        String key = key(start, end);
        Lease l = leased.get(key);
        if (l == null || !l.workerId.equals(workerId)) {
            return false;
        }
        leased.remove(key);
        completedChunks++;
        return true;
    }

    /** Scans every outstanding lease and re-queues any whose heartbeat has
     *  gone stale past timeoutMs -- the heart of crash/disconnect recovery. */
    public synchronized int requeueTimedOut(long timeoutMs) {
        long now = System.currentTimeMillis();
        int requeued = 0;
        Iterator<Map.Entry<String, Lease>> it = leased.entrySet().iterator();
        while (it.hasNext()) {
            Lease l = it.next().getValue();
            if (now - l.lastHeartbeat > timeoutMs) {
                pending.addFirst(l.chunk);
                it.remove();
                requeued++;
            }
        }
        return requeued;
    }

    public synchronized boolean isExhausted() {
        return nextChunkStart >= totalKeyspace && pending.isEmpty() && leased.isEmpty();
    }

    public synchronized double percentComplete() {
        if (totalChunks == 0) return 100.0;
        return 100.0 * completedChunks / totalChunks;
    }

    private static String key(long s, long e) {
        return s + ":" + e;
    }
}

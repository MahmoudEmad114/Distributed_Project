package hashcracker.coordinator;

import java.util.*;
import java.util.concurrent.*;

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
    private final Map<String, Lease> leased = new ConcurrentHashMap<>();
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

    public synchronized boolean heartbeat(long start, long end, String workerId) {
        Lease l = leased.get(key(start, end));
        if (l == null || !l.workerId.equals(workerId)) {
            return false;
        }
        l.lastHeartbeat = System.currentTimeMillis();
        return true;
    }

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

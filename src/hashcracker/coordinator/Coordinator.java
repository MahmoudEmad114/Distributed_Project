package hashcracker.coordinator;

import hashcracker.common.*;
import hashcracker.coordinator.transport.TcpWorkerTransport;
import hashcracker.coordinator.transport.WebSocketServer;
import hashcracker.coordinator.transport.WebSocketWorkerTransport;
import hashcracker.coordinator.transport.WorkerTransport;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;

import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.*;

/**
 * The Master Node. Owns the keyspace, hands out chunks dynamically, tracks
 * heartbeats/leases, re-queues work when a device drops, and broadcasts an
 * immediate ABORT to every worker the moment any device reports a match.
 * Also serves the Bonus-A live monitoring dashboard over plain HTTP so any
 * browser on the LAN can watch the cluster in real time.
 */
public class Coordinator {

    private static final long LEASE_TIMEOUT_MS = 6000;      // Requirement 2
    private static final long DISCONNECT_MARK_MS = 12000;   // dashboard-only staleness mark
    private static final long DEFAULT_CHUNK_SIZE = 500_000;
    private static final int DEFAULT_WS_PORT = 5001;        // mobile worker endpoint

    private final Map<String, WorkerHandle> workers = new ConcurrentHashMap<>();
    private ChunkManager chunkManager;
    private String targetHex;
    private String charset;
    private int length;
    private long totalKeyspace;
    private final AtomicBoolean found = new AtomicBoolean(false);
    private volatile boolean notFound = false;
    private volatile String foundPassword = null;
    private volatile String foundByWorker = null;
    private volatile long startTime;
    private final AtomicLong totalHashesComputed = new AtomicLong(0);
    private volatile long completionTime;


    private static void validateArgs(
            String targetHash,
            int length,
            int port,
            int dashboardPort,
            String charset,
            long chunkSize,
            int wsPort
    ) {

        if (targetHash == null || !targetHash.matches("(?i)[0-9a-f]{64}")) {
            throw new IllegalArgumentException(
                    "Target hash must be a valid SHA-256 hash (64 hexadecimal characters)."
            );
        }

        if (length <= 0) {
            throw new IllegalArgumentException(
                    "Password length must be greater than zero."
            );
        }

        if (port < 1 || port > 65535) {
            throw new IllegalArgumentException(
                    "Worker port must be between 1 and 65535."
            );
        }

        if (dashboardPort < 1 || dashboardPort > 65535) {
            throw new IllegalArgumentException(
                    "Dashboard port must be between 1 and 65535."
            );
        }

        if (port == dashboardPort) {
            throw new IllegalArgumentException(
                    "Worker port and Dashboard port must be different."
            );
        }

        if (wsPort < 1 || wsPort > 65535) {
            throw new IllegalArgumentException(
                    "Mobile WebSocket port must be between 1 and 65535."
            );
        }

        if (wsPort == port || wsPort == dashboardPort) {
            throw new IllegalArgumentException(
                    "Mobile WebSocket port must be different from the Worker and Dashboard ports."
            );
        }

        if (charset == null || charset.isEmpty()) {
            throw new IllegalArgumentException(
                    "Charset cannot be empty."
            );
        }

        if (charset.chars().distinct().count() != charset.length()) {
            throw new IllegalArgumentException(
                    "Charset cannot contain duplicate characters."
            );
        }

        if (chunkSize <= 0) {
            throw new IllegalArgumentException(
                    "Chunk size must be greater than zero."
            );
        }

        try {
            long keyspace = KeyspaceUtil.keyspaceSize(charset, length);

            if (keyspace <= 0) {
                throw new IllegalArgumentException(
                        "Keyspace size must be greater than zero."
                );
            }

        } catch (ArithmeticException e) {
            throw new IllegalArgumentException(
                    "Keyspace is too large. Reduce password length or charset size."
            );
        }
    }



    public static void main(String[] args) {

        if (args.length < 3 || args.length > 7) {
            System.out.println("Invalid number of arguments!");
            printUsage();
            return;
        }

        try {
            String targetHash = args[0];
            int length = Integer.parseInt(args[1]);
            int port = Integer.parseInt(args[2]);

            int dashboardPort = args.length > 3
                    ? Integer.parseInt(args[3])
                    : 8081;

            String charset = args.length > 4
                    ? args[4]
                    : "abcdefghijklmnopqrstuvwxyz0123456789";

            long chunkSize = args.length > 5
                    ? Long.parseLong(args[5])
                    : DEFAULT_CHUNK_SIZE;

            int wsPort = args.length > 6
                    ? Integer.parseInt(args[6])
                    : DEFAULT_WS_PORT;

            validateArgs(
                    targetHash,
                    length,
                    port,
                    dashboardPort,
                    charset,
                    chunkSize,
                    wsPort
            );

            new Coordinator().start(
                    targetHash,
                    length,
                    charset,
                    chunkSize,
                    port,
                    dashboardPort,
                    wsPort
            );

        } catch (NumberFormatException e) {
            System.err.println("[ERROR] Invalid numeric argument.");
            printUsage();

        } catch (IllegalArgumentException e) {
            System.err.println("[ERROR] " + e.getMessage());

        } catch (IOException e) {
            System.err.println("[ERROR] Failed to start Coordinator: " + e.getMessage());
        } catch (Exception e) {
            System.err.println("[ERROR] " + e.getMessage());
        }
    }

    private static void printUsage() {
        System.out.println();
        System.out.println("Usage:");
        System.out.println(
                "java hashcracker.coordinator.Coordinator " +
                        "<targetHashHex> <length> <port> [dashboardPort] [charset] [chunkSize] [webSocketPort]"
        );
        System.out.println();
        System.out.println("Example:");
        System.out.println(
                "java -cp bin hashcracker.coordinator.Coordinator " +
                        "ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2 " +
                        "5 5000 8081"
        );
    }


    public void start(String targetHexArg, int lengthArg, String charsetArg, long chunkSize,
                       int port, int dashboardPort, int wsPort) throws Exception {
        this.targetHex = targetHexArg.toLowerCase();
        this.charset = charsetArg;
        this.length = lengthArg;
        this.totalKeyspace = KeyspaceUtil.keyspaceSize(charset, length);
        this.chunkManager = new ChunkManager(totalKeyspace, chunkSize);
        this.startTime = System.currentTimeMillis();

        System.out.println("=== Distributed Hash Cracker \u2014 Coordinator ===");
        System.out.println("Target hash : " + targetHex);
        System.out.println("Charset     : " + charset + " (N=" + charset.length() + ")");
        System.out.println("Length      : " + length);
        System.out.println("Keyspace    : " + totalKeyspace + " candidates");
        System.out.println("Chunk size  : " + chunkSize);
        System.out.println("Worker port : " + port + "  (Java TCP workers)");
        System.out.println("Mobile WS   : ws://<coordinator-ip>:" + wsPort + "  (Flutter mobile workers)");
        System.out.println("Dashboard   : http://localhost:" + dashboardPort + "  (any machine on the LAN can use this host's IP)");
        System.out.println();

        startLeaseWatchdog();
        startDashboard(dashboardPort);
        startWebSocketServer(wsPort);
        startTcpServer(port);
    }

    private void startWebSocketServer(int wsPort) {
        try {
            new WebSocketServer(wsPort, this::handleWorker).start();
        } catch (IOException e) {
            // Keep the original TCP/dashboard service alive even if the mobile
            // port is unavailable; the operator can choose another port.
            System.err.println("[!] Could not start the mobile WebSocket endpoint on port "
                    + wsPort + ": " + e.getMessage());
        }
    }

    private void startTcpServer(int port) throws IOException {
        ServerSocket server = new ServerSocket(port);
        while (true) {
            Socket socket = server.accept();
            try {
                WorkerTransport transport = new TcpWorkerTransport(socket);
                Thread t = new Thread(() -> handleWorker(transport));
                t.setDaemon(true);
                t.start();
            } catch (IOException e) {
                System.out.println("[-] Could not prepare accepted TCP worker: " + e.getMessage());
                try {
                    socket.close();
                } catch (IOException ignored) {
                }
            }
        }
    }

    /**
     * The single connection loop used by both transports. It owns registration,
     * chunk requests, heartbeat accounting, result acceptance, disconnect and
     * all fault-tolerance side effects, so TCP and WebSocket workers cannot
     * drift apart.
     */
    private static final class WorkerContext {
        String workerId;
    }

    private void handleWorker(WorkerTransport transport) {
        WorkerContext context = new WorkerContext();
        try {
            String line;
            while ((line = transport.readMessage()) != null) {
                try {
                    if (handleWorkerMessage(transport, context, line)) {
                        return; // DISCONNECT
                    }
                } catch (RuntimeException e) {
                    System.out.println("[!] Ignored malformed message from "
                            + (context.workerId == null ? transport.remoteAddress() : context.workerId)
                            + ": " + e.getMessage());
                }
            }
        } catch (IOException e) {
            System.out.println("[-] Worker disconnected unexpectedly: "
                    + (context.workerId == null ? transport.remoteAddress() : context.workerId));
        } finally {
            if (context.workerId != null) {
                WorkerHandle wh = workers.get(context.workerId);

                if (wh != null
                        && wh.transport == transport
                        && !"found".equals(wh.status)
                        && !"completed".equals(wh.status)
                        && !"aborted".equals(wh.status)
                        && !"disconnected".equals(wh.status)) {

                    wh.status = "disconnected";
                }
            }
            if (transport.isOpen()) {
                transport.close();
            }
        }
    }

    /**
     * Handles one protocol line.
     *
     * @return true when the connection should close (DISCONNECT)
     */
    private boolean handleWorkerMessage(WorkerTransport transport, WorkerContext context, String line) {
        String workerId = context.workerId;
        String[] p = Protocol.parse(line);
        switch (p[0]) {

            case Protocol.REGISTER: {
                requireFields(p, 4, "REGISTER");
                String id = p[1];
                String hostname = p[2];
                int cores = Integer.parseInt(p[3]);

                WorkerHandle previous = workers.get(id);
                if (previous != null && previous.transport != transport) {
                    workers.remove(id, previous);
                    previous.transport.close();
                }

                WorkerHandle wh = new WorkerHandle(id, hostname, cores,
                        transport.remoteAddress(), transport);
                workers.put(id, wh);
                context.workerId = id;
                System.out.println("[+] Worker registered: " + id
                        + " (" + hostname
                        + ", IP: " + wh.ipAddress
                        + ", " + cores + " cores, "
                        + (transport instanceof TcpWorkerTransport ? "TCP" : "WebSocket") + ")");
                if (transport instanceof WebSocketWorkerTransport) {
                    wh.send(Protocol.build(Protocol.REGISTER_OK));
                }
                if (found.get()) wh.send(Protocol.build(Protocol.ABORT, foundPassword));
                return false;
            }

            case Protocol.REQUEST_CHUNK: {
                WorkerHandle wh = workers.get(workerId);
                if (wh == null) {
                    System.out.println("[!] Ignored REQUEST_CHUNK from unregistered worker: "
                            + (workerId == null ? transport.remoteAddress() : workerId));
                    return false;
                }
                wh.lastSeen = System.currentTimeMillis();
                if (found.get()) {
                    wh.send(Protocol.build(Protocol.ABORT, foundPassword));
                    return false;
                }

                if (notFound) {
                    wh.send(Protocol.build(Protocol.SEARCH_COMPLETE, "NOT_FOUND"));
                    return false;
                }
                ChunkManager.Chunk c = chunkManager.nextChunk(workerId);
                if (c == null) {
                    if (chunkManager.isExhausted()) {
                        synchronized (found) {
                            if (!found.get() && !notFound) {
                                notFound = true;
                                completionTime = System.currentTimeMillis();
                                System.out.println("[!] SEARCH COMPLETED: PASSWORD NOT FOUND");
                            }
                        }
                        wh.send(Protocol.build(Protocol.SEARCH_COMPLETE, "NOT_FOUND"));
                    } else {
                        wh.send(Protocol.build(Protocol.NO_MORE_WORK));
                    }
                } else {
                    wh.status = "working";
                    wh.lastHashCount = 0;
                    wh.lastSeen = System.currentTimeMillis();
                    wh.hashesPerSec = 0;
                    wh.send(Protocol.build(Protocol.CHUNK, String.valueOf(c.start), String.valueOf(c.end),
                            targetHex, charset, String.valueOf(length)));
                }
                return false;
            }

            case Protocol.HEARTBEAT: {
                requireFields(p, 4, "HEARTBEAT");
                long start = Long.parseLong(p[1]);
                long end = Long.parseLong(p[2]);
                long hashesDone = Long.parseLong(p[3]);

                WorkerHandle wh = workers.get(workerId);
                if (wh == null) {
                    System.out.println("[!] Ignored HEARTBEAT from unregistered worker: "
                            + (workerId == null ? transport.remoteAddress() : workerId));
                    return false;
                }

                if (!chunkManager.heartbeat(start, end, workerId)) {
                    System.out.println("[!] Ignored heartbeat from " + workerId
                            + " for a chunk it does not own: " + start + ":" + end);
                    return false;
                }

                long now = System.currentTimeMillis();
                long elapsedMs = now - wh.lastSeen;
                long hashesDiff = hashesDone - wh.lastHashCount;

                if (hashesDiff > 0) {
                    totalHashesComputed.addAndGet(hashesDiff);
                }

                if (elapsedMs > 0 && hashesDiff >= 0) {
                    wh.hashesPerSec = (long) (hashesDiff * 1000.0 / elapsedMs);
                }

                wh.lastHashCount = hashesDone;
                wh.lastSeen = now;
                return false;
            }

            case Protocol.RESULT: {
                requireFields(p, 5, "RESULT");
                long start = Long.parseLong(p[1]);
                long end = Long.parseLong(p[2]);
                String outcome = p[3];

                WorkerHandle wh = workers.get(workerId);
                if (wh == null) {
                    System.out.println("[!] Ignored RESULT from unregistered worker: " + workerId);
                    return false;
                }

                long hashesComputed;
                if ("FOUND".equals(outcome)) {
                    requireFields(p, 6, "RESULT|FOUND");
                    hashesComputed = Long.parseLong(p[5]);
                } else if ("NOT_FOUND".equals(outcome)) {
                    hashesComputed = Long.parseLong(p[4]);
                } else {
                    throw new IllegalArgumentException("Unknown RESULT outcome: " + outcome);
                }

                if (!chunkManager.complete(start, end, workerId)) {
                    System.out.println("[!] Rejected RESULT from " + workerId
                            + " for a chunk it no longer owns: " + start + ":" + end);
                    return false;
                }

                // Add only hashes not already counted through heartbeats.
                long remainingHashes = hashesComputed - wh.lastHashCount;

                if (remainingHashes > 0) {
                    totalHashesComputed.addAndGet(remainingHashes);
                }

                wh.lastHashCount = hashesComputed;

                synchronized (found) {
                    if ("NOT_FOUND".equals(outcome)
                            && !found.get()
                            && !notFound
                            && chunkManager.isExhausted()) {

                        notFound = true;
                        completionTime = System.currentTimeMillis();

                        System.out.println("[!] SEARCH COMPLETED: PASSWORD NOT FOUND");
                    }
                }

                if ("FOUND".equals(outcome)) {
                    String password = p[4];

                    synchronized (found) {
                        if (!found.get()) {
                            foundPassword = password;
                            foundByWorker = workerId;
                            completionTime = System.currentTimeMillis();
                            found.set(true);

                            wh.status = "found";

                            System.out.println("[!] PASSWORD FOUND by "
                                    + workerId + ": " + password);

                            broadcastAbort(password);
                        }
                    }

                } else {
                    wh.status = "idle";
                    wh.lastSeen = System.currentTimeMillis();
                }

                return false;
            }

            case Protocol.DISCONNECT: {
                WorkerHandle wh = workers.get(workerId);

                if (wh != null) {
                    wh.lastSeen = System.currentTimeMillis();

                    if ("found".equals(wh.status)) {
                        // Keep found status.
                    } else if (found.get()) {
                        wh.status = "aborted";
                    } else {
                        wh.status = "completed";
                    }
                }

                transport.close();
                return true;
            }

            default:
                System.out.println("[!] Unknown protocol message from "
                        + (workerId == null ? transport.remoteAddress() : workerId)
                        + ": " + p[0]);
                return false;
        }
    }

    private static void requireFields(String[] parts, int minimum, String messageType) {
        if (parts.length < minimum) {
            throw new IllegalArgumentException(messageType + " needs at least "
                    + minimum + " fields, got " + parts.length);
        }
    }

    private void broadcastAbort(String password) {
        for (WorkerHandle wh : workers.values()) {
            try {
                wh.send(Protocol.build(Protocol.ABORT, password)); // Requirement 3: direct socket push, not polling
            } catch (Exception ignored) {}
        }
    }

    /** Background thread implementing Requirement 2: notices stale leases
     *  (crashed/disconnected workers) and re-queues their exact ranges. */
    private void startLeaseWatchdog() {
        Thread t = new Thread(() -> {
            while (true) {
                try {
                    Thread.sleep(2000);
                    int requeued = found.get()
                            ? 0
                            : chunkManager.requeueTimedOut(LEASE_TIMEOUT_MS);
                    if (requeued > 0) {
                        System.out.println("[!] Lease watchdog re-queued " + requeued + " chunk(s) from timed-out worker(s)");
                    }
                    long now = System.currentTimeMillis();
                    for (WorkerHandle wh : workers.values()) {
                        if (("working".equals(wh.status) || "idle".equals(wh.status))
                                && now - wh.lastSeen > DISCONNECT_MARK_MS) {

                            wh.status = "disconnected";

                            System.out.println("[!] Worker marked disconnected (no heartbeat): "
                                    + wh.id);
                        }
                    }
                } catch (InterruptedException ignored) {}
            }
        });
        t.setDaemon(true);
        t.start();
    }

    private void startDashboard(int port) throws IOException {
        HttpServer server = HttpServer.create(new InetSocketAddress(port), 0);
        server.createContext("/api/status", this::handleStatus);
        server.createContext("/", this::handleStatic);
        server.setExecutor(Executors.newCachedThreadPool());
        server.start();
    }

    private void handleStatus(HttpExchange exchange) throws IOException {
        StringBuilder json = new StringBuilder(512);
        json.append('{');
        json.append("\"found\":").append(found.get()).append(',');
        json.append("\"notFound\":").append(notFound).append(',');
        json.append("\"password\":").append(found.get() ? ("\"" + esc(foundPassword) + "\"") : "null").append(',');
        json.append("\"foundBy\":").append(foundByWorker != null ? ("\"" + esc(foundByWorker) + "\"") : "null").append(',');
        json.append("\"targetHash\":\"").append(esc(targetHex)).append("\",");
        json.append("\"charset\":\"").append(esc(charset)).append("\",");
        json.append("\"length\":").append(length).append(',');
        long hashesDone = totalHashesComputed.get();

        double percent = totalKeyspace > 0
                ? Math.min(100.0, hashesDone * 100.0 / totalKeyspace)
                : 0.0;

        long endTime = (found.get() || notFound)
                ? completionTime
                : System.currentTimeMillis();

        long elapsedSec = Math.max(1, (endTime - startTime) / 1000);

        long averageHps = hashesDone / elapsedSec;

        json.append("\"percentComplete\":").append(String.format(Locale.US, "%.6f", percent)).append(',');

        json.append("\"totalHashesComputed\":").append(hashesDone).append(',');
        json.append("\"totalKeyspace\":").append(totalKeyspace).append(',');
        json.append("\"elapsedSec\":").append(elapsedSec).append(',');
        json.append("\"averageHashesPerSec\":").append(averageHps).append(',');

        long totalHps = 0;
        json.append("\"workers\":[");
        boolean first = true;
        for (WorkerHandle wh : workers.values()) {
            if (!first) json.append(',');
            first = false;
            if ("working".equals(wh.status)) {
                totalHps += wh.hashesPerSec;
            }
            json.append('{')
                    .append("\"id\":\"").append(esc(wh.id)).append("\",")
                    .append("\"hostname\":\"").append(esc(wh.hostname)).append("\",")
                    .append("\"ipAddress\":\"").append(esc(wh.ipAddress)).append("\",")
                    .append("\"cores\":").append(wh.cores).append(',')
                    .append("\"status\":\"").append(esc(wh.status)).append("\",")
                    .append("\"hashesPerSec\":").append(wh.hashesPerSec)
                    .append('}');
        }
        json.append("],");
        json.append("\"totalHashesPerSec\":")
                .append((found.get() || notFound) ? averageHps : totalHps);
        json.append('}');

        byte[] bytes = json.toString().getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().add("Content-Type", "application/json");
        exchange.getResponseHeaders().add("Cache-Control", "no-store");
        exchange.sendResponseHeaders(200, bytes.length);
        try (OutputStream os = exchange.getResponseBody()) { os.write(bytes); }
    }

    private void handleStatic(HttpExchange exchange) throws IOException {
        Path path = Paths.get("dashboard", "index.html");
        byte[] bytes;
        if (Files.exists(path)) {
            bytes = Files.readAllBytes(path);
        } else {
            bytes = ("<h1>dashboard/index.html not found.</h1><p>Run the coordinator from the project root " +
                     "so the relative path \"dashboard/index.html\" resolves.</p>").getBytes(StandardCharsets.UTF_8);
        }
        exchange.getResponseHeaders().add("Content-Type", "text/html; charset=utf-8");
        exchange.sendResponseHeaders(200, bytes.length);
        try (OutputStream os = exchange.getResponseBody()) { os.write(bytes); }
    }

    private static String esc(String s) {
        return s == null ? "" : s.replace("\\", "\\\\").replace("\"", "\\\"");
    }
}

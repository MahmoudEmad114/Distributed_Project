package hashcracker.worker;

import hashcracker.common.*;

import java.io.*;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.UUID;
import java.util.concurrent.*;
import java.util.concurrent.atomic.*;

/**
 * A Compute Client. Connects to the coordinator's IP:port, registers, then
 * loops: request a chunk -> crack it across every local core -> report the
 * result -> request the next chunk. A dedicated reader thread listens on the
 * same socket continuously so an unsolicited ABORT pushed by the coordinator
 * (because some *other* device found the password) is noticed immediately,
 * satisfying Requirement 3 even while this worker is mid-chunk.
 */
public class Worker {

    private final AtomicBoolean globalAbort = new AtomicBoolean(false);
    private final BlockingQueue<String> incoming = new LinkedBlockingQueue<>();
    private PrintWriter out;
    private String workerId;

    private static final String SOCKET_CLOSED = "__SOCKET_CLOSED__";

    public static void main(String[] args) throws Exception {
        if (args.length < 2) {
            System.out.println("Usage: java hashcracker.worker.Worker <coordinatorHost> <coordinatorPort> [workerId]");
            System.out.println("Example: java -cp bin hashcracker.worker.Worker 192.168.1.10 5000");
            return;
        }
        String host = args[0];
        int port = Integer.parseInt(args[1]);
        String id = args.length > 2 ? args[2] : (safeHostname() + "-" + UUID.randomUUID().toString().substring(0, 6));
        new Worker().run(host, port, id);
    }

    private static String safeHostname() {
        try { return java.net.InetAddress.getLocalHost().getHostName(); }
        catch (Exception e) { return "worker"; }
    }

    public void run(String host, int port, String id) throws Exception {
        this.workerId = id;
        Socket socket = new Socket(host, port);
        socket.setTcpNoDelay(true);
        BufferedReader in = new BufferedReader(new InputStreamReader(socket.getInputStream(), StandardCharsets.UTF_8));
        out = new PrintWriter(new OutputStreamWriter(socket.getOutputStream(), StandardCharsets.UTF_8), false);

        int cores = Runtime.getRuntime().availableProcessors();
        System.out.println("=== Distributed Hash Cracker \u2014 Worker ===");
        System.out.println("Worker ID : " + workerId);
        System.out.println("Cores     : " + cores);
        System.out.println("Connecting to " + host + ":" + port);

        send(Protocol.build(Protocol.REGISTER, workerId, safeHostname(), String.valueOf(cores)));

        // Dynamic registration is naturally free here: the coordinator just
        // needs this socket open; any number of workers can join mid-run.
        Thread reader = new Thread(() -> {
            try {
                String line;
                while ((line = in.readLine()) != null) {
                    incoming.put(line);
                }
            } catch (Exception ignored) {
            } finally {
                incoming.offer(SOCKET_CLOSED);
            }
        });
        reader.setDaemon(true);
        reader.start();

        try {
            mainLoop();
        } finally {
            // Notify coordinator before closing the connection.
            send(Protocol.build(Protocol.DISCONNECT));

            try {
                socket.close();
            } catch (IOException ignored) {
            }
        }
    }

    private void mainLoop() throws Exception {
        ExecutorService crackExecutor = Executors.newSingleThreadExecutor();
        try {
            while (!globalAbort.get()) {
                send(Protocol.build(Protocol.REQUEST_CHUNK));
                String msg = incoming.take();
                String[] p = Protocol.parse(msg);
                switch (p[0]) {
                    case Protocol.CHUNK: {
                        long start = Long.parseLong(p[1]);
                        long end = Long.parseLong(p[2]);
                        String target = p[3];
                        String charset = p[4];
                        int length = Integer.parseInt(p[5]);
                        processChunk(crackExecutor, start, end, target, charset, length);
                        break;
                    }
                    case Protocol.NO_MORE_WORK:
                        Thread.sleep(500); // transient: another chunk may free up shortly
                        break;
                    case Protocol.SEARCH_COMPLETE:
                        System.out.println("[*] Cluster-wide search complete: " + p[1]);
                        globalAbort.set(true);
                        break;
                    case Protocol.ABORT:
                        System.out.println("[!] ABORT \u2014 another device already found the password: " + p[1]);
                        globalAbort.set(true);
                        break;
                    case SOCKET_CLOSED:
                        System.out.println("[-] Lost connection to coordinator.");
                        globalAbort.set(true);
                        break;
                    default:
                        break;
                }
            }
        } finally {
            crackExecutor.shutdownNow();
            System.out.println("[*] Worker exiting.");
        }
    }

    private void processChunk(ExecutorService crackExecutor, long start, long end,
                               String target, String charset, int length) throws Exception {
        AtomicBoolean localCancel = new AtomicBoolean(false);
        AtomicLong hashCounter = new AtomicLong(0);
        System.out.println("[>] Processing chunk [" + start + ", " + end + ")  size=" + (end - start));

        Future<HashCracker.ChunkResult> future = crackExecutor.submit(() ->
                HashCracker.crackRange(start, end, target, charset, length, localCancel, hashCounter));

        while (!future.isDone()) {
            String msg = incoming.poll(1, TimeUnit.SECONDS);
            if (msg != null) {
                String[] p = Protocol.parse(msg);
                if (p[0].equals(Protocol.ABORT)) {
                    System.out.println("[!] ABORT received mid-chunk \u2014 stopping within 1s: " + p[1]);
                    localCancel.set(true);
                    globalAbort.set(true);
                } else if (p[0].equals(SOCKET_CLOSED)) {
                    localCancel.set(true);
                    globalAbort.set(true);
                }
            }
            send(Protocol.build(Protocol.HEARTBEAT, String.valueOf(start), String.valueOf(end), String.valueOf(hashCounter.get())));
        }

        HashCracker.ChunkResult result = future.get();
        if (result.found) {
            System.out.println("[!!!] PASSWORD FOUND: " + result.password);
            send(Protocol.build(
                    Protocol.RESULT,
                    String.valueOf(start),
                    String.valueOf(end),
                    "FOUND",
                    result.password,
                    String.valueOf(result.hashesComputed)
            ));
            globalAbort.set(true);
        } else if (!globalAbort.get()) {
            send(Protocol.build(
                    Protocol.RESULT,
                    String.valueOf(start),
                    String.valueOf(end),
                    "NOT_FOUND",
                    String.valueOf(result.hashesComputed)
            ));
        }
        // If globalAbort flipped mid-chunk because of someone else's ABORT, we
        // deliberately send no RESULT: the search is already over cluster-wide,
        // and any unreported remainder is moot.
    }

    private synchronized void send(String msg) {
        out.println(msg);
        out.flush();
    }
}

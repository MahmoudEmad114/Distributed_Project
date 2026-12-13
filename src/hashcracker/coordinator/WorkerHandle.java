package hashcracker.coordinator;

import hashcracker.coordinator.transport.WorkerTransport;

import java.io.IOException;

public class WorkerHandle {

    public final String id;
    public final String hostname;
    public final String ipAddress;
    public final int cores;
    public final WorkerTransport transport;

    public volatile long lastSeen = System.currentTimeMillis();
    public volatile long lastHashCount = 0;
    public volatile long hashesPerSec = 0;

    public volatile String status = "idle";

    public WorkerHandle(String id, String hostname, int cores,
                        String ipAddress, WorkerTransport transport) {
        this.id = id;
        this.hostname = hostname;
        this.cores = cores;
        this.ipAddress = ipAddress;
        this.transport = transport;
    }

    public synchronized void send(String msg) {
        try {
            transport.send(msg);
        } catch (IOException e) {
            System.out.println("[-] Could not send to worker " + id + ": " + e.getMessage());
        }
    }
}

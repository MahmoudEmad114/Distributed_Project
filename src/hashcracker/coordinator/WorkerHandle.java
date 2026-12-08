
package hashcracker.coordinator;

import java.io.PrintWriter;
import java.net.Socket;

public class WorkerHandle {

    public final String id;
    public final String hostname;
    public final String ipAddress;
    public final int cores;
    public final Socket socket;
    public final PrintWriter out;

    public volatile long lastSeen = System.currentTimeMillis();
    public volatile long lastHashCount = 0;
    public volatile long hashesPerSec = 0;

    // idle | working | found | completed | disconnected
    public volatile String status = "idle";

    public WorkerHandle(String id, String hostname, int cores,
                        Socket socket, PrintWriter out) {
        this.id = id;
        this.hostname = hostname;
        this.ipAddress = socket.getInetAddress().getHostAddress();
        this.cores = cores;
        this.socket = socket;
        this.out = out;
    }

    public synchronized void send(String msg) {
        out.println(msg);
        out.flush();
    }
}

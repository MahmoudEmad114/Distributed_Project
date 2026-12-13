package hashcracker.coordinator.transport;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.io.PrintWriter;
import java.net.Socket;
import java.nio.charset.StandardCharsets;

/**
 * Original TCP transport: one UTF-8 line per message, terminated by '\n'.
 * This is exactly the protocol the existing Java Worker already uses.
 */
public final class TcpWorkerTransport implements WorkerTransport {

    private final Socket socket;
    private final BufferedReader in;
    private final PrintWriter out;
    private volatile boolean open = true;

    public TcpWorkerTransport(Socket socket) throws IOException {
        this.socket = socket;
        socket.setTcpNoDelay(true);
        this.in = new BufferedReader(
                new InputStreamReader(socket.getInputStream(), StandardCharsets.UTF_8));
        this.out = new PrintWriter(
                new OutputStreamWriter(socket.getOutputStream(), StandardCharsets.UTF_8), false);
    }

    @Override
    public String remoteAddress() {
        return socket.getInetAddress().getHostAddress();
    }

    @Override
    public String readMessage() throws IOException {
        return in.readLine();
    }

    @Override
    public void send(String message) {
        if (!open) {
            return;
        }
        out.println(message);
        out.flush();
    }

    @Override
    public boolean isOpen() {
        return open && !socket.isClosed();
    }

    @Override
    public void close() {
        open = false;
        try {
            socket.close();
        } catch (IOException ignored) {
        }
    }
}

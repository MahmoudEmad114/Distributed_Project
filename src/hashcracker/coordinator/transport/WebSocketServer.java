package hashcracker.coordinator.transport;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Base64;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.function.Consumer;

/**
 * Small dependency-free WebSocket server used only as an additional entry
 * point for mobile workers.
 *
 * <p>It performs the RFC 6455 opening handshake and then hands a
 * {@link WebSocketWorkerTransport} to the same {@code Coordinator} connection
 * handler that serves Java workers. There is deliberately no second task
 * manager and no duplicated chunk logic.</p>
 */
public final class WebSocketServer {

    private static final String WEBSOCKET_GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

    private final int port;
    private final Consumer<WorkerTransport> connectionHandler;

    public WebSocketServer(int port, Consumer<WorkerTransport> connectionHandler) {
        this.port = port;
        this.connectionHandler = connectionHandler;
    }

    /** Binds the port and starts accepting connections in a daemon thread. */
    public void start() throws IOException {
        ServerSocket server = new ServerSocket(port);

        Thread acceptThread = new Thread(() -> {
            while (!server.isClosed()) {
                try {
                    Socket socket = server.accept();
                    socket.setTcpNoDelay(true);
                    Thread t = new Thread(() -> handle(socket),
                            "ws-accept-" + socket.getInetAddress().getHostAddress());
                    t.setDaemon(true);
                    t.start();
                } catch (IOException e) {
                    if (!server.isClosed()) {
                        System.out.println("[WS] Accept failed: " + e.getMessage());
                    }
                }
            }
        }, "ws-accept-" + port);
        acceptThread.setDaemon(true);
        acceptThread.start();

        System.out.println("[WS] Mobile worker WebSocket endpoint listening on port " + port);
    }

    private void handle(Socket socket) {
        String remote = socket.getInetAddress().getHostAddress();
        try {
            BufferedInputStream input = new BufferedInputStream(socket.getInputStream());
            OutputStream output = socket.getOutputStream();

            String requestLine = readAsciiLine(input);
            if (requestLine == null || requestLine.isEmpty()) {
                closeQuietly(socket);
                return;
            }

            Map<String, String> headers = new HashMap<>();
            String line;
            while ((line = readAsciiLine(input)) != null && !line.isEmpty()) {
                int colon = line.indexOf(':');
                if (colon > 0) {
                    headers.put(
                            line.substring(0, colon).trim().toLowerCase(Locale.ROOT),
                            line.substring(colon + 1).trim()
                    );
                }
            }

            String upgrade = headers.get("upgrade");
            String connection = headers.get("connection");
            String key = headers.get("sec-websocket-key");

            if (!requestLine.startsWith("GET ")
                    || upgrade == null
                    || !upgrade.equalsIgnoreCase("websocket")
                    || connection == null
                    || !connection.toLowerCase(Locale.ROOT).contains("upgrade")
                    || key == null
                    || key.isEmpty()) {
                writeHttpError(output, "400 Bad Request", "Expected a WebSocket upgrade request.");
                closeQuietly(socket);
                return;
            }

            String accept = Base64.getEncoder().encodeToString(
                    MessageDigest.getInstance("SHA-1")
                            .digest((key + WEBSOCKET_GUID).getBytes(StandardCharsets.US_ASCII))
            );

            String response = "HTTP/1.1 101 Switching Protocols\r\n"
                    + "Upgrade: websocket\r\n"
                    + "Connection: Upgrade\r\n"
                    + "Sec-WebSocket-Accept: " + accept + "\r\n"
                    + "\r\n";
            output.write(response.getBytes(StandardCharsets.US_ASCII));
            output.flush();

            System.out.println("[WS] Mobile worker connected from " + remote);
            WebSocketWorkerTransport transport =
                    new WebSocketWorkerTransport(socket, input, output, remote);
            connectionHandler.accept(transport);
        } catch (NoSuchAlgorithmException e) {
            System.out.println("[WS] SHA-1 unavailable: " + e.getMessage());
            closeQuietly(socket);
        } catch (IOException e) {
            System.out.println("[WS] Handshake failed from " + remote + ": " + e.getMessage());
            closeQuietly(socket);
        } catch (RuntimeException e) {
            System.out.println("[WS] Connection handler failed for " + remote + ": " + e.getMessage());
            closeQuietly(socket);
        }
    }

    private static String readAsciiLine(InputStream input) throws IOException {
        ByteArrayOutputStream buffer = new ByteArrayOutputStream(128);
        int b;
        while ((b = input.read()) >= 0) {
            if (b == '\n') {
                break;
            }
            if (b != '\r') {
                buffer.write(b);
            }
            if (buffer.size() > 8192) {
                throw new IOException("HTTP header line too long");
            }
        }
        if (b < 0 && buffer.size() == 0) {
            return null;
        }
        return buffer.toString(StandardCharsets.US_ASCII);
    }

    private static void writeHttpError(OutputStream output, String status, String message)
            throws IOException {
        byte[] body = message.getBytes(StandardCharsets.UTF_8);
        String header = "HTTP/1.1 " + status + "\r\n"
                + "Content-Type: text/plain; charset=utf-8\r\n"
                + "Content-Length: " + body.length + "\r\n"
                + "Connection: close\r\n\r\n";
        output.write(header.getBytes(StandardCharsets.US_ASCII));
        output.write(body);
        output.flush();
    }

    private static void closeQuietly(Socket socket) {
        try {
            socket.close();
        } catch (IOException ignored) {
        }
    }
}

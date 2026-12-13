package hashcracker.coordinator.transport;

import java.io.IOException;

/**
 * Transport-neutral view of a connected worker.
 *
 * <p>The coordinator's task-management logic only ever talks to this
 * interface. Two implementations exist:</p>
 *
 * <ul>
 *   <li>{@link TcpWorkerTransport} - the original newline-delimited TCP
 *       connection used by {@code hashcracker.worker.Worker};</li>
 *   <li>{@link WebSocketWorkerTransport} - a WebSocket text-frame connection
 *       used by the Flutter mobile worker.</li>
 * </ul>
 *
 * <p>Messages are always the same {@code hashcracker.common.Protocol} lines.
 * Only the framing differs, so the Coordinator never has to know which kind
 * of device it is serving.</p>
 */
public interface WorkerTransport {

    /** Remote IP address, used by the dashboard and worker registration. */
    String remoteAddress();

    /**
     * Blocks until the next complete protocol line arrives.
     *
     * @return the line, or {@code null} when the peer closed the connection
     * @throws IOException when the connection failed
     */
    String readMessage() throws IOException;

    /** Sends one protocol line to the peer. */
    void send(String message) throws IOException;

    boolean isOpen();

    /** Closes the underlying connection. Safe to call more than once. */
    void close();
}

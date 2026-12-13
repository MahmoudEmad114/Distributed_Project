package hashcracker.coordinator.transport;

import java.io.ByteArrayOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;

/**
 * Minimal RFC 6455 server-side WebSocket connection.
 *
 * <p>Each WebSocket text frame carries exactly one line from
 * {@code hashcracker.common.Protocol}; the payload itself is unchanged. That
 * keeps the mobile worker protocol-compatible with the existing Java Worker
 * while only changing how bytes are framed on the wire.</p>
 *
 * <p>Only the pieces the project needs are implemented: the opening handshake
 * is handled by {@link WebSocketServer}, and this class handles text frames,
 * continuation frames, ping/pong and close. No external dependency is added.</p>
 */
public final class WebSocketWorkerTransport implements WorkerTransport {

    private static final int MAX_PAYLOAD_BYTES = 1 << 20; // 1 MiB
    private static final Object CLOSED = new Object();

    private final Socket socket;
    private final InputStream input;
    private final OutputStream output;
    private final String remoteAddress;
    private final BlockingQueue<Object> incoming = new LinkedBlockingQueue<>();

    private volatile boolean open = true;
    private volatile IOException failure;

    public WebSocketWorkerTransport(Socket socket, InputStream input, OutputStream output,
                                    String remoteAddress) {
        this.socket = socket;
        this.input = input;
        this.output = output;
        this.remoteAddress = remoteAddress;

        Thread reader = new Thread(this::readLoop, "ws-worker-" + remoteAddress);
        reader.setDaemon(true);
        reader.start();
    }

    @Override
    public String remoteAddress() {
        return remoteAddress;
    }

    @Override
    public String readMessage() throws IOException {
        Object item;
        try {
            item = incoming.take();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new IOException("Interrupted while waiting for a WebSocket message", e);
        }
        if (item == CLOSED) {
            if (failure != null) {
                throw new IOException(failure.getMessage(), failure);
            }
            return null;
        }
        return (String) item;
    }

    @Override
    public void send(String message) throws IOException {
        writeFrame(0x1, message.getBytes(StandardCharsets.UTF_8));
    }

    @Override
    public boolean isOpen() {
        return open && !socket.isClosed();
    }

    @Override
    public void close() {
        if (!open) {
            return;
        }
        try {
            writeFrame(0x8, closePayload(1000, ""));
        } catch (IOException ignored) {
        }
        closeInternal();
    }

    // ------------------------------------------------------------------
    // Frame reader
    // ------------------------------------------------------------------

    private void readLoop() {
        ByteArrayOutputStream fragments = null;

        try {
            while (open) {
                int b0 = input.read();
                if (b0 < 0) {
                    break; // peer closed the TCP connection
                }

                boolean fin = (b0 & 0x80) != 0;
                int opcode = b0 & 0x0F;

                int b1 = readByte();
                boolean masked = (b1 & 0x80) != 0;
                long length = b1 & 0x7F;

                if (length == 126) {
                    length = ((long) readByte() << 8) | readByte();
                } else if (length == 127) {
                    length = 0;
                    for (int i = 0; i < 8; i++) {
                        length = (length << 8) | readByte();
                    }
                }

                if (!masked) {
                    fail("Client WebSocket frames must be masked");
                    return;
                }
                if (length < 0 || length > MAX_PAYLOAD_BYTES) {
                    fail("WebSocket frame too large: " + length);
                    return;
                }

                byte[] mask = new byte[4];
                readFully(mask);
                byte[] payload = new byte[(int) length];
                readFully(payload);
                for (int i = 0; i < payload.length; i++) {
                    payload[i] ^= mask[i & 3];
                }

                switch (opcode) {
                    case 0x1: { // text
                        if (fin) {
                            deliver(new String(payload, StandardCharsets.UTF_8));
                        } else {
                            fragments = new ByteArrayOutputStream();
                            fragments.write(payload);
                        }
                        break;
                    }
                    case 0x0: { // continuation
                        if (fragments == null) {
                            fail("Unexpected WebSocket continuation frame");
                            return;
                        }
                        fragments.write(payload);
                        if (fragments.size() > MAX_PAYLOAD_BYTES) {
                            fail("Fragmented WebSocket message too large");
                            return;
                        }
                        if (fin) {
                            deliver(fragments.toString(StandardCharsets.UTF_8));
                            fragments = null;
                        }
                        break;
                    }
                    case 0x8: { // close
                        try {
                            writeFrame(0x8, payload.length >= 2 ? payload : closePayload(1000, ""));
                        } catch (IOException ignored) {
                        }
                        return;
                    }
                    case 0x9: { // ping
                        writeFrame(0xA, payload);
                        break;
                    }
                    case 0xA: { // pong
                        break;
                    }
                    default: {
                        fail("Unsupported WebSocket opcode: " + opcode);
                        return;
                    }
                }
            }
        } catch (EOFException e) {
            // Normal end of stream; not an error.
        } catch (IOException e) {
            if (open) {
                failure = e;
            }
        } catch (RuntimeException e) {
            failure = new IOException("WebSocket framing error: " + e.getMessage(), e);
        } finally {
            closeInternal();
        }
    }

    private void deliver(String message) {
        if (!open) {
            return;
        }
        incoming.offer(message);
    }

    private void fail(String reason) {
        failure = new IOException(reason);
        try {
            writeFrame(0x8, closePayload(1002, reason));
        } catch (IOException ignored) {
        }
    }

    private int readByte() throws IOException {
        int value = input.read();
        if (value < 0) {
            throw new EOFException("WebSocket stream ended mid-frame");
        }
        return value;
    }

    private void readFully(byte[] buffer) throws IOException {
        int offset = 0;
        while (offset < buffer.length) {
            int read = input.read(buffer, offset, buffer.length - offset);
            if (read < 0) {
                throw new EOFException("WebSocket stream ended mid-frame");
            }
            offset += read;
        }
    }

    // ------------------------------------------------------------------
    // Frame writer
    // ------------------------------------------------------------------

    private synchronized void writeFrame(int opcode, byte[] payload) throws IOException {
        if (!open || socket.isClosed()) {
            throw new IOException("WebSocket connection is closed");
        }

        output.write(0x80 | (opcode & 0x0F));

        int length = payload.length;
        if (length < 126) {
            output.write(length);
        } else if (length <= 0xFFFF) {
            output.write(126);
            output.write((length >>> 8) & 0xFF);
            output.write(length & 0xFF);
        } else {
            output.write(127);
            for (int shift = 56; shift >= 0; shift -= 8) {
                output.write((int) (((long) length >>> shift) & 0xFF));
            }
        }

        output.write(payload);
        output.flush();
    }

    private static byte[] closePayload(int code, String reason) {
        byte[] reasonBytes = reason == null
                ? new byte[0]
                : reason.getBytes(StandardCharsets.UTF_8);
        byte[] payload = new byte[2 + reasonBytes.length];
        payload[0] = (byte) ((code >>> 8) & 0xFF);
        payload[1] = (byte) (code & 0xFF);
        System.arraycopy(reasonBytes, 0, payload, 2, reasonBytes.length);
        return payload;
    }

    private void closeInternal() {
        if (!open) {
            incoming.offer(CLOSED);
            return;
        }
        open = false;
        try {
            socket.close();
        } catch (IOException ignored) {
        }
        incoming.offer(CLOSED);
    }
}

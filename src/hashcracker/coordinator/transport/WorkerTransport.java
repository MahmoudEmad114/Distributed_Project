package hashcracker.coordinator.transport;

import java.io.IOException;

public interface WorkerTransport {

    String remoteAddress();

    String readMessage() throws IOException;

    void send(String message) throws IOException;

    boolean isOpen();

    void close();
}

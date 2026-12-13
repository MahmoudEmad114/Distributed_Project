
package hashcracker.common;

/**
 * Tiny line-based wire protocol used between the Coordinator and every Worker.
 * Each message is a single line of '|' separated fields terminated by '\n'.
 */
public class Protocol {

    // Worker -> Coordinator
    public static final String REGISTER = "REGISTER";
    public static final String REQUEST_CHUNK = "REQUEST_CHUNK";
    public static final String HEARTBEAT = "HEARTBEAT";
    public static final String RESULT = "RESULT";
    public static final String DISCONNECT = "DISCONNECT";

    // Coordinator -> Worker
    public static final String REGISTER_OK = "REGISTER_OK";
    public static final String CHUNK = "CHUNK";
    public static final String NO_MORE_WORK = "NO_MORE_WORK";
    public static final String SEARCH_COMPLETE = "SEARCH_COMPLETE";
    public static final String ABORT = "ABORT";

    /*
     * Message formats:
     *
     * REGISTER|workerId|hostname|cores
     * REQUEST_CHUNK
     * HEARTBEAT|start|end|hashesDoneInChunk
     * RESULT|start|end|FOUND|password|hashesComputed
     * RESULT|start|end|NOT_FOUND|hashesComputed
     * DISCONNECT
     *
     * CHUNK|start|end|targetHex|charset|length
     * REGISTER_OK
     * NO_MORE_WORK
     * SEARCH_COMPLETE|NOT_FOUND
     * ABORT|password
     */

    public static String[] parse(String line) {
        return line.split("\\|", -1);
    }

    public static String build(String... parts) {
        return String.join("|", parts);
    }
}

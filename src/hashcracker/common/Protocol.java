package hashcracker.common;

/**
 * Tiny line-based wire protocol used between the Coordinator and every Worker.
 * Each message is a single line of '|'-separated fields terminated by '\n'.
 * No external JSON library is required, which keeps the whole project
 * buildable with nothing but a stock JDK (javac/java), exactly what the
 * mandatory physical-device demo needs on every teammate's machine.
 */
public class Protocol {

    // Worker -> Coordinator
    public static final String REGISTER      = "REGISTER";      // REGISTER|workerId|hostname|cores
    public static final String REQUEST_CHUNK = "REQUEST_CHUNK"; // REQUEST_CHUNK
    public static final String HEARTBEAT     = "HEARTBEAT";     // HEARTBEAT|start|end|hashesDoneInChunk
    public static final String RESULT        = "RESULT";        // RESULT|start|end|FOUND|password  or  RESULT|start|end|NOT_FOUND
    public static final String DISCONNECT    = "DISCONNECT";    // DISCONNECT

    // Coordinator -> Worker
    public static final String CHUNK          = "CHUNK";          // CHUNK|start|end|targetHex|charset|length
    public static final String NO_MORE_WORK   = "NO_MORE_WORK";   // transient: nothing to hand out right now, try again shortly
    public static final String SEARCH_COMPLETE= "SEARCH_COMPLETE";// SEARCH_COMPLETE|NOT_FOUND  (whole keyspace exhausted)
    public static final String ABORT          = "ABORT";          // ABORT|password  (cluster-wide cancellation, Requirement 3)

    public static String[] parse(String line) {
        return line.split("\\|", -1);
    }

    public static String build(String... parts) {
        return String.join("|", parts);
    }
}

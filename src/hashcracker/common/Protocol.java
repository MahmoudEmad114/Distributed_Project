
package hashcracker.common;

public class Protocol {

    public static final String REGISTER = "REGISTER";
    public static final String REQUEST_CHUNK = "REQUEST_CHUNK";
    public static final String HEARTBEAT = "HEARTBEAT";
    public static final String RESULT = "RESULT";
    public static final String DISCONNECT = "DISCONNECT";

    public static final String REGISTER_OK = "REGISTER_OK";
    public static final String CHUNK = "CHUNK";
    public static final String NO_MORE_WORK = "NO_MORE_WORK";
    public static final String SEARCH_COMPLETE = "SEARCH_COMPLETE";
    public static final String ABORT = "ABORT";


    public static String[] parse(String line) {
        return line.split("\\|", -1);
    }

    public static String build(String... parts) {
        return String.join("|", parts);
    }
}

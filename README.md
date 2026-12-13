# Parallel & Distributed Hash Cracker

A Java implementation of a distributed SHA-256 password cracker. A **Coordinator**
owns the keyspace, divides it into chunks and leases those chunks to **Workers**.
Each Worker brute-forces its chunk in parallel across the local CPU cores and
reports progress, heartbeats and results back over a line-based protocol. The
Coordinator also serves a live monitoring dashboard and a WebSocket endpoint for
the Flutter mobile worker.

The project is intentionally dependency-free: it builds with `javac`/`java` and
uses only the JDK, including `com.sun.net.httpserver` for the dashboard.

> **Verification status:** the Java sources compile successfully, and the
> implementation contains the features described below. The repository does
> **not** contain an automated Java test suite, benchmark output, execution logs,
> screenshots or a performance report. Claims that require measurements or
> physical devices are therefore marked as *not verified* in this document.

## 1. Project objectives

- Distribute one password search across a Coordinator and multiple Workers.
- Register Workers dynamically while the search is running.
- Hand out work dynamically instead of assigning fixed ranges at startup.
- Use all available CPU cores on each Worker.
- Detect crashed or disconnected Workers through heartbeats and leases, then
  reassign their unfinished ranges.
- Stop every active Worker as soon as any Worker reports the password.
- Report `FOUND` and `NOT_FOUND` correctly and expose live progress.
- Provide a browser dashboard and support a heterogeneous mobile Worker.

## 2. System architecture

```text
                         Coordinator (one JVM)
                 +---------------------------------------+
                 |  Coordinator                          |
                 |   - keyspace + ChunkManager           |
                 |   - leases / heartbeat watchdog       |
                 |   - FOUND / NOT_FOUND state           |
                 |   - ABORT broadcast                   |
                 |   - dashboard HTTP :8081              |
                 +----+---------------------+------------+
                      |                     |
          TCP :5000   |                     |   WebSocket :5001
          (line protocol)                   |   (RFC 6455 text frames)
                      |                     |
        +-------------+-------------+       +----------------+
        |             |             |                        |
   Java Worker   Java Worker   Java Worker            Flutter mobile
   (desktop)     (desktop)     (desktop)             worker (Dart)
        |             |             |
        +------ each uses its -------+
                local CPU cores
```

All Workers use the **same protocol messages and the same Coordinator task
logic**. Only the transport framing differs: raw TCP lines for Java Workers and
WebSocket text frames for mobile Workers.

## 3. Main components

| Component | Path | Responsibility |
|---|---|---|
| `Coordinator` | `src/hashcracker/coordinator/Coordinator.java` | Parses/validates CLI arguments, owns keyspace and run state, accepts TCP and WebSocket connections, processes protocol messages, broadcasts `ABORT`, serves the dashboard. |
| `ChunkManager` | `src/hashcracker/coordinator/ChunkManager.java` | Splits the keyspace into chunks, tracks leases and heartbeats, re-queues timed-out work, reports exhaustion. |
| `WorkerHandle` | `src/hashcracker/coordinator/WorkerHandle.java` | Coordinator-side state for one connected Worker (ID, hostname, IP, cores, status, throughput) and synchronized sends. |
| `WorkerTransport` | `src/hashcracker/coordinator/transport/WorkerTransport.java` | Transport contract: `readMessage`, `send`, `remoteAddress`, `isOpen`, `close`. |
| `TcpWorkerTransport` | `src/hashcracker/coordinator/transport/TcpWorkerTransport.java` | Newline-delimited UTF-8 TCP framing for Java Workers. |
| `WebSocketServer` | `src/hashcracker/coordinator/transport/WebSocketServer.java` | Dependency-free RFC 6455 opening handshake and accept loop for mobile Workers. |
| `WebSocketWorkerTransport` | `src/hashcracker/coordinator/transport/WebSocketWorkerTransport.java` | WebSocket text/continuation frames, ping/pong, close handling and a blocking message queue. |
| `Worker` | `src/hashcracker/worker/Worker.java` | Desktop compute client: connects, registers, requests chunks, runs the hash engine, sends heartbeats/results, handles `ABORT`. |
| `HashCracker` | `src/hashcracker/common/HashCracker.java` | Parallel SHA-256 brute-force engine. One `MessageDigest` per thread; atomic cancellation and hash counting. |
| `KeyspaceUtil` | `src/hashcracker/common/KeyspaceUtil.java` | Base-N mapping between integer indexes and candidate strings; overflow-guarded keyspace size. |
| `Protocol` | `src/hashcracker/common/Protocol.java` | Protocol constants plus `parse`/`build` helpers. |

The Flutter application lives in `mobile_worker/`. Its Dart implementation is
outside the Java scope of this document; see
[`docs/mobile-worker-integration.md`](docs/mobile-worker-integration.md) and
[`mobile_worker/README.md`](mobile_worker/README.md).

## 4. Technologies

- Java SE (`javac`/`java`, no build tool and no third-party dependencies).
- `java.security.MessageDigest` with `SHA-256`.
- `java.util.concurrent` atomics, executors, queues and latches.
- Raw TCP sockets with `BufferedReader`/`PrintWriter`.
- A small in-house RFC 6455 WebSocket server (`MessageDigest` SHA-1 handshake).
- `com.sun.net.httpserver.HttpServer` for the dashboard API and static page.
- Plain HTML/CSS/JavaScript dashboard (`dashboard/index.html`), polling once per
  second.
- Flutter/Dart mobile Worker in `mobile_worker/` (present, not audited here).

## 5. Communication protocol

Every message is one `|`-separated line. TCP messages are terminated by `\n`;
WebSocket messages put the same line in one text frame. The exact formats are:

| Direction | Message | Format |
|---|---|---|
| Worker → Coordinator | Register | `REGISTER\|workerId\|hostname\|cores` |
| Worker → Coordinator | Request work | `REQUEST_CHUNK` |
| Worker → Coordinator | Progress | `HEARTBEAT\|start\|end\|hashesDoneInChunk` |
| Worker → Coordinator | Match | `RESULT\|start\|end\|FOUND\|password\|hashesComputed` |
| Worker → Coordinator | Exhausted chunk | `RESULT\|start\|end\|NOT_FOUND\|hashesComputed` |
| Worker → Coordinator | Clean exit | `DISCONNECT` |
| Coordinator → Worker | Registration accepted | `REGISTER_OK` (WebSocket transport only) |
| Coordinator → Worker | Assignment | `CHUNK\|start\|end\|targetHex\|charset\|length` |
| Coordinator → Worker | Nothing available yet | `NO_MORE_WORK` |
| Coordinator → Worker | Search exhausted | `SEARCH_COMPLETE\|NOT_FOUND` |
| Coordinator → Worker | Stop immediately | `ABORT\|password` |

Typical flow:

1. Worker connects and sends `REGISTER`.
2. Coordinator creates a `WorkerHandle`. A WebSocket Worker also receives
   `REGISTER_OK`.
3. Worker sends `REQUEST_CHUNK`.
4. Coordinator replies with `CHUNK`, `NO_MORE_WORK` or
   `SEARCH_COMPLETE|NOT_FOUND`. A late registration after a match receives
   `ABORT`.
5. While hashing, the Worker sends `HEARTBEAT` about once per second.
6. The Worker sends one `RESULT`. On a match, the Coordinator immediately pushes
   `ABORT|password` to every registered Worker.
7. The Worker sends `DISCONNECT` before closing the socket.

The delimiter rule means a Worker ID, hostname or charset containing `|` or a
newline would corrupt the protocol. The Coordinator validates charset
uniqueness but does not reject these characters.

## 6. Build

From the repository root (`distributed-hash-cracker/`):

**Bash / macOS / Linux / Git Bash**

```bash
javac -d bin $(find src -name "*.java")
```

**Windows PowerShell**

```powershell
Get-ChildItem -Recurse src -Filter *.java |
  ForEach-Object { $_.FullName } |
  Set-Content sources.txt

javac -d bin (Get-Content sources.txt)
```

Compiled classes go to `bin/`. Run the Coordinator from the repository root so
that the relative path `dashboard/index.html` resolves. The project was compiled
successfully with OpenJDK 25.0.1 during the audit; no external libraries are
required.

## 7. Run the Coordinator

```bash
java -cp bin hashcracker.coordinator.Coordinator \
  <targetHashHex> <length> <workerPort> \
  [dashboardPort] [charset] [chunkSize] [webSocketPort]
```

Example using the lower-bound vector (`aaaaa`):

```bash
java -cp bin hashcracker.coordinator.Coordinator \
  ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2 \
  5 5000 8081
```

The Coordinator prints its configuration, starts the lease watchdog, dashboard
and WebSocket endpoint, then blocks in the TCP accept loop. `Ctrl+C` stops the
process. Worker, dashboard and WebSocket ports must all be different and valid;
the Coordinator rejects invalid arguments before starting.

If the WebSocket port cannot be bound, the Coordinator logs a warning and keeps
the TCP and dashboard services running. A TCP port bind failure is reported as
a startup error.

## 8. Run desktop Workers

```bash
java -cp bin hashcracker.worker.Worker <coordinatorHost> <coordinatorPort> [workerId]
```

Example on the same machine:

```bash
java -cp bin hashcracker.worker.Worker 127.0.0.1 5000 worker1
```

`workerId` is optional. Without it, the Worker uses
`<hostname>-<first six UUID characters>`, which is unique in practice. Supply a
unique ID when starting several Workers from the same host.

For multiple physical machines:

1. Start the Coordinator on one machine and note its LAN IPv4 address.
2. On every other physical machine, run
   `java -cp bin hashcracker.worker.Worker <coordinator-LAN-IP> 5000 <name>`.
3. Allow inbound TCP 5000 (and 8081/5001 if needed) through the Coordinator
   firewall.
4. Open `http://<coordinator-LAN-IP>:8081` from any device on the LAN.

## 9. Mobile Worker (Java-side integration)

The Coordinator exposes a WebSocket endpoint on the optional seventh argument
(default `5001`). `WebSocketServer` performs the RFC 6455 handshake and hands
the connection to the same `Coordinator.handleWorker` loop used by Java Workers.
Mobile clients therefore use the same `REGISTER`, `REQUEST_CHUNK`, `CHUNK`,
`HEARTBEAT`, `RESULT`, `DISCONNECT` and `ABORT` messages. `REGISTER_OK` is sent
only on the WebSocket transport.

The Flutter app is in `mobile_worker/`. From that directory:

```powershell
flutter pub get
flutter run -d <android-device-id>
```

Enter the Coordinator's LAN IP and the mobile port (`5001` by default), not the
Java TCP port. Build an APK with:

```powershell
flutter build apk --release
```

The Dart client is not audited by this Java project documentation. The verified
Java-side facts are: the endpoint exists, uses the shared message loop and
protocol, supports text frames with fragmentation, and can send the same
`ABORT` broadcast as the TCP transport. Android background execution limits and
mobile cancellation timing require live testing.

## 10. Dashboard

Open `http://localhost:8081` (or the configured dashboard port) after starting the
Coordinator from the repository root. The page polls `/api/status` once per
second.

The dashboard shows:

- connected devices (Workers in `working` or `idle` state);
- Worker ID, hostname, IP address and CPU core count;
- Worker status (`idle`, `working`, `found`, `completed`, `disconnected`,
  `aborted`);
- per-Worker hashes per second;
- aggregate throughput;
- keyspace searched percentage and total hashes checked;
- elapsed time;
- a `FOUND` banner with the password and the reporting Worker, or a
  `NOT_FOUND` banner after exhaustion.

`/api/status` returns JSON with `found`, `notFound`, `password`, `foundBy`,
`targetHash`, `charset`, `length`, `percentComplete`, `totalHashesComputed`,
`totalKeyspace`, `elapsedSec`, `averageHashesPerSec`, `workers`, and
`totalHashesPerSec`.

The dashboard has no authentication and is intended for a trusted LAN. It
serves `dashboard/index.html` for every non-API path; if the file is missing it
returns an explanatory HTML message.

## 11. Configuration parameters

| Parameter | CLI position | Default | Meaning |
|---|---:|---|---|
| Target hash | 1 | required | 64 hexadecimal characters (SHA-256, case-insensitive). |
| Password length | 2 | required | Positive integer `L`; keyspace is `N^L`. |
| Coordinator port | 3 | required | TCP port for Java Workers. |
| Dashboard port | 4 | `8081` | HTTP dashboard port. |
| Charset | 5 | `abcdefghijklmnopqrstuvwxyz0123456789` | Ordered alphabet; must be non-empty and contain no duplicate characters. |
| Chunk size | 6 | `500000` | Number of candidates per chunk; must be positive. |
| WebSocket port | 7 | `5001` | Mobile Worker endpoint; must differ from the TCP and dashboard ports. |

The keyspace is the integer interval `[0, N^L - 1]`. Index `0` maps to the first
charset character repeated `L` times; the last index maps to the last charset
character repeated `L` times. `KeyspaceUtil.keyspaceSize` rejects `N^L` values
that overflow a signed 64-bit `long`.

## 12. Testing instructions

There is **no automated Java test suite in this repository**, and no stored test
log or benchmark result. The following are manual test procedures; the expected
values come from the keyspace definition and SHA-256, not from recorded
execution evidence.

### 12.1 Deterministic manual vectors

Using the default charset and `L=5`:

| Case | Password | Target SHA-256 | Expected result |
|---|---|---|---|
| Lower bound | `aaaaa` | `ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2` | `FOUND` immediately (index 0). |
| Medium range | `z9x2a` | `4bb69746315810346f5e4262a0c4e3bc5ee6e609625c9afee2b32b9e06fbd75f` | `FOUND` mid-keyspace. |
| Upper bound | `99999` | `fd5f56b40a79a385708428e7b32ab996a681080a166a2206e750eb4819186145` | `FOUND` at `N^L - 1`. |
| Not found | any absent value | `0000000000000000000000000000000000000000000000000000000000000000` | `SEARCH_COMPLETE\|NOT_FOUND`. |

### 12.2 Manual test checklist

1. Build the project and start the Coordinator with the lower-bound vector.
2. Start one Worker; confirm registration, a `CHUNK` assignment and `FOUND` on
   the dashboard.
3. Repeat with the medium and upper-bound vectors.
4. Start two or more Workers; confirm different ranges are assigned and the
   dashboard lists every Worker.
5. Kill a Worker mid-chunk; watch for the lease watchdog log
   `Lease watchdog re-queued N chunk(s)` and confirm the range is processed by a
   surviving Worker.
6. Start a second Worker during a run; confirm it registers and receives work.
7. With two Workers, let one find the password and confirm the other receives
   `ABORT` and exits.
8. Run the all-zero hash to confirm `NOT_FOUND` and clean Worker exits.
9. Connect the Flutter mobile Worker to the WebSocket port and repeat a small
   search.

No secret-password configuration or result is stored in the repository, so that
case cannot be verified from the available files. The same applies to speedup,
chunk-size and physical-device measurements; see the report notes below.

### 12.3 Flutter tests

`mobile_worker/test/` contains Dart tests (engine, keyspace, protocol, Cubit and
integration tests). They are Flutter-side tests and were not executed or audited
during this Java review.

## 13. Implemented requirements and bonuses

The table separates **implemented in code** from **verified by evidence**. A code
path existing is not treated as proof that a runtime test passed.

| Area | Status in code | Evidence |
|---|---|---|
| Coordinator + multiple Workers | Implemented | Code only; no automated Java test. |
| Dynamic Worker registration | Implemented | Registration handled on every new connection; no reconnect logic. |
| TCP communication and protocol | Implemented | Line protocol in `Protocol`; code only. |
| Keyspace generation and base-N mapping | Implemented | `KeyspaceUtil`; arithmetic only. |
| Dynamic chunk distribution | Implemented | `ChunkManager.nextChunk`; code only. |
| Parallel hashing per Worker | Implemented | `HashCracker` uses `availableProcessors()`. |
| Thread safety in the hash path | Implemented | Per-thread `MessageDigest`, atomics, no shared digest; no stress test. |
| SHA-256 hashing/comparison | Implemented | `MessageDigest` and `hexEquals`. |
| Heartbeats and lease timeout | Implemented | 6 s lease, 2 s watchdog interval. |
| Fault-tolerant reassignment | Implemented | `requeueTimedOut`; no failure-injection test recorded. |
| Disconnected Worker handling | Implemented | Socket close, status marking and lease expiry; code only. |
| Global cancellation | Implemented | Direct `ABORT` push and cancellation checks; **no measured 1 s result**. |
| `NOT_FOUND` after exhaustion | Implemented | Exhaustion checks in `ChunkManager`/`Coordinator`; code only. |
| Result and progress reporting | Implemented | Dashboard JSON and counters; retry accounting can inflate progress. |
| Bonus A: dashboard | Implemented | All required fields are exposed; not runtime-tested here. |
| Bonus B: mobile Worker | Java endpoint implemented | Flutter/Dart side exists but was not audited; no physical-device evidence. |

## 14. Known limitations

- **No automated Java tests, benchmarks or recorded run artefacts.** Results
  must be gathered during a live demonstration.
- **No physical multi-device evidence** is stored in the repository. Multiple
  local processes are not equivalent to multiple physical devices.
- **No worker reconnect.** If the Coordinator restarts, a Worker exits after
  detecting the closed socket.
- **Blocking socket sends.** The `ABORT` broadcast is synchronous; a stalled
  Worker socket can delay delivery to other Workers.
- **Trust in Worker results.** The Coordinator accepts a reported `FOUND`
  password and a `NOT_FOUND` completion without re-hashing the password or
  verifying that the full range was actually searched.
- **Retry accounting.** Work repeated after a lease timeout is counted again,
  so `totalHashesComputed` and progress can exceed the unique keyspace work.
- **Late results.** A result for a lease that has already expired is rejected,
  even if it is a genuine `FOUND`.
- **Disconnect status.** A Worker that sends `DISCONNECT` while still holding a
  chunk is marked `completed` if no password has been found yet; its lease is
  still recovered by the watchdog.
- **No graceful Coordinator shutdown** and no persistence of run state.
- **Protocol delimiter restriction.** Charsets, Worker IDs or hostnames
  containing `|` or newlines are not rejected and can corrupt messages.
- **Mobile background limits.** Android may suspend the Flutter Worker; this is
  not handled or verified in the Java code.

## 15. Repository layout

```text
distributed-hash-cracker/
├── src/hashcracker/
│   ├── common/
│   │   ├── Protocol.java
│   │   ├── KeyspaceUtil.java
│   │   └── HashCracker.java
│   ├── coordinator/
│   │   ├── Coordinator.java
│   │   ├── ChunkManager.java
│   │   ├── WorkerHandle.java
│   │   └── transport/
│   │       ├── WorkerTransport.java
│   │       ├── TcpWorkerTransport.java
│   │       ├── WebSocketServer.java
│   │       └── WebSocketWorkerTransport.java
│   └── worker/
│       └── Worker.java
├── dashboard/index.html
├── docs/mobile-worker-integration.md
├── mobile_worker/              # Flutter Android worker (Dart, out of Java scope)
├── bin/                        # compiled classes
├── Guide.md                    # deployment and technical guide
└── README.md
```

## 16. Report notes

The implementation exposes the data needed for a performance report, but the
repository does not contain the report itself or any measurements. To produce
one, run the same search with 1, 2, 3 and N **physical** devices and record
`totalHashesPerSec`, wall-clock time, chunk size, CPU model/core count and
failure-injection results. Do not report speedup or cancellation timing without
those measurements.

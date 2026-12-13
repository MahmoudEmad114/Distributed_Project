# Distributed Hash Cracker — Technical Guide

This guide explains how the Java implementation is structured, how a search
flows through the system, and how to build, run, test and troubleshoot it. It
complements [`README.md`](README.md).

> The Java sources compile successfully with `javac`. The repository does not
> include an automated Java test suite, benchmark data, execution logs or a
> performance report. Statements in this guide describe the implementation;
> they are not evidence that a runtime test passed.

## 1. Repository structure

```text
distributed-hash-cracker/
├── src/hashcracker/
│   ├── common/
│   │   ├── Protocol.java                  wire message constants and helpers
│   │   ├── KeyspaceUtil.java              N^L keyspace and base-N conversion
│   │   └── HashCracker.java               parallel SHA-256 cracking engine
│   ├── coordinator/
│   │   ├── Coordinator.java               servers, run state, dashboard, ABORT
│   │   ├── ChunkManager.java              chunk queue, leases, re-queueing
│   │   ├── WorkerHandle.java              per-Worker state and transport send
│   │   └── transport/
│   │       ├── WorkerTransport.java       transport interface
│   │       ├── TcpWorkerTransport.java    newline-delimited TCP transport
│   │       ├── WebSocketServer.java       RFC 6455 handshake and accept loop
│   │       └── WebSocketWorkerTransport.java  WebSocket frames and lifecycle
│   └── worker/
│       └── Worker.java                    desktop compute client
├── dashboard/
│   └── index.html                         live HTML/CSS/JS dashboard
├── docs/
│   └── mobile-worker-integration.md       mobile design note
├── mobile_worker/                         Flutter Android worker (Dart)
├── bin/                                   compiled classes
├── sources.txt                            generated compile source list
├── Guide.md
└── README.md
```

Flutter/Dart files are outside the scope of this Java guide.

## 2. Package and class responsibilities

| Class | Responsibility |
|---|---|
| `hashcracker.common.Protocol` | Defines message names (`REGISTER`, `REQUEST_CHUNK`, `HEARTBEAT`, `RESULT`, `DISCONNECT`, `REGISTER_OK`, `CHUNK`, `NO_MORE_WORK`, `SEARCH_COMPLETE`, `ABORT`) and provides `parse`/`build` for `\|`-separated lines. |
| `hashcracker.common.KeyspaceUtil` | Computes `N^L` with overflow detection and converts an integer index to a length-`L` candidate using positional base-N encoding. |
| `hashcracker.common.HashCracker` | Splits one `[start, end)` chunk across local threads. Each thread creates its own `MessageDigest`; cancellation and found state use atomics. |
| `hashcracker.coordinator.Coordinator` | CLI entry point, argument validation, run state (`found`, `notFound`, counters, timings), TCP and WebSocket accept paths, message dispatcher, lease watchdog, dashboard HTTP handlers and `ABORT` broadcast. |
| `hashcracker.coordinator.ChunkManager` | Synchronized chunk allocation. Maintains a pending deque and a lease map keyed by `start:end`, validates lease ownership, re-queues expired leases and reports exhaustion. |
| `hashcracker.coordinator.WorkerHandle` | Immutable Worker identity plus volatile status/throughput fields and a synchronized `send`. |
| `hashcracker.coordinator.transport.WorkerTransport` | Transport-neutral contract used by the Coordinator. |
| `hashcracker.coordinator.transport.TcpWorkerTransport` | Reads/writes one UTF-8 protocol line per TCP message. |
| `hashcracker.coordinator.transport.WebSocketServer` | Validates the HTTP upgrade, computes `Sec-WebSocket-Accept`, and starts one handler per connection. |
| `hashcracker.coordinator.transport.WebSocketWorkerTransport` | Parses masked client frames, reassembles fragmented text messages, handles ping/pong/close, queues incoming lines and writes server text frames. |
| `hashcracker.worker.Worker` | Connects to the Coordinator, registers, requests chunks, runs `HashCracker`, sends heartbeats/results, handles `ABORT`, and disconnects. |

Nested types (`HashCracker.ChunkResult`, `ChunkManager.Chunk`,
`ChunkManager.Lease`, `Coordinator.WorkerContext`) are implementation details of
the enclosing class.

## 3. Main execution flow

```text
Coordinator.main
  -> validateArgs
  -> new Coordinator().start(...)
       -> KeyspaceUtil.keyspaceSize
       -> new ChunkManager(totalKeyspace, chunkSize)
       -> startLeaseWatchdog            (daemon, 2 s loop)
       -> startDashboard               (HTTP server)
       -> startWebSocketServer         (optional mobile endpoint)
       -> startTcpServer               (blocking accept loop)
            -> per connection: new Thread(handleWorker)

Worker.main
  -> new Socket(coordinatorHost, port)
  -> send REGISTER
  -> start reader daemon thread
  -> mainLoop
       -> send REQUEST_CHUNK
       -> receive CHUNK / NO_MORE_WORK / SEARCH_COMPLETE / ABORT
       -> processChunk
            -> HashCracker.crackRange
            -> heartbeats while running
            -> RESULT
       -> repeat until ABORT / SEARCH_COMPLETE / socket closed
  -> send DISCONNECT, close socket
```

## 4. Coordinator lifecycle

1. `main` accepts 3–7 arguments:
   `targetHash length workerPort [dashboardPort] [charset] [chunkSize] [webSocketPort]`.
2. `validateArgs` checks:
   - target hash is 64 hexadecimal characters;
   - length is positive;
   - all ports are in `1..65535` and mutually distinct;
   - charset is non-empty and has no duplicate characters;
   - chunk size is positive;
   - `N^L` fits in a signed `long`.
3. `start` lower-cases the target hash, computes the keyspace, creates the
   `ChunkManager`, records `startTime`, and starts services.
4. The lease watchdog is a daemon thread. Every 2 seconds it calls
   `requeueTimedOut(6000)` unless a password has already been found, and marks
   Workers `disconnected` after 12 seconds without a valid heartbeat.
5. The dashboard is an `HttpServer` bound to the configured port. `/api/status`
   returns JSON; every other path serves `dashboard/index.html`.
6. The WebSocket server binds the mobile port. A bind failure is logged but does
   not stop the TCP/dashboard services.
7. The TCP server accepts connections forever. Each accepted socket gets a
   daemon thread running `handleWorker`.

The Coordinator has no graceful shutdown routine; stopping the JVM closes the
listeners and sockets.

## 5. Worker lifecycle

1. `Worker.main` reads `<coordinatorHost> <coordinatorPort> [workerId]`.
2. If no ID is supplied, it builds `<hostname>-<six UUID chars>`.
3. `run` opens a TCP socket with `TCP_NODELAY`, creates UTF-8 reader/writer
   streams, prints a banner, and sends `REGISTER|workerId|hostname|cores`.
4. A daemon reader thread continuously reads protocol lines into a
   `LinkedBlockingQueue`. A socket close places the `__SOCKET_CLOSED__` sentinel
   in that queue.
5. `mainLoop` repeats:
   - send `REQUEST_CHUNK`;
   - take the next message;
   - on `CHUNK`, call `processChunk`;
   - on `NO_MORE_WORK`, sleep 500 ms and request again;
   - on `SEARCH_COMPLETE`, print the outcome and stop;
   - on `ABORT`, print the password notification and stop;
   - on the socket-closed sentinel, print the disconnect and stop.
6. `processChunk` submits `HashCracker.crackRange` to a single-thread executor.
   While the future is incomplete it polls the incoming queue with a 1-second
   timeout, handles `ABORT`/close by setting the cancellation flag, and sends a
   heartbeat. On completion it sends:
   - `RESULT ... FOUND ...` when `result.found` is true;
   - `RESULT ... NOT_FOUND ...` otherwise, unless a global abort occurred.
7. On exit the Worker sends `DISCONNECT` and closes the socket. There is no
   automatic reconnect.

## 6. Registration and communication flow

### 6.1 Registration

```text
Worker                          Coordinator
  |------- REGISTER|id|host|cores --->|
  |                                   | create WorkerHandle
  |                                   | replace an older transport with same id
  |<------ REGISTER_OK (WebSocket) ---|
  |                                   |
  |------- REQUEST_CHUNK ------------>|
  |<------ CHUNK|... -----------------|
```

TCP Workers do not receive `REGISTER_OK`; the Java Worker does not expect it.
If the Coordinator has already found a password, a newly registered Worker
immediately receives `ABORT|password`.

### 6.2 Message handling

`Coordinator.handleWorker` reads lines until EOF or `DISCONNECT`. Each line is
parsed with `Protocol.parse` and dispatched by the first field:

- `REGISTER`: validates four fields, stores/replaces the WorkerHandle, records
  the remote IP, and sends `ABORT` if the search is already complete.
- `REQUEST_CHUNK`: refreshes `lastSeen`; sends `ABORT` on a completed search,
  `SEARCH_COMPLETE|NOT_FOUND` on exhaustion, a `CHUNK` when work exists, or
  `NO_MORE_WORK` when all remaining chunks are currently leased.
- `HEARTBEAT`: validates the lease, accounts for hash deltas, updates
  `lastHashCount`, `lastSeen` and per-Worker throughput.
- `RESULT`: validates fields and lease ownership, accounts for remaining hash
  deltas, completes the lease, and processes `FOUND` or `NOT_FOUND`.
- `DISCONNECT`: updates the Worker status, closes the transport and ends the
  connection loop.
- Unknown messages are logged and ignored. Malformed messages are logged and
  the connection loop continues.

## 7. Chunk allocation and completion

The keyspace is the half-open integer interval `[0, N^L)`. A chunk is itself a
half-open range `[start, end)` and its identity is the pair `start:end`.

`ChunkManager.nextChunk(workerId)` is `synchronized`:

1. Poll the `pending` deque. Re-queued chunks are placed at the front, so
   recovered work is handed out first.
2. If none are pending and `nextChunkStart < totalKeyspace`, create a new range
   of at most `chunkSize` candidates and advance `nextChunkStart`.
3. Store a `Lease` for the range in the lease map and return the chunk.

Worker processing:

1. The Coordinator sets the Worker to `working`, resets `lastHashCount` and
   sends `CHUNK|start|end|target|charset|length`.
2. The Worker hashes every index in `[start, end)` using
   `KeyspaceUtil.indexToString`.
3. If it finds a match, it sends `RESULT ... FOUND ...`. Otherwise it sends
   `RESULT ... NOT_FOUND ...`.
4. `ChunkManager.complete` accepts the result only when a lease exists for that
   exact range and its `workerId` matches the sender.
5. A successful completion removes the lease. If no pending work and no leases
   remain, `isExhausted()` is true and the Coordinator transitions to
   `notFound` (unless a password was found).

`NO_MORE_WORK` is not a terminal state. It means the keyspace has not been
exhausted, but every remaining chunk is currently leased. The Worker retries
after 500 ms.

`SEARCH_COMPLETE|NOT_FOUND` is terminal. It is sent when exhaustion is detected
in response to a chunk request, or when the final `NOT_FOUND` result completes
the last outstanding lease.

## 8. Heartbeat and lease mechanism

- A lease is created when a chunk is assigned and records the Worker ID and the
  current time.
- The Worker sends `HEARTBEAT|start|end|hashesDoneInChunk` about once per second
  while its cracking future is incomplete.
- `ChunkManager.heartbeat` updates the lease only if the sending Worker still
  owns that `start:end` range.
- The Coordinator computes per-Worker throughput from the increase in
  `hashesDoneInChunk` since the previous heartbeat and the elapsed time since
  `lastSeen`.
- The watchdog runs every 2 seconds and calls `requeueTimedOut(6000)`.
- A lease with no accepted heartbeat for more than 6 seconds is removed from the
  lease map and its chunk is placed at the front of the pending deque.
- After 12 seconds without a valid heartbeat, the Worker is marked
  `disconnected` for dashboard purposes.

The Worker is not notified that its lease expired. It continues computing and
any later heartbeat/result for that range is rejected because the lease is gone
or now belongs to another Worker.

## 9. Fault tolerance and reassignment

Fault tolerance is based on lease expiry rather than socket failure alone:

1. A crashed, suspended or disconnected Worker stops sending heartbeats.
2. The watchdog requeues its leased ranges after the lease timeout.
3. `nextChunk` gives the recovered range to another Worker.
4. Late results from the original Worker are rejected by the ownership check.

When a socket closes, `handleWorker`'s `finally` block marks the Worker
`disconnected` unless it is already `found`, `completed`, `aborted` or
`disconnected`. The lease itself is still recovered by the watchdog.

Important consequences:

- The old Worker may continue consuming CPU on a range that has been reassigned.
- If a Worker finds the password after its lease has expired, its `FOUND`
  result is rejected; the range must be searched again by the new owner.
- Reassigning and recomputing a range is counted again in
  `totalHashesComputed`, so progress can exceed the unique work actually done.

## 10. Parallel hashing and thread management

`HashCracker.crackRange` receives a chunk range, target hash, charset, length, a
cancellation `AtomicBoolean` and a shared per-chunk `AtomicLong`.

1. `threads = min(availableProcessors(), rangeSize)`.
2. The range is divided into contiguous sub-ranges of roughly equal size.
3. A fixed thread pool of that size is created.
4. Each task creates its own `MessageDigest` instance inside the task, then
   hashes its sub-range. No `MessageDigest` is shared.
5. Progress is added to the shared counter every 256 candidates and the
   remainder is flushed in a `finally` block.
6. Cancellation is checked at the start and every 256 candidates using
   `cancelFlag` and a local found flag.
7. A match publishes the password with `AtomicReference.compareAndSet`, sets the
   found flag and cancellation flag, then stops that thread.
8. The pool is shut down after all tasks finish; exceptions are propagated.

The hash loop itself uses no locks. Synchronization exists elsewhere:
`WorkerHandle.send`, the transport writers, `ChunkManager` methods and the
dashboard state reads.

The desktop Worker submits one chunk at a time to a single-thread executor;
parallelism comes from `HashCracker`'s internal thread pool. The Flutter Worker
has a separate Dart implementation and is not covered by this Java guide.

## 11. FOUND and NOT_FOUND handling

### FOUND

1. `HashCracker` returns `ChunkResult(found=true, password, hashes)`.
2. The Worker sends `RESULT|start|end|FOUND|password|hashesComputed`.
3. The Coordinator completes the lease and updates hash counters.
4. Inside `synchronized (found)`, if no result has been accepted yet, it stores
   the password and Worker ID, records `completionTime`, sets `found`, marks the
   Worker `found`, and calls `broadcastAbort(password)`.
5. Every registered Worker receives `ABORT|password`. Workers cancel their
   current chunk and exit.
6. The dashboard shows the `FOUND` banner with the password and reporting
   Worker.

The Coordinator does not recompute the hash of the reported password, so a
malformed or dishonest Worker result is trusted.

### NOT_FOUND

`notFound` is set in two places:

- a chunk request finds no pending work and `isExhausted()` is true;
- a `NOT_FOUND` result completes the last outstanding lease and
  `isExhausted()` is true.

The transition is guarded by `synchronized (found)` and by checks on both
`found` and `notFound`. The requesting Worker receives
`SEARCH_COMPLETE|NOT_FOUND`; other Workers receive it when they next request
work. The dashboard shows the `NOT_FOUND` banner.

A Worker that reports `NOT_FOUND` is trusted to have searched its entire range;
the Coordinator does not verify the reported hash count or coverage.

## 12. Global cancellation

The Coordinator pushes `ABORT|password` directly over every open transport; it
does not wait for Workers to poll for a status. The desktop Worker's reader
thread immediately queues the line, and the processing loop notices it on its
next queue poll. The hash workers check the cancellation flag at least every 256
candidates.

This is the code-level cancellation path. **No measurement demonstrating the
strict one-second limit is stored in the repository.** Potential delay sources
include:

- a blocking `send` to a slow or dead socket during the ABORT broadcast;
- the 256-candidate cancellation check granularity on a very slow device;
- OS scheduling and network latency;
- Android background restrictions for the mobile Worker.

The Worker deliberately sends no `RESULT` for a chunk cancelled by another
Worker's `ABORT`. The Coordinator still broadcasts to the Worker that found the
password; that Worker exits after sending its result.

## 13. Dashboard data flow

```text
dashboard/index.html
  -> GET /api/status every 1000 ms
  -> Coordinator.handleStatus builds JSON from in-memory state
  -> browser renders cards, progress bar, banners and Worker table
```

Fields and meaning:

| JSON field | Source |
|---|---|
| `found`, `notFound`, `password`, `foundBy` | Coordinator run state |
| `targetHash`, `charset`, `length` | Startup configuration |
| `percentComplete` | `totalHashesComputed / totalKeyspace`, capped at 100 |
| `totalHashesComputed`, `totalKeyspace` | Atomic counter and computed keyspace |
| `elapsedSec` | Current time or completion time minus start time |
| `averageHashesPerSec` | Total hashes divided by elapsed seconds |
| `workers[]` | Snapshot of every `WorkerHandle` |
| `totalHashesPerSec` | Sum of working Workers, or the average after completion |

`percentComplete` is based on hashes, not chunks. Because retried ranges are
counted again, it can reach 100% before every unique candidate has been searched
exactly once.

## 14. Mobile Worker integration

The Java side provides a second entry point; it does not contain a separate task
manager.

1. `WebSocketServer` accepts a TCP socket and performs the HTTP upgrade.
2. `WebSocketWorkerTransport` validates masked client frames, reassembles text
   messages, handles ping/pong/close, and exposes the same `readMessage`/`send`
   contract as the TCP transport.
3. The transport is passed to `Coordinator.handleWorker`, so registration,
   chunk leasing, heartbeats, results, fault tolerance and `ABORT` are shared
   with Java Workers.
4. WebSocket clients receive `REGISTER_OK` after a successful registration.
5. The protocol payload is unchanged; one text frame carries one line.

The Flutter app in `mobile_worker/` connects to the WebSocket port (default
5001), registers, requests chunks, hashes in Dart isolates and reports results.
Its Dart implementation and its tests were not audited for this Java guide. Live
testing is required for Android background behavior and cancellation timing.

Run it from `mobile_worker/`:

```powershell
flutter pub get
flutter run -d <android-device-id>
```

## 15. Build, run and test

### 15.1 Prerequisites

- A JDK with `javac` and `java` (the audit used OpenJDK 25.0.1).
- All machines on the same LAN for a multi-device run.
- Flutter SDK and an Android device only for the mobile bonus.

### 15.2 Build

PowerShell, from the repository root:

```powershell
Get-ChildItem -Recurse src -Filter *.java |
  ForEach-Object { $_.FullName } |
  Set-Content sources.txt

javac -d bin (Get-Content sources.txt)
```

Bash:

```bash
javac -d bin $(find src -name "*.java")
```

### 15.3 Run the Coordinator

```powershell
java -cp bin hashcracker.coordinator.Coordinator `
  <targetHash> <length> 5000 8081 `
  "abcdefghijklmnopqrstuvwxyz0123456789" 500000 5001
```

The optional arguments are dashboard port, charset, chunk size and WebSocket
port. They must be supplied in that order; you cannot skip an earlier optional
argument and set a later one.

### 15.4 Run a Worker

```powershell
java -cp bin hashcracker.worker.Worker 127.0.0.1 5000 worker1
```

For another physical machine, replace `127.0.0.1` with the Coordinator's LAN
IPv4 address and give every Worker a unique ID.

### 15.5 Run the mobile Worker

```powershell
cd mobile_worker
flutter pub get
flutter run -d <android-device-id>
```

Use the Coordinator's LAN IP and port `5001`.

### 15.6 Test vectors and checklist

With the default charset and `L=5`:

| Case | Password | SHA-256 |
|---|---|---|
| Lower bound | `aaaaa` | `ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2` |
| Medium | `z9x2a` | `4bb69746315810346f5e4262a0c4e3bc5ee6e609625c9afee2b32b9e06fbd75f` |
| Upper bound | `99999` | `fd5f56b40a79a385708428e7b32ab996a681080a166a2206e750eb4819186145` |
| Not found | absent | `0000000000000000000000000000000000000000000000000000000000000000` |

Checklist:

- [ ] Coordinator starts and prints its configuration.
- [ ] Worker 1 registers and appears on the dashboard.
- [ ] A second Worker registers mid-run and receives different work.
- [ ] Lower-bound, medium and upper-bound vectors return `FOUND`.
- [ ] The all-zero target returns `NOT_FOUND`.
- [ ] Killing a Worker causes `Lease watchdog re-queued ...`.
- [ ] A surviving Worker completes the reassigned range.
- [ ] Finding a password triggers `ABORT` on the other Workers.
- [ ] Mobile Worker registers and completes a small chunk over WebSocket.

There is no Java test runner. Run the checklist manually and record timings,
hash rates, device names and chunk sizes if they are needed for the report.

## 16. Troubleshooting

### Coordinator exits or refuses to start

- Check that exactly 3–7 arguments were supplied in the documented order.
- The hash must be exactly 64 hexadecimal characters.
- Worker, dashboard and WebSocket ports must be different.
- The charset must be non-empty and contain no duplicate characters.
- `N^L` must fit in a signed 64-bit `long`; reduce length or charset size.
- A TCP port bind failure is printed by `main`. Check for another process using
  the port.

### Dashboard is unavailable or shows no page

- Run the Coordinator from the repository root; the static handler reads
  `dashboard/index.html` relative to the current directory.
- Confirm the dashboard port argument and `http://<coordinator-ip>:<port>`.
- Allow the port through the firewall.
- The dashboard has no authentication; use it only on a trusted network.

### Worker cannot connect

- Confirm the Coordinator is running and listening on the expected TCP port.
- Use the Coordinator's LAN IP, not `127.0.0.1`, from another machine.
- Test with `Test-NetConnection <ip> -Port 5000`.
- Allow inbound TCP 5000 in the Coordinator firewall.
- Ensure the Worker and Coordinator versions use the same protocol.

### Worker connects but receives no work

- `NO_MORE_WORK` means all remaining chunks are currently leased; the Worker
  retries every 500 ms.
- A chunk size larger than the keyspace produces a single large chunk, which can
  delay visible progress.
- Check the Coordinator console for registration and malformed-message logs.

### Search ends with `NOT_FOUND` unexpectedly

- Verify that the charset contains every character of the password and that the
  length is correct.
- Verify that the target hash belongs to a candidate inside `[0, N^L)`.
- The Coordinator trusts Worker `NOT_FOUND` results and does not verify range
  coverage; a faulty Worker can terminate the search early.

### Progress reaches 100% or throughput looks inflated

- Progress is derived from reported hashes, not unique completed candidates.
- Reassigned ranges are counted again, so retries can inflate both progress and
  aggregate throughput.

### Worker hangs or exits unexpectedly

- The Worker has no reconnect logic. Restart it if the Coordinator restarts.
- The Worker has no socket read timeout; a half-open connection can block the
  main loop.
- A malformed `CHUNK` or unexpected exception terminates the Worker. Check the
  Coordinator log and restart it.

### WebSocket / mobile connection fails

- Use the WebSocket port (default 5001), not the Java TCP port.
- The handshake requires a standard WebSocket upgrade request; ordinary HTTP
  clients receive `400 Bad Request`.
- If the Coordinator logs that the WebSocket endpoint could not start, choose a
  different seventh argument.
- Android devices must be on the same LAN and the port must be allowed through
  the firewall.

### Coordinator does not stop after a startup error

- The dashboard uses a non-daemon cached thread pool. If a later startup step
  fails, stop the JVM manually. See the audit report for details.

## 17. Network deployment example

```text
                 Coordinator Laptop
                    192.168.1.4
                         |
                   TCP Port 5000
                         |
          +--------------+--------------+
          |              |              |
       Worker 1       Worker 2       Worker 3
       Laptop 2       Laptop 3       Laptop 4
          |              |              |
          +--------------+--------------+
                         |
                  Shared Keyspace
                  Distributed Chunks
```

Steps:

1. Connect all laptops to the same Wi-Fi/LAN.
2. Find the Coordinator's IPv4 address with `ipconfig`.
3. Start the Coordinator and allow inbound TCP 5000, 8081 and 5001.
4. Start one Worker per laptop using the Coordinator's LAN IP.
5. Open `http://192.168.1.4:8081` from any laptop on the LAN.
6. Keep the Coordinator terminal running for the whole experiment.

The Coordinator binds its server sockets to the wildcard address, so it listens
on all interfaces; the firewall and LAN routing still determine reachability.

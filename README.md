# Parallel & Distributed Hash Cracker

A working Java implementation of the project spec: a **Coordinator** (master node) that
owns the keyspace and hands out work dynamically, and **Worker** nodes that crack
chunks across every local physical core, plus the **Bonus A live monitoring dashboard**
(plain HTML/CSS/JS, served straight from the coordinator — no build step, no npm).

Tested and compiled against **JDK 17+** (no external dependencies — just `javac`/`java`).

## 1. Project layout

```
distributed-hash-cracker/
├── src/hashcracker/
│   ├── common/
│   │   ├── Protocol.java       # the wire protocol shared by coordinator & workers
│   │   ├── KeyspaceUtil.java   # index <-> candidate-string conversion (base-N)
│   │   └── HashCracker.java    # the thread-safe, lock-free SHA-256 brute-force engine
│   ├── coordinator/
│   │   ├── Coordinator.java    # TCP + WebSocket servers, dashboard, ABORT broadcast
│   │   ├── ChunkManager.java   # chunk queue, leases, fault-tolerant re-queueing
│   │   ├── WorkerHandle.java   # per-connected-worker state (transport-neutral)
│   │   └── transport/          # WorkerTransport + TCP/WebSocket adapters
│   └── worker/
│       └── Worker.java         # compute client: registers, pulls chunks, reports back
├── dashboard/
│   └── index.html              # Bonus A dashboard (fetches /api/status every second)
├── mobile_worker/              # Flutter Android mobile worker (see its README)
├── docs/
│   └── mobile-worker-integration.md
├── bin/                        # compiled .class files land here
└── README.md
```

## 2. Build

From the `distributed-hash-cracker/` directory:

```bash
javac -d bin $(find src -name "*.java")
```

(On Windows, use `for /r src %f in (*.java) do @echo %f > sources.txt` + `javac -d bin @sources.txt`,
or just let your IDE compile the `src/` tree into `bin/`.)

Do this **on every team member's machine** — the hardware policy requires each
physical device to run its own JVM.

## 3. Run — single machine, quick check

Terminal 1 (coordinator), from the project root so the relative
`dashboard/index.html` path resolves:

```bash
java -cp bin hashcracker.coordinator.Coordinator <targetHashHex> <length> <workerPort> [dashboardPort] [charset] [chunkSize] [webSocketPort]

# Example — the "Lower bound" test vector (password "aaaaa"):
java -cp bin hashcracker.coordinator.Coordinator \
  ed968e840d10d2d313a870bc131a4e2c311d7ad09bdf32b3418147221f51a6e2 5 5000 8080
```

The optional 7th argument is the mobile WebSocket port (default `5001`). It
must differ from the Java-worker port and the dashboard port.

Terminal 2 (worker):

```bash
java -cp bin hashcracker.worker.Worker <coordinatorHost> <coordinatorPort> [workerId]

java -cp bin hashcracker.worker.Worker 127.0.0.1 5000 worker1
```

Open **http://localhost:8080** for the live dashboard.

## 4. Run — the mandatory physical multi-device demo

1. Pick one teammate's laptop to run the **Coordinator**. Find its LAN IP
   (`ip addr` / `ifconfig` / `ipconfig`).
2. On every other teammate's **physical** machine, run a **Worker** pointing at
   that IP: `java -cp bin hashcracker.worker.Worker <coordinator-LAN-IP> 5000 <name>`.
3. Open `http://<coordinator-LAN-IP>:8080` from any device on the LAN to watch
   the dashboard — connected devices, live per-device and aggregate hashes/sec,
   and percent of keyspace searched, updating once a second.
4. For the fault-injection test: force-kill a worker process, close its lid,
   or disable its Wi-Fi mid-run. Watch the coordinator's console log a
   `"Lease watchdog re-queued N chunk(s)"` message — that exact range is handed
   to a surviving device with no lost work.
5. For the speedup comparison: run the same search with 1 worker, then with the
   full team's workers connected, and read the aggregate hashes/sec off the
   dashboard (or the coordinator's `/api/status` JSON) for your report's
   speedup chart.

## 5. How the spec's requirements map to the code

| Spec requirement | Where it lives |
|---|---|
| **Req 1** — thread-safe, lock-free parallelism, per-thread `MessageDigest` | `HashCracker.crackRange` — one fresh `MessageDigest` per thread, no shared locks, cancellation checked via `AtomicBoolean`/`AtomicLong` only |
| Keyspace as `[0, N^L-1]` | `KeyspaceUtil` |
| Dynamic chunk distribution | `ChunkManager.nextChunk` |
| **Req 2** — heartbeats, lease expiry, re-queueing crashed/disconnected work | `ChunkManager.requeueTimedOut` + `Coordinator.startLeaseWatchdog` (checked every 2s, 6s lease timeout) |
| Dynamic worker registration mid-execution | `Protocol.REGISTER`, handled identically whenever a new socket connects — no special-casing for "join mid-run" |
| **Req 3** — global cancellation within 1s | `Coordinator.broadcastAbort` pushes `ABORT` directly over every open socket the instant a match is reported; `Worker` polls its incoming queue every 1s (and the hash loop checks the flag every 256 iterations) while mid-chunk |
| Bonus A — live dashboard | `Coordinator.startDashboard` (embedded `com.sun.net.httpserver.HttpServer`, zero extra dependencies) serving `/api/status` JSON + `dashboard/index.html` |
| Bonus B — heterogeneous mobile worker | `mobile_worker/` Flutter app + `coordinator/transport/WebSocket*`; same `Protocol`, same `ChunkManager`, same ABORT broadcast |

## 6. Standard test vectors

All four deterministic vectors from the spec were used to validate this
implementation during development:

- **Lower bound** (`L=5`, target → `aaaaa`): found at index 0 immediately — confirms
  index 0 isn't accidentally skipped.
- **Upper bound** (`L=5`, target → `99999`): found at the very last index `N^L - 1`.
- **Medium run** (`L=5`, target → `z9x2a`): used to compare 1-worker vs. multi-worker
  wall-clock time for the speedup chart, and to exercise mid-run `ABORT`.
- **Exhaustion** (all-zero hash, `NOT_FOUND`): the coordinator sends
  `SEARCH_COMPLETE|NOT_FOUND` once every chunk is accounted for with no match —
  every worker exits cleanly, no deadlock.

The **cluster stress** vector (live, instructor-supplied `L=6`) is run the same
way; just pass its hash and `length=6` as the coordinator's arguments.

The Flutter Mobile Worker reuses the same lower-bound, upper-bound and medium
vectors in `mobile_worker/test/hash_cracker_engine_test.dart`, so both the Java
and Dart implementations are checked against identical expectations.

## 7. Report (25%) — what to pull from this implementation

- **Hardware specs per device**: print from each worker's console banner
  (`Cores: N`) plus whatever `lscpu`/`System Information` you capture manually.
- **Speedup charts**: hit `http://<coordinator-ip>:8080/api/status` (or just read
  the dashboard) at 1, 2, 3, and N workers connected and record
  `totalHashesPerSec`.
- **Chunk-size trade-off**: the 6th CLI argument to the coordinator is the chunk
  size — smaller chunks reduce straggler delay (a slow device never holds up the
  whole cluster for long) but increase the rate of `REQUEST_CHUNK`/`CHUNK`
  round-trips; larger chunks do the opposite. Running the same search at two or
  three chunk sizes and timing it gives you real numbers for this analysis.
- **Fault tolerance & cancellation protocol**: described in section 5 above —
  point to `ChunkManager.requeueTimedOut` and `Coordinator.broadcastAbort`.

## 8. Bonus B — Flutter Android Mobile Worker (implemented)

`mobile_worker/` contains a real Flutter worker, not just a monitoring client. It
registers with the *same* Coordinator, requests chunks, hashes them with SHA-256
in Dart isolates, sends heartbeats and reports results/ABORT exactly like a Java
Worker.

### What changed on the Java side

The original TCP listener, protocol lines, chunk leasing, dashboard and ABORT
broadcast were preserved. The additions are:

- `src/hashcracker/coordinator/transport/WorkerTransport.java` — shared
  send/receive/lifecycle contract;
- `TcpWorkerTransport` — the original line-based framing;
- `WebSocketServer` + `WebSocketWorkerTransport` — a dependency-free RFC 6455
  endpoint for mobile clients;
- `Coordinator` now routes both transports through one message loop, and
  `WorkerHandle` sends through the transport abstraction;
- `ChunkManager` now validates that heartbeat/result senders still own the lease.

No new Java dependencies or build-system changes were introduced. See
[`docs/mobile-worker-integration.md`](docs/mobile-worker-integration.md) for the
design and [`mobile_worker/README.md`](mobile_worker/README.md) for Flutter setup,
architecture, APK build and tests.

### Flutter structure

The mobile app uses a small feature-first layout: `features/worker/data`
(WebSocket transport, protocol models, SHA-256 isolate engine),
`features/worker/logic` (one `WorkerCubit` plus `WorkerState`) and
`features/worker/ui` (connection screen and dashboard). Shared colors, theme,
responsive helpers and widgets live in `core/`. There is no separate domain
layer, repository interface or use-case layer; the Cubit calls the concrete
repository and hash engine directly. See `mobile_worker/README.md` for the full
tree.

### Run the mobile worker

```powershell
# Coordinator: raw TCP 5000, dashboard 8081, mobile WebSocket 5001
java -cp bin hashcracker.coordinator.Coordinator <hash> <length> 5000 8081 "abcdefghijklmnopqrstuvwxyz0123456789" 500000 5001

cd mobile_worker
flutter pub get
flutter run -d <android-device-id>
```

Enter the Coordinator's LAN IP and the mobile port `5001`. Build an APK with
`flutter build apk --release`.

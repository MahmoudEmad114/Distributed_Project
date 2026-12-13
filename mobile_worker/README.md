# Mobile Worker (Flutter)

An Android worker for the Java **Distributed Hash Cracker**. It connects to the
existing Coordinator over WebSocket, receives real chunk assignments, performs
SHA-256 brute force in Dart isolates, sends heartbeats and results, and stops
when the Coordinator broadcasts an ABORT.

The mobile worker does not own the job configuration and does not duplicate the
Coordinator's chunk manager. It only processes the ranges it is given.

## Prerequisites

| Requirement | Version / notes |
|---|---|
| Flutter | 3.47.2 stable (Dart 3.13.2) |
| Java | JDK 17 or newer |
| Android | Flutter default `minSdk`; `INTERNET` permission and cleartext traffic are enabled |
| Network | Phone and Coordinator on the same Wi-Fi/LAN |

Packages declared in `pubspec.yaml` (no extra runtime package is needed):

| Package | Use |
|---|---|
| `flutter_bloc` | Cubit and application state |
| `crypto` | SHA-256 |
| `web_socket_channel` | WebSocket transport |
| `cupertino_icons` | Default Flutter icon set |

## Project structure

```text
mobile_worker/lib/
├── core/
│   ├── constants/app_constants.dart       # timeouts, heartbeat interval, defaults
│   ├── responsive/app_responsive.dart     # 390 x 844 base, w()/h()/sp()
│   ├── theme/                             # colors, text styles, ThemeData
│   ├── utils/formatters.dart              # count/rate/percent/clock formatting
│   └── widgets/                           # cards, button, badge, text field, rows
├── features/worker/
│   ├── data/
│   │   ├── models/
│   │   │   ├── chunk.dart                 # ChunkTask + ChunkRunResult
│   │   │   ├── coordinator_event.dart     # typed coordinator messages
│   │   │   └── worker_protocol.dart       # Java protocol encoder/decoder
│   │   ├── datasources/
│   │   │   ├── hash_cracker_engine.dart   # isolates, SHA-256, cancellation
│   │   │   ├── keyspace_util.dart         # Dart port of Java KeyspaceUtil
│   │   │   └── worker_socket_datasource.dart
│   │   └── worker_repository.dart         # transport + protocol + typed events
│   ├── logic/
│   │   ├── worker_cubit.dart              # connection, chunks, timers, state
│   │   └── worker_state.dart              # WorkerState, WorkerStatus, ActivityEntry
│   └── ui/
│       ├── screens/connection_screen.dart # IP + port
│       ├── screens/worker_screen.dart     # dashboard
│       └── widgets/worker_status_style.dart
├── injection_container.dart               # builds the Cubit dependency graph
└── main.dart                              # app entry point
```

Responsibilities:

- **Data** — WebSocket transport, Java protocol encoding/decoding, keyspace and
  SHA-256 hashing. No Flutter imports in the engine.
- **Logic** — one `WorkerCubit` owns connection lifecycle, chunk execution,
  heartbeat/request timers, cancellation and the UI state.
- **UI** — widgets only read `WorkerState` and call Cubit methods. No hashing and
  no protocol logic in the UI.

## Running the Java project

Compile the Java sources from the repository root:

```powershell
Get-ChildItem -Recurse src -Filter *.java | ForEach-Object { $_.FullName } | Set-Content sources.txt
javac -d bin (Get-Content sources.txt)
```

Start the Coordinator (run it from the project root so `dashboard/index.html`
resolves):

```powershell
java -cp bin hashcracker.coordinator.Coordinator `
  <targetHashHex> <length> <workerPort> [dashboardPort] [charset] [chunkSize] [webSocketPort]
```

Example with the `cab` test vector, raw TCP on 5000, dashboard on 8081 and the
mobile WebSocket endpoint on 5001:

```powershell
java -cp bin hashcracker.coordinator.Coordinator `
  6548d955790a22925c1e23508ec4e2bffb8e45d80261b4b2c1f9d8c9b0d152b6 `
  3 5000 8081 abc 5 5001
```

Start a regular Java Worker against the raw TCP port:

```powershell
java -cp bin hashcracker.worker.Worker 127.0.0.1 5000 worker-1
```

The WebSocket endpoint is the optional 7th argument. It defaults to `5001` and
must differ from the Java-worker port and the dashboard port. If the WebSocket
port cannot be opened, the Coordinator logs a warning but keeps the TCP worker
and dashboard running.

Both listeners feed the same `Coordinator.handleWorker` loop, so chunk
distribution, heartbeats, leasing and ABORT are handled once for Java TCP
workers and Flutter WebSocket workers.

### Network and firewall

- The Coordinator binds the raw TCP, dashboard and WebSocket ports on all
  interfaces, so a phone can connect through the laptop's LAN IP.
- Allow inbound TCP for the WebSocket port (default `5001`) in the host
  firewall. On Windows, the first run usually prompts; otherwise create an
  inbound rule:

  ```powershell
  New-NetFirewallRule -DisplayName "Hash Cracker WebSocket" -Direction Inbound -Protocol TCP -LocalPort 5001 -Action Allow
  ```

- Do not enter `127.0.0.1` on the phone; that points to the phone itself. Use
  the laptop's LAN IPv4 address (`ipconfig`).

## Running the Mobile Worker

```powershell
cd mobile_worker
flutter pub get
flutter run -d <android-device-id>
```

In the app:

1. Enter the **Coordinator IP address** — the laptop's LAN address, for example
   `192.168.1.10`.
2. Enter the **Port** — the WebSocket port, default `5001`.
3. Press **Connect**.

The app registers, requests work and shows the dashboard. You do not enter a
hash, charset or length; those are the Coordinator's job configuration.

## Building the APK

```powershell
cd mobile_worker
flutter build apk --release
```

The APK is written to:

```text
mobile_worker/build/app/outputs/flutter-apk/app-release.apk
```

Install it on a connected phone with:

```powershell
flutter install --release
```

If Android licenses have not been accepted on the machine:

```powershell
flutter doctor --android-licenses
```

## Communication flow

The app reuses the existing Java protocol exactly; no field names or message
types were added.

1. **Register** — after the WebSocket opens, the app sends
   `REGISTER|workerId|hostname|cores`.
2. **Request work** — the app sends `REQUEST_CHUNK`. When no chunk is free the
   Coordinator sends `NO_MORE_WORK` and the app retries after a short delay.
3. **Chunk assignment** — the Coordinator sends
   `CHUNK|start|end|targetHex|charset|length`. The range is half-open:
   `[start, end)`, end exclusive.
4. **Hashing** — the chunk is split into contiguous sub-ranges, one per
   isolate. Each candidate is generated with the same positional base-N
   encoding as Java `KeyspaceUtil`, UTF-8 encoded and hashed with SHA-256.
5. **Status updates** — while a chunk is active the app sends
   `HEARTBEAT|start|end|hashesDone` every second. This is a lease/liveness
   signal and does not complete the chunk.
6. **Result** — only a genuinely finished chunk is reported:
   `RESULT|start|end|FOUND|password|hashes` or
   `RESULT|start|end|NOT_FOUND|hashes`.
7. **ABORT** — when any worker finds the password, the Coordinator broadcasts
   `ABORT|password`. The app kills all hashing isolates immediately, reports
   nothing for the interrupted chunk and shows the cancelled state.
8. **Search complete** — `SEARCH_COMPLETE|NOT_FOUND` ends the session cleanly.
9. **Disconnect** — the Disconnect button sends `DISCONNECT` and closes the
   WebSocket.

Malformed coordinator messages are surfaced as a protocol error in the activity
log; they are never treated as success.

## Hashing notes

- Keyspace index `0` maps to the first charset character repeated `length`
  times; index `N^L - 1` maps to the last character repeated.
- The hash input is the UTF-8 candidate string; the digest is compared as
  lowercase hex.
- The chunk is divided exactly like `HashCracker.crackRange`: contiguous
  sub-ranges that cover the whole chunk, one per isolate.
- Up to 4 isolates are used, limited by `Platform.numberOfProcessors`.
- Progress is reported every 16,384 candidates; the Cubit throttles UI updates
  to about 5 per second and computes the average hash rate.
- A cancelled or aborted chunk is never reported as `NOT_FOUND` or `FOUND`.

## Testing

Unit and widget tests:

```powershell
cd mobile_worker
flutter analyze
flutter test
```

They cover keyspace bounds and overflow, the Java test vectors (`aaaaa`,
`99999`, `z9x2a`), half-open range boundaries, NOT_FOUND exhaustion, parallel
isolates, cancellation, protocol encoding/decoding, malformed messages, Cubit
flows and widget rendering.

### Live integration tests

Start a Coordinator with a small demo job:

```powershell
java -cp bin hashcracker.coordinator.Coordinator `
  6548d955790a22925c1e23508ec4e2bffb8e45d80261b4b2c1f9d8c9b0d152b6 `
  3 5300 8380 abc 5 5301
```

Then run the tests in another terminal:

```powershell
cd mobile_worker
$env:HASHCRACKER_WS_HOST='127.0.0.1'
$env:HASHCRACKER_WS_PORT='5301'
flutter test test/integration
```

Without `HASHCRACKER_WS_HOST`, the two integration tests are skipped. With a
running Coordinator they exercise registration, chunk assignment, hashing,
result reporting, the complete Cubit flow and the ABORT path.

## Troubleshooting

| Problem | Solution |
|---|---|
| **Connection refused** | The Coordinator is not running, or the WebSocket port is wrong. Start it and check the `Mobile WS` line it prints. |
| **Incorrect IP or port** | Use the laptop's LAN IPv4 address from `ipconfig`, not `127.0.0.1`. The app port is the 7th Coordinator argument (default `5001`), not the Java-worker port. |
| **Firewall blocking connections** | Allow inbound TCP for the WebSocket port on the Coordinator machine (see the firewall command above). |
| **Phone and laptop on different networks** | Connect both to the same Wi-Fi/LAN. Guest Wi-Fi or mobile data usually cannot reach the laptop. |
| **WebSocket connection fails or times out** | Confirm the Coordinator printed `[WS] Mobile worker WebSocket endpoint listening on port ...`. If it printed a warning instead, choose a free port and restart. |
| **Connect succeeds but no chunks arrive** | Another worker may be processing the whole keyspace, or the search is already finished. Watch the activity log for `NO_MORE_WORK`, `SEARCH_COMPLETE` or `ABORT`. |
| **APK build fails on licenses** | Run `flutter doctor --android-licenses` and accept the licenses. |

## Limitations

- The release APK is signed with the debug keystore (Flutter's default for this
  project); configure a release keystore before publishing.
- Background execution is not implemented. Android may suspend the app when it
  is not in the foreground; the Coordinator's lease watchdog then re-queues the
  chunk after the 6-second lease timeout.
- The WebSocket endpoint is intentionally minimal (no TLS, no compression) and
  is meant for a local classroom LAN.
- The existing Java protocol cannot represent a password containing `|`
  unambiguously; this limitation is inherited from the original protocol.

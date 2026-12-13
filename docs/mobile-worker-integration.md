# Mobile Worker integration design

This document describes the smallest safe way the Flutter **Mobile Worker** was
added to the existing Java Distributed Hash Cracker.

## Goal

Keep the existing Java Coordinator, Java Workers, dashboard, chunk leasing and
fault-tolerance rules unchanged while allowing an Android worker to:

1. connect to the same Coordinator;
2. register as a worker;
3. receive the Coordinator's real chunk assignments;
4. brute-force SHA-256 in Dart;
5. send heartbeats and progress;
6. report a completion/result;
7. stop on ABORT;
8. disconnect gracefully.

## Why a separate WebSocket port?

The Java Worker uses a raw TCP socket and one newline-terminated line per
message. A browser/mobile WebSocket client cannot speak that framing directly.
The original README already suggested a WebSocket endpoint as the clean
extension path.

The Coordinator now starts a small WebSocket endpoint next to the original TCP
listener:

| Endpoint | Default port | Used by |
|---|---|---|
| Raw TCP | 5000 (argument 3) | Existing Java Workers |
| Dashboard HTTP | 8081 (argument 4) | Browser dashboard |
| WebSocket | 5001 (optional argument 7) | Flutter Mobile Worker |

The raw TCP listener is untouched. Both listeners feed the **same**
`Coordinator.handleWorker` message loop, so task distribution, lease tracking,
heartbeat accounting, result acceptance and ABORT broadcast are not duplicated.

## Shared communication abstraction

New Java files:

```
src/hashcracker/coordinator/transport/
├── WorkerTransport.java             # transport contract
├── TcpWorkerTransport.java          # original line-based TCP framing
├── WebSocketServer.java             # RFC 6455 opening handshake + accept loop
└── WebSocketWorkerTransport.java    # RFC 6455 text frames + lifecycle
```

`WorkerTransport` covers the actual lifecycle:

- `readMessage()` — blocking receive, `null` on clean close;
- `send(String)` — send one protocol line;
- `remoteAddress()` — client IP;
- `isOpen()` / `close()` — lifecycle and cleanup.

`WorkerHandle` now holds a `WorkerTransport` instead of a `Socket`/`PrintWriter`.
Everything else about worker status, leases and dashboard data is unchanged.

## Flutter structure

The mobile app is deliberately small and feature-first:

- `features/worker/data` — WebSocket data source, protocol models
  (`chunk.dart`, `coordinator_event.dart`, `worker_protocol.dart`), the SHA-256
  isolate engine and a concrete `WorkerRepository`;
- `features/worker/logic` — `WorkerCubit` and `WorkerState`;
- `features/worker/ui` — the connection screen and worker dashboard;
- `core/` — theme, responsive helpers, formatters and reusable widgets.

There is no domain layer, repository interface or use-case layer. The Cubit
depends directly on the concrete repository and hash engine, which keeps the
call path short while preserving the same protocol and hashing behaviour.

## Protocol compatibility

The payload is the existing `hashcracker.common.Protocol` format. Only framing
changes:

| Java TCP Worker | Flutter Mobile Worker |
|---|---|
| one UTF-8 line, `\n` terminated | one WebSocket text frame containing the same line |
| `REGISTER\|id\|host\|cores` | same |
| `REQUEST_CHUNK` | same |
| `HEARTBEAT\|start\|end\|hashes` | same |
| `RESULT\|start\|end\|FOUND\|password\|hashes` | same |
| `RESULT\|start\|end\|NOT_FOUND\|hashes` | same |
| `DISCONNECT` | same |
| `CHUNK\|start\|end\|target\|charset\|length` | same |
| `NO_MORE_WORK` / `SEARCH_COMPLETE\|NOT_FOUND` / `ABORT\|password` | same |

No field names or message types were invented. A chunk's identity is its
half-open range `[start, end)`, because the existing protocol has no chunk-id
field.

## Coordinator safety changes

These are the only behavioural changes in the Coordinator, and they are
defensive rather than architectural:

1. **Ownership validation** — `ChunkManager.heartbeat` and `complete` now verify
   that the sender still owns the lease. Heartbeats/results for a chunk that was
   re-queued after lease expiry are rejected and logged instead of being counted.
2. **Malformed message handling** — a malformed line is logged and does not kill
   the connection loop or the Coordinator.
3. **Duplicate registration** — if the same worker id registers on a new
   transport, the old transport is closed and removed from the map.
4. **WebSocket bind failure** — if port 5001 is unavailable, the Coordinator
   logs a warning but keeps the original TCP and dashboard services alive.

Existing Java Workers follow the same protocol and send heartbeats every second,
so these checks do not change their normal behaviour.

## Why no Java dependency was added

The project is intentionally dependency-free (`javac`/`java` only). The
WebSocket endpoint implements only the RFC 6455 pieces the project needs:
opening handshake, masked client frames, text/continuation frames, ping/pong and
close. This avoids introducing a jar/build-system change for one endpoint.

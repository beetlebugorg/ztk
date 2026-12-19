# Security review: WebSockets

Date: 2026-12-19. Scope: the browser `web:websocket` grant of ztk, `web/ztk.js`, the pinned `ztcl::websocket` package, and the WebSocket demo server of ztcl.

## Findings

| Severity | Finding | Where | State |
|---|---|---|---|
| High | The native client uses `expr rand()` for the 16-byte handshake key and for each 4-byte frame mask key. Without the `random` capability, `rand()` starts at seed 1: two separate client processes sent the same `Sec-WebSocket-Key` and the same frame bytes. RFC 6455 requires an unpredictable mask key. | ztcl `src/lib/websocket.tcl` (`Random`, `Frame`, `connect`) | Reported to ztcl; no ztcl change here |
| High | The monitor server accepts any WebSocket client with no `Origin` check. A page on any site can connect to `ws://127.0.0.1:8080/` while the server runs, read the host name, CPU, memory, network rates, and process list, and send `rate` and `top`. A request with `Origin: https://evil.example` received an HTTP 101 and the JSON sample. | ztcl `examples/websocket/monitor-server.tcl` and `ztcl::websocket` server | Reported to ztcl |
| Medium | The native `connect` puts the URL path directly into `GET PATH HTTP/1.1` without rejecting CR or LF. A URL with `\nX-Injected: yes\n\nGET /smuggled HTTP/1.1` produced those separate HTTP lines on the wire. An untrusted URL can add headers or split requests. | ztcl `src/lib/websocket.tcl` (`connect`) | Reported to ztcl |
| Medium | In the browser backend, `-maxframe` and `-maxmessage` are accepted and ignored. A server sent `hello` with `-maxmessage 2`; the browser delivered `{text hello}` and stayed `open`. An untrusted server can send a message without a size limit. | ztcl `src/lib/websocket.tcl` browser branch | Reported to ztcl |
| Medium | The `start` event drain ran `web::` events without setting the compute and memory limits for each event, and an error from an event became an uncaught timer exception. An app with `computeLimit` or `memLimit` did not reset the limits for WebSocket callbacks. | ztk `web/ztk.js` | Fixed locally |
| Medium | `withBytes` in `start` did not check a zero return from `ztk_alloc`. On allocation failure it made a `Uint8Array` at offset 0 of the WebAssembly memory. A large WebSocket message reaches this path through `webEvent`. | ztk `web/ztk.js` | Fixed locally |
| Low | The browser `Gone` handler frees the event handle but not the WebSocket handle. A server that closes a connection can leave a handle and its listeners until the script calls `close`. | ztcl `src/lib/websocket.tcl` browser branch | Reported to ztcl |

## Evidence

Deterministic client key and mask, two processes with `--allow package,socket,channels,event,clock`:

```text
run 0 key ACHBdYg4DK2t72KE1AgNhw== frame 8185ab016211c3640e7dc488826a
run 1 key ACHBdYg4DK2t72KE1AgNhw== frame 8185ab016211c3640e7dc488826a
```

Cross-origin monitor connection:

```text
status b'HTTP/1.1 101 Switching Protocols'
frame opcode 1 len 526 prefix b'{"t":...,"host":"HOST","cores":8,...'
```

Request injection:

```text
RECEIVED: b'GET /\r\nX-Injected: yes\r\n\r\nGET /smuggled HTTP/1.1 HTTP/1.1\r\nHost: ...'
```

Browser message over the limit:

```text
{text hello}
open {} {}
```

## Local changes

- `web/ztk.js`: set `limits()` before each `web::` event in the `start` drain, catch an event error and log it, and check a zero result of `ztk_alloc` in `withBytes`.
- `tests/web-websocket.mjs`: add a Tcl-like text message to check that message data stays data and does not run as code.

These changes are in the commit of this review.

## Requests to ztcl

- Draw handshake keys and frame masks from `ztcl::crypto random` (or require its capability) instead of `rand()`.
- Validate CR and LF in the host and path of `ztcl::websocket connect` before writing the request.
- Enforce `-maxframe` and `-maxmessage` in the browser backend, or close a connection whose message exceeds the option.
- Add an `-origin` option or a documented origin check to the server, and make `monitor-server.tcl` accept only the documented demo origin (or use a random token in the URL).
- Release the WebSocket handle and listeners in the browser `Gone` event when the connection closes.

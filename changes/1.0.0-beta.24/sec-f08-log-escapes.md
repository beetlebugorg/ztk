<!-- area: security -->
- The console of `ztk bundle --target web --serve` and the log of a WebAssembly app print each control character as `\xHH`, and the server takes a log line only from its own page on loopback.

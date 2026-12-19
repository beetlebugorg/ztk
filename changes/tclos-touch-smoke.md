- **Touch on TclOS answers in under 10 ms** (ztcl#2530): the Wi-Fi core polls the USB touch panel each 2 ms and hands the newest report to the app, so the delay from the panel to the app is 0.6 ms at the median and 3 to 5 ms at p99 (`tclos::touch`). A short lift of the finger in a drag no longer ends the drag.
- **A smoke cursor on TclOS** (ztcl#2530): `tclos::cursor on` draws a puff of smoke at the finger, a trail that fades, and a ring of smoke that rolls out from each tap.
- **`ztcl::crypto random` uses the RNG of the Pi** on TclOS, and `tclos::hvs` and `tclos::pv` read and write the registers of the display (ztcl#2530).
<!-- area: TclOS -->

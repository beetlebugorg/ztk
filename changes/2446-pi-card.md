<!-- area: Platforms -->
- **`ztk bundle --target pi-zero2 -o app.img main.tcl` writes an SD card image for the Raspberry Pi Zero 2 W** (ztk#2446): one FAT32 partition of 64 MiB with the kernel, the app, the A/B boot files of TclOS, and the boot files of the Pi firmware, which download once into the cache with consent and are checked by their SHA-256.

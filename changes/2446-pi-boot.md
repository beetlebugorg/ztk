<!-- area: Platforms -->
- **The kernel of the Pi reads its app and its Wi-Fi from the card** (ztk#2446): `APP.ZIP`, the network, and the firmware of the Wi-Fi chip come from the boot partition, with those of the build as a fallback, so one kernel, the new runtime `pi-zero2`, serves each card. `ztk bundle --target pi-zero2 --wifi DIR` writes them, and the password goes only into `WIFI.TXT`.

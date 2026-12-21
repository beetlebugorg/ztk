<!-- area: Platforms -->
- **The Pi kernel reads its card once at the start** (ztk#2446): `APP.ZIP`, `WIFI.TXT`, and the firmware of the Wi-Fi chip come in one attach of the card and stay in memory, so the app of the card runs in QEMU `raspi3b` too, and the Wi-Fi start reads nothing from the card. `tests/pi-qemu-card.sh` boots the kernel in QEMU and checks the app of the card.

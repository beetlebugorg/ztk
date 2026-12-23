<!-- area: Core -->
- **A program that makes and destroys widgets for a long time keeps its memory flat** (ztk#2532): each destroyed widget left 24 bytes until the program stopped. In a safe build on Linux, that kept a block of memory for each one, and a program stopped at the 65,530 memory maps of the system. An event whose binding destroys its toplevel also reads no freed memory now.

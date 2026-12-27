<!-- area: canvas -->

- **A trace can end the drag of a canvas item** (#2502): `ztk::canvas drag .c off` in a trace of a canvas command read freed memory during the drag. A pen or a text of 1e9 centimeters is no longer a crash.

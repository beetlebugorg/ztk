<!-- area: Fixes -->
- **Fix `ztk bundle` and `ztk run`, which ignored the key `exec_env` of `ztcl.project`** (ztk#2477): a program of `exec` gets the variables of the list and no other, as in a program of `ztcl build`. Before, it got the whole environment of the user, with no message. `--target pi-zero2` stops with an error that names the key.

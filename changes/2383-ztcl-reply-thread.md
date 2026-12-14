- **A command of each app gives its own result on each thread**: ztcl keeps the reply of a C command in each thread, so two apps of the Rust or Go binding on two threads no longer get the result of the command of the other app.
<!-- area: Native API -->

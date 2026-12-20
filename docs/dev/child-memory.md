# The memory of a child app with Tk

The results of ztk#2449. The Workshop of TclOS (ztcl#2530) makes a safe child
interpreter with Tk for each program, so the memory of a child limits the
Pi Zero 2 W.

The probe makes three safe children, each with `safe::loadTk -use` in a
container frame and a label, and then deletes them. The numbers are
Private_Dirty of the process in KB, of a headless ReleaseFast `ztk` on Linux
x86_64. The default `keep_min` of the heap of ztcl is 4 MiB.

| Build | Start | Child 1 | Child 2 | Child 3 | Deleted |
|---|---|---|---|---|---|
| main before #2449 (21264cf0) | 5424 | 7820 | 9004 | 10320 | 9292 |
| after #2449 | 5036 | 6844 | 7508 | 8444 | 7284 |

- A child costs 0.66 to 0.94 MB from the second child on. The first child
  costs 1.8 MB: the state that the first `safe::loadTk` makes stays.
- 20 cycles of create and delete keep the same memory after the first few
  cycles (about 1.5 KB for each cycle), so a deleted child leaks nothing.
- After the delete of the children, about 1.5 MB stays with a `keep_min` of 0:
  the heap of glibc, the main stack, and the state of the first child in
  the root interpreter. It is a cost of the first child only.

## The changes

- A collection runs at the next wait of the event loop after a child app
  comes or goes. It gives the free pages of the C heap back
  (`malloc_trim` on glibc), and trims the page pool of ztcl to `keep_min`.
- The procs of tk.tcl are stubs until their first call.
- One atlas for all the apps was tried and taken out: each surface keeps a
  copy of the pages of its atlas, so the surface of a child got the
  pictures of every app, and the first program of the Workshop cost
  9 MB in place of 4.5 MB.

## For the host

The heap keeps `keep_min` bytes of free pages after a collection. TclOS
(ztcl#2530) sets it: with 0 to 512 KiB, the pages of a deleted child go back
to the system.

The ReleaseSafe build fills each new allocation, so its numbers are
larger, and an atlas page counts in full there.

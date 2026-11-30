# `ztk::limit`

Runs one script with a lower compute limit, a lower memory limit, or both.

## Synopsis

```tcl
ztk::limit ?-compute UNITS? ?-memory BYTES? SCRIPT
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `-compute` | count | the limit of the caller | The most compute units that `SCRIPT` can use. The units that the script uses also count against the limit of the caller. |
| `-memory` | count of bytes | the limit of the caller | The most bytes that `SCRIPT` can allocate above the memory in use when it starts. The old memory limit comes back at the end. |
| `SCRIPT` | script | | Runs in the frame of the caller. A child interpreter that it calls gets the same limits. |

A limit above the limit of the caller has no effect: the command keeps the lower one. A script inside cannot catch the end of its limit, and the caller of `ztk::limit` can. [The compute limit](https://beetlebug.org/ztcl/limits/#the-compute-limit) of ztcl defines a compute unit.

## Return value

The result of `SCRIPT`.

## Errors

| Error | When |
|---|---|
| `compute limit reached` | `SCRIPT` used all of its compute units. |
| `the script used too much memory` | `SCRIPT` allocated more than `-memory` allows. |
| `expected a count of 0 or more but got "N"` | A negative limit. |
| `bad option "-X": must be -compute or -memory` | An unknown option. |
| `wrong # args: should be "ztk::limit ?-compute units? ?-memory bytes? script"` | No script, or an option with no value. |

## Platforms

| Platform | Works |
|---|---|
| Windows | Yes |
| macOS | Yes |
| Linux, Wayland | Yes |
| Linux, X11 | Yes |
| Web | Yes |
| iOS, Android | Yes |
| Headless | Yes |

## Example

```tcl
interp create -safe c
set text {while 1 {}}
if {[catch {ztk::limit -compute 1000 {interp eval c $text}} err]} {
    puts "stopped: $err"
}
```

## See also

- [`ztk::clock`](clock.md)
- [Security model](../../SECURITY.md)
- [The limits of ztcl](https://beetlebug.org/ztcl/limits/)

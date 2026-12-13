# `ztk::clock`

Reads the clock of the animations, and sets it in the headless backend.

## Synopsis

```tcl
ztk::clock get
ztk::clock set MS
```

## Arguments

| Name | Type | Default | Description |
|---|---|---|---|
| `get` | subcommand | | Gives the time of the animation clock in milliseconds. |
| `set MS` | subcommand | | Sets the clock to `MS` milliseconds and asks for a new frame, so each [animation](animate.md) moves to that time. From then on the clock of the animations and of `get` moves only with `set`, with a real or a virtual clock. The timers of `after` go on with the clock of the backend. |

## Return value

`get` gives an integer. `set` gives an empty string.

## Errors

| Error | When |
|---|---|
| `ztk::clock set needs the headless backend` | `set` on another backend. |
| `expected integer but got "X"` | `MS` is not an integer. |
| `wrong # args: should be "ztk::clock get\|set ?ms?"` | Another subcommand, or a wrong count of words. |

## Platforms

| Platform | Works |
|---|---|
| Windows | `get` only |
| macOS | `get` only |
| Linux, Wayland | `get` only |
| Linux, X11 | `get` only |
| Web | `get` only |
| iOS, Android | `get` only |
| Headless | Yes |

## Example

```tcl
label .l -text Hello
pack .l
ztk::animate .l -background #2563eb -duration 400
ztk::clock set [expr {[ztk::clock get] + 200}]
update
# After a set, the clock moves only with set, and after still runs.
ztk::clock set 1234
after 300 {set done 1}
vwait done
puts [ztk::clock get]
```

```text
1234
```

## See also

- [`ztk::animate`](animate.md)
- [Animation](../animation.md)

# Tin Moon 5: Make it yours

In this step you change the game. Make each change in a copy of [the game](../../toys/tinmoon.tcl), and run the copy with `ztk tinmoon.tcl`. Or open "The code" under the frame on [the page of the game](README.md#the-game), and edit it there.

## Your own sky

A level made by hand is one entry of the list `levels` ([the code](../../toys/tinmoon.tcl#L33-L47)). Its parts come in this order:

1. the name and the width
2. the winds `{top bottom speed}`, from the top
3. the ground `{x y ...}`
4. the start `{x y}` and the pad `{x0 x1 y}`
5. the motes `{x y}` and the fuel

Add a sky at the top of the list, so that it is the first level:

```tcl
set levels {
    {"Bridge" 1000 {{0 120 1.2} {120 236 -0.4}}
        {0 200 300 200 340 120 420 120 460 200 1000 200} {80 200} {800 880 200} {{380 70} {600 150}} 100}
    {"Drift" 900 {{0 236 1.1}}
```

The ground has a flat hill from 340 to 420 at the height 120. The high wind goes right, and the low wind goes back left.

## A lighter balloon

The lift is the warm air above 0.42, times 0.09 ([the code](../../toys/tinmoon.tcl#L301)). Make the balloon rise sooner: change 0.42 to 0.35.

```tcl
    set lift [expr {($b(temp) - 0.35) * ("heavy" in $mods ? 0.075 : 0.09)}]
```

The bot of `gen::steer` holds a speed with the same number, 0.42 ([the code](../../toys/tinmoon.tcl#L630)). Change it too, so that the plans of the skies of the generator still land.

## A red balloon

The colors of the levels made by hand are in the array `ink` ([the code](../../toys/tinmoon.tcl#L49-L51)). `env1` and `env2` are the two stripes of the envelope:

```tcl
set ink(env1) #ff6b6b; set ink(env2) #ffd6d6; set ink(basket) #8a5a2b; set ink(pad) #6fd3a8; set ink(mote) #b9f0ff
```

The envelope needs a contrast of 3 on the sky ([Skate Pond 7: Themes](../skatepond/themes.md)). This red has 3.7 on the sky of the classic theme, `#2a4266`.

## Go on

- [Skate Pond](../skatepond/README.md) teaches the canvas, input, and levels from the start.
- [Lamplighter](../lamplighter/README.md) builds a platform game on a ttk::notebook.
- [Range widgets](../../widgets/range.md) has the scale and the scrollbar, and [Themed widgets (ttk)](../../widgets/ttk.md) has the progress bar.

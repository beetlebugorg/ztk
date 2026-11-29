# Lamplighter 5: Make it yours

In this step you change the game. Make each change in a copy of [the game](../../toys/lamplighter.tcl), and run the copy with `ztk lamplighter.tcl`. Or open "The code" under the frame on [the page of the game](README.md#the-game), and edit it there.

## A third street for the first level

The first level, "Lantern Lane", has two streets ([the code](../../toys/lamplighter.tcl#L59-L62)). Add a third one after "Bakery". A level can have three streets, because the game makes three canvases. The gate goes on the last street by itself.

```tcl
    {"Lantern Lane" {
        {Gatehouse {{0 196 472}} {} {{236 166}} {} {} {} {}}
        {Bakery {{0 196 180} {180 176 300} {300 196 472}} {} {{240 146} {420 166}} {} {} {} {}}
        {Chapel {{0 196 200} {260 196 472}} {{150 150 230}} {{190 120} {380 166}} {{100 196}} {} {} {{200 260}}}
    }}
```

The new street has a gap of water from 200 to 260, a ledge over it from 150 to 230 at the height 150, a spring at 100, and two lamps. The parts of a street come in this order after its name:

1. the blocks `{x0 top x1}`
2. the ledges `{x0 y x1}`
3. the lamps `{x y}`
4. the springs `{x y}`
5. the boats
6. the boards that break
7. the water `{x0 x1}`

## Another jump

The speed of a jump is -6.3 pixels a frame. The game has it in two places: `step` for the levels made by hand ([the code](../../toys/lamplighter.tcl#L428)), and `physics` for the streets of the generator ([the code](../../toys/lamplighter.tcl#L848)). Change both to -7, and the hero jumps higher.

```tcl
        set h(vy) -7; set h(buffer) 0; set h(coyote) 0; set h(ground) 0; set h(ride) -1
```

Keep the two places equal: the generator proves each piece with `physics`, so a jump of the run that differs from the proof can make a street too easy or impossible.

## A green dusk

The colors of the levels made by hand come from the arrays `dusk` and `night` ([the code](../../toys/lamplighter.tcl#L41-L42)). Change the sky of the dusk:

```tcl
array set dusk {sky0 #1b3a2a sky1 #2f5e3f sky2 #6f9a4f sky3 #d8c86e hill #2c4a36 hill2 #223a2c ground #1b2a20 edge #5a8f6f}
```

The night of each level now falls from a green evening. The gold of a lamp needs a contrast of 6 on the sky of the night, and the text needs 4.5 ([the code](../../toys/lamplighter.tcl#L1393-L1399)). Keep the night dark, and both pass.

## Go on

- [Tin Moon](../tinmoon/README.md) builds a balloon flight: a ttk::scale, a world wider than the window, and a bot that proves each level.
- [Skate Pond 7: Themes](../skatepond/themes.md) explains the contrast rules.

# Tin Moon 4: A bot proves each sky

In this step a generator makes a sky from a seed, and a bot flies it before the game offers it. You learn to give a bot the same limits as a player, and to search for a plan of a flight.

## A sky from a seed

`gen::sky SEED STYLE MODS` builds a level from its own random stream, as the generator of [Skate Pond 6](../skatepond/levels.md) does ([the code](../../toys/tinmoon.tcl#L552-L614)):

1. A width from 900 to 1,500 pixels, and the way of the flight: to the right or to the left.
2. One to three layers of wind. One layer goes the way of the pad.
3. The ground in a style: plains, hills, spires (narrow peaks to fly over), or a canyon with the pad low in it.
4. A flat start at one end and a flat pad at the other.
5. Three to five motes, and the fuel: 100, or 70 with the modifier Low fuel.

![Pollen Plains 1, a sky of the generator: a green sky at dawn with dust, the moon, a mote, and the balloon over the plains](../../site/shots/game-tinmoon-sky.png)

## A bot with the limits of a player

A bot that sets the heat to any value in one frame can land where no player can. So `gen::steer` moves the heat by at most 0.025 in a frame, as a held key does ([the code](../../toys/tinmoon.tcl#L618-L634)):

```tcl
set heat [expr {$heat + max(-0.025, min(0.025, $h - $heat))}]
```

The bot flies toward a height. It picks the heat that holds the speed it wants, and adds a lead for the lag of the warm air. For the height `land`, it sinks slowly to the ground.

## A plan, and a search for it

A plan is a list of parts `{height frames}`, with `{land 700}` as the last part. `gen::search` finds a plan with a beam search ([the code](../../toys/tinmoon.tcl#L687-L729)):

1. The heights to try are the middle of each layer of wind, and 84, near the top of the sky. A height is a y coordinate, so a small number is high.
2. From each plan of the beam, fly 60 more frames toward each height. `fly`, the physics of the game, flies each try. A crash drops the try.
3. Keep the 5 tries that are nearest to the pad, and go on.
4. Within 450 pixels of the pad, try to land. A landing on the pad ends the search with that plan.

`gen::snap` and `gen::resume` save and load the state of a flight, so each try goes on from the end of its plan with no new flight from the start.

## The list keeps the plan

The list `skies` has the 51 shipped skies: a name, a seed, a style, the modifiers, a theme, and the plan of the bot ([the code](../../toys/tinmoon.tcl#L762-L821)). The plan is the proof: fly it with the rules of the game, and the balloon lands on the pad.

![The picker of Tin Moon: ten cards with the ground and the pad of each sky, stars under the first ones, and the selected sky "6. Glacier Plains 1"](../../site/shots/game-tinmoon-picker.png)

**Next:** [5. Make it yours](yours.md).

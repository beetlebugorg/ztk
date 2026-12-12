<!-- area: API -->
- **The native API sets the speed of a game (#1794).** `gameSetScale` in Zig, `ztk_game_set_scale` in C, `GameSetScale` in Go, and `game_set_scale` in Rust run `ztk::game loop -scale`, and keep the update and draw functions of the loop.

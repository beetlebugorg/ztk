<!-- area: Games -->
- **A game no longer misses a quick tap** (#2540). A press and its release between two steps of the loop gave `ztk::game pointers` only the state `released`, so a game that acts on `pressed` lost the tap of a trackpad or a short tap of a finger. The pointer now shows as `pressed` in one step and as `released` in the next step.

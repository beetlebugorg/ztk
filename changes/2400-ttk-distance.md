At the level 9.1, a screen distance of a ttk widget fails as in Tk 9.1: a negative distance is an error, and `-width` and `-height` take no empty value, so their message has no `or ""`. (#2400)

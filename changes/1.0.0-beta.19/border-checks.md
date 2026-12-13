<!-- area: Themes -->
- **Two tests check the borders of the themed widgets.** Stacked buttons, entries, a combobox, and a spinbox, of ttk and of Tk, must show a border on each side and at each corner at the scales 1, 1.25, 1.5, 1.75, and 2, drawn by the CPU renderer and by the Vulkan renderer. Hovers over each widget, drawn as damage alone on Vulkan, must give the pixels of a full draw.

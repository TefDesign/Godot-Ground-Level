# Ground Level

An editor plugin for Godot 4 that shows **where Y = 0 is** in the 3D view.

Godot's 3D grid only has lines, no surface. When an object crosses the ground level (a capsule half buried, for example), you see its lower part through the grid and cannot tell whether it is above or below. Ground Level fixes that, in the editor only.

## Features

- **Ground plane**: a translucent colored plane on Y = 0 that tints and dims everything below it. It follows the camera and fades out with distance, so it looks infinite.
- **Height marker**: for each selected 3D node, a vertical line from its origin down (or up) to the ground, a mark where it hits the plane, and its height (`Y = −0.42`). Green above the ground, red below.
- **Cut outline**: when a selected node crosses the ground, the outline where its bounding box (AABB) cuts Y = 0. For a node without a mesh of its own (a character root, for example), the boxes of its visual children are merged.
- **Ground** menu in the 3D editor toolbar: turn everything on or off, show or hide the plane, the height line, the height label and the cut outline, and change the plane color and opacity.
- **Match Grid Color** (off by default): the plane takes the color of the 3D grid (**Editor Settings → Editors → 3D → Primary Grid Color**), so it follows your editor theme, including themes applied by other plugins. Ground Level only reads that setting, it never changes it. Turn it off to pick your own color.
- The same options are saved as editor settings, in **Editor → Editor Settings → Plugins → Ground Level** (turn on **Advanced** if the section is hidden).

Nothing is added to your scenes and nothing runs in your game: the plane is created directly with the `RenderingServer` in the editor's 3D world, and the marker is drawn over the editor viewports.

## Requirements

- Godot **4.7** (tested). Other 4.x versions may work but are not tested.

## Installation

1. Copy the `addons/ground_level/` folder into your project's `addons/` folder.
2. Open **Project → Project Settings → Plugins** and enable **Ground Level**.

## Limitations

- The plane also shows in the editor's camera preview.
- The cut outline follows the bounding box, not the exact shape: a capsule gives a square, not a circle.
- The height label uses the decimal separator of the editor language.

## License

[MIT](LICENSE) © TefDesign

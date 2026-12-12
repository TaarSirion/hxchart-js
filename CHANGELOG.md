# hxchart-js

## 0.1.0

### Minor changes

- Add the repository skeleton: the browser build, the demo shell and the three renderer slots.
- Add the renderer-neutral middle layer: the `Renderer` drawing contract with the `Layer` z-order
  and `RendererKind` selection, the shared `TextStyle` typography, and the `Shapes` helpers
  (`rect`, `roundedRect`, `circle`, `point`, `polygon`, `polyline`, `annulusSector`) built once on
  the renderer primitives.
- Add `Colors` (`css`, `rgba`) and the browser port of `ColorPalettes`: the same palette functions
  and `ColorPaletteEnum` values as the haxeui backend, now over plain `Int` colors.

### Patch changes

- Add the `RenderSmoke` node smoke (`smoke.hxml`) with a DOM-free `RecordingRenderer` that checks
  the shape primitives, CSS color formatting and the default palette.

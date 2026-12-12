# hxchart-js

## 0.1.0

### Minor changes

- Add the repository skeleton: the browser build, the demo shell and the three renderer slots.
- Add the renderer-neutral middle layer: the `Renderer` drawing contract with the `Layer` z-order
  and `RendererKind` selection, the shared `TextStyle` typography, and the `Shapes` helpers
  (`rect`, `roundedRect`, `circle`, `point`, `polygon`, `polyline`, `annulusSector`) built once on
  the renderer primitives.
- Add `SvgRenderer`, the reference `Renderer`: one `<g>` per `Layer` in z-order, a shared clip path,
  an element pool per layer so redraws reuse nodes, SVG path data for lines and arcs, anchored text
  with the shared typography, and cached `getBBox` text measurement.
- Add `Colors` (`css`, `rgba`) and the browser port of `ColorPalettes`: the same palette functions
  and `ColorPaletteEnum` values as the haxeui backend, now over plain `Int` colors.

### Patch changes

- Add the `RenderSmoke` node smoke (`smoke.hxml`) with a DOM-free `RecordingRenderer` that checks
  the shape primitives, CSS color formatting and the default palette.
- Add the `SvgSmoke` browser smoke (`smoke-svg.hxml`, `Export/svg-smoke/index.html`) that draws on
  all four layers, checks the clip and text measurement, and logs stable child counts across two
  draws.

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
- Add the chart shell: `Chart` owns the container, the renderer and a `PlotRect`.
- Add the axis overlay: `Axis` draws one axis pair's gridlines, line, tick marks, labels and
  titles into `Layer.axisOverlay`, `AxisLayout` ports the core start/tick-span geometry, and
  `AxisTools` holds the pure label text, tick endpoint and label anchoring helpers. Tick labels
  are skipped on collision instead of being shrunk, and axis titles rotate with their axis.
- Add measured gutters: `Axis.measure` reports the pixels its labels and titles need; `Chart`
  grows the pair's tick margins only (never shrinks them), caps them at `MAX_TICK_MARGIN`, and
  derives the plot rect from the resulting tick spans. The provisional margins are gone.
- Add `Chart.axes`, `Chart.coreCoordinateSystem`, `originalTickInfos` and `originalTickMargins`,
  and log each axis' original domain once so the zoom reset in task 12 has its source values.
- Add `ConvertCoords` (`convertFromCore` against an explicit `PlotRect`, `convertSize`) as the
  port of the haxeui coordinate conversion.
- Add `Renderer.textRotated` and its `SvgRenderer` implementation (`rotate(...)` on the text
  element), so axis titles can follow a vertical axis.
- Demo: five SVG specs cover linear axes with rotated titles, a categorical x axis, a date x
  axis, a gutter widened by long numeric labels and zero-crossing axes; Canvas and WebGL keep
  their placeholders.
- Add the minimal `ResizeObserver` extern in `hxchart-js/hxchart/js/utils/ResizeObserver.hx`.

### Patch changes

- Add the `RenderSmoke` node smoke (`smoke.hxml`) with a DOM-free `RecordingRenderer` that checks
  the shape primitives, CSS color formatting and the default palette.
- Extend `RenderSmoke` with the `ConvertCoords` mapping and the `AxisTools` percent-label,
  default-side, label-box and tick-endpoint checks.
- Add the `SvgSmoke` browser smoke (`smoke-svg.hxml`, `Export/svg-smoke/index.html`) that draws on
  all four layers, checks the clip and text measurement, and logs stable child counts across two
  draws.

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
- Add the legend and layout decorations: `Legend` builds its nodes from `LegendInfo` and the
  normalized group registry (palette symbols, explicit node data, `nodeStyle`, `nodeFontSize`),
  measures its panel for the `left`/`right`/`top`/`bottom`/`Point` positions, draws the panel and
  nodes into `Layer.layout`, dims hidden groups with `ChartTheme.dimmedColor`, and exposes `hit`.
- Add the chart title and subtitle from `LayoutSpec.title`/`subTitle`: measured at
  `TextStyle.TITLE_SIZE`/`SUBTITLE_SIZE` and drawn top-center above the plot.
- Add `Chart.legend`, `Chart.rebuildLegend()` and `Chart.hiddenGroups`; the measure step now
  reserves the title and legend space before the plot rect is computed, and `AxisLayout` converts
  through the resulting origin so the axis overlay follows the shrunken plot.
- Add the minimal `ResizeObserver` extern in `hxchart-js/hxchart/js/utils/ResizeObserver.hx`.
- Add the trail renderers: the `TrailRenderer` interface behind `Chart.trails`, the group-hiding
  lookup, and `Scatter`, which draws `scatter` points and `line` polylines over the core
  `hxchart.core.trails.Scatter` calculation with the resolved per-point size/alpha/color, point
  borders, hidden-group skipping, a hover layer and the reference's 5 px line pick.
- Add `Chart.trails` and `Chart.trailInvalidations`: the chart builds one renderer per normalized
  trail from a factory, refreshes each with its own invalidation, and draws the frame, gridlines and
  trails into the data layer, with the axis lines and labels in the overlay above them.
- Add `Shapes.pointOutline`, `utils/PolylineClip` (segment-level clipping of screen-space
  polylines against the plot rect) and the demo slots for styled scatter groups and a line trail.
- Add the bar trail renderers: `Bar` for `bar` (stacked by default and `layered` through the core
  `hxchart.core.trails.Bar`, rounded rects from the axis tick spacing, per-group palette,
  `BorderStyle` as an inset rounded rect, hidden-group skipping, a hover layer and rect picking)
  and `VoteBar` for `voteBar` (categories summed by the core `hxchart.core.trails.VoteBar`, one
  full-length track in `ChartTheme.trackColor` behind each palette bar, the `total`/`max` span and
  the count/percent labels); `Chart` registers both next to `scatter`/`line` and builds the
  right-edge value axis from `TrailInfo.valueAxisInfo`.
- Add `Shapes.borderedRoundedRect` and `ConvertCoords.convertRect`, and the demo slots for stacked
  bars, grouped bars and the default/percent/max vote-bar variants.
- Add the axis-free trail renderers: `Pie` for `pie` (one `Shapes.annulusSector` per slice over the
  core `hxchart.core.trails.Pie` angles and per-group palette, the clamped `TrailStyle.innerRadius`
  donut hole, the core border as a stroked sector outline, hidden-group skipping, centre-relative
  angle/radius picking and a brighter hover-layer slice) and `Geo` for `geo` (the core
  `hxchart.core.trails.Geo` Equal Earth projection fitted into the plot rect with one uniform
  scale, one closed region per outer ring filled with its group palette color and bordered, holes
  attached to their smallest containing outer ring as extra subpaths so the fill rule punches
  them, hidden-group skipping, point-in-polygon picking and a hover-layer highlight); `Chart`
  registers both and no longer needs an axis pair for them.
- Add pointer interaction: `Chart.eventBus` with typed `Hover`, `Leave` and `Click` events, and
  `InteractionManager`, which listens on the container, converts the pointer back into core
  coordinates (`ConvertCoords.convertToCore`), picks across every trail topmost-first, moves the
  hover highlights and dispatches the events. Add the `Tooltip`, an absolutely positioned DOM
  panel themed from `ChartTheme` that follows the pointer, flips and clamps at the container edge,
  renders the default x/y/group content and accepts the `onHover`/`customHoverRender` node hooks.
- Add wheel zoom, drag pan and double-click reset: `Chart` keeps per-axis zoom domains, clamps
  zoom and pan to the original span with overshoot and a minimum span, restores the original ticks
  and margins on `resetZoom()`, and re-renders through the sticky gutter and trail invalidation
  pipeline. `InteractionManager` zooms around the wheel pointer with a non-passive listener, pans
  at the cursor rate, suppresses the click after a drag, clears and re-picks hover after each
  domain change, and resets on double-click. The demo scatter, line, bar, vote-bar, scatter-style
  and long-label slots enable both-axis zoom, the date slot zooms only x, and pie/geo ignore zoom.
- Add legend toggling: `Chart.toggleGroup` flips a group between hidden and visible, redraws trails
  and the legend, and re-evaluates the hover without changing zoom domains; `InteractionManager`
  turns legend clicks into toggles, dispatches `ChartEvent.LegendToggle`, and never treats them as
  data picks or pan starts. Dimmed legend nodes stay clickable.
- Add live spec updates: `Chart.update(spec)` normalizes the new spec, diffs trails and the legend
  with core `SpecDiff`, preserves zoom domains and hidden groups (dropping removed axes and groups),
  and reuses surviving trail renderers while adding or removing the changed ones. Only the affected
  data, axis, layout and legend layers repaint; unchanged specs are a no-op, palette-only legend
  changes redraw the legend without re-ticking axes, and `getSpec()` returns the exact last spec.

### Patch changes

- Fix zoom redraws: SVG layer pools now replace a pooled element when the requested primitive type
  changes and clear the opposite fill/stroke, so a tick-count change no longer leaves old labels or
  axis lines behind. Zooming back to the original domain keeps the grown tick margin; only
  `resetZoom()` restores the original margins. Bar geometry clips to the value axis tick span and
  vote-bar tracks and bars clip to the current domain, so bars no longer start at the first tick or
  extend past the track.
- Add the `RenderSmoke` node smoke (`smoke.hxml`) with a DOM-free `RecordingRenderer` that checks
  the shape primitives, CSS color formatting and the default palette.
- Extend `RenderSmoke` with the `ConvertCoords` mapping and the `AxisTools` percent-label,
  default-side, label-box and tick-endpoint checks.
- Add the `SvgSmoke` browser smoke (`smoke-svg.hxml`, `Export/svg-smoke/index.html`) that draws on
  all four layers, checks the clip and text measurement, and logs stable child counts across two
  draws.

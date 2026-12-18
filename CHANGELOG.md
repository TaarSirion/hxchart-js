# hxchart-js

## 0.1.0

### Minor changes

- Add the browser backend: the browser build and demo shell, and `Chart`, which mounts a chart in a DOM container, owns the renderer, plot rect and legend, and supports `update`, `resize`, `getSpec` and `destroy`.
- Add the renderer-neutral contract (`Renderer`, `Layer`, `RendererKind`, `Shapes`, `TextStyle`) with SVG, Canvas and WebGL implementations. Canvas uses one canvas per layer; WebGL draws the data layer with canvas overlays for axes, legend and hover.
- Add axes and measured gutters: gridlines, axis lines, tick marks, labels and titles, with colliding tick labels skipped and margins grown from measured label and title sizes.
- Add the legend, chart title and subtitle: palette symbols, explicit node data, hidden-group dimming, all legend positions and legend hit testing.
- Add scatter, line, bar, voteBar, pie and geo trail renderers, including stacked and grouped bars, vote-bar tracks with count/percent labels, donut holes and Equal Earth geo regions with holes.
- Add pointer interactions: typed hover, leave and click events, the DOM tooltip with custom hover content, wheel zoom, drag pan, double-click reset and legend toggling.
- Add live spec updates: `Chart.update` diffs trails and the legend with core `SpecDiff`, preserves zoom domains and hidden groups, and repaints only the affected layers.
- Add `ChartTheme` styling, `Colors` and `ColorPalettes`, browser pointer-coordinate conversion and `ResizeObserver`-driven resizing.

### Patch changes

- Fix zoom redraws: SVG layer pools replace changed primitives and clear stale fill/stroke state, and bars and vote bars clip to the current value domain.
- Add DOM-free and browser smoke checks covering renderer primitives, coordinate mapping, axis tools, SVG layer drawing and triangulation.

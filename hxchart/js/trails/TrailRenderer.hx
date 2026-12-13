package hxchart.js.trails;

import hxchart.core.chart.Invalidation;
import hxchart.core.events.EventLayer.EventObject;
import hxchart.core.interaction.PickResult;
import hxchart.core.trails.TrailInfo;
import hxchart.core.utils.Point;

/**
 * Common interface of the JS trail renderers stored in `Chart.trails`. The chart types the array
 * with it so the trail factory stays checked.
 *
 * Renderers are stage-gated: `refresh` re-runs only the pipeline stages the invalidation flags
 * ask for (data -> setData+positionData+draw, style -> setData+draw, layout -> draw only). The
 * first `setData`/`positionData` run happens in the core calculation's constructor. The chart
 * calls `refresh` with its data layer active; a renderer adds its data primitives to that layer
 * and must not begin or end it. `redrawHover` clears and draws only the hover layer.
 */
interface TrailRenderer<Tx, Ty> {
	public var id:String;
	public var trailInfo:TrailInfo<Tx, Ty>;
	/** Group names toggled off (legend); renderers skip them in draw and pick. */
	public var hiddenGroups:Map<String, Bool>;

	/** Points the renderer at a new trail info (e.g. after an update). */
	public function setTrailInfo(info:TrailInfo<Tx, Ty>):Void;

	/** Re-runs the pipeline stages requested by the flags. */
	public function refresh(flags:Invalidation):Void;

	/**
	 * Hit test in chart-local pixels. `core` is the same point in core coordinates and
	 * `corePerPixel` converts a pixel radius into core units.
	 */
	public function pick(local:Point, core:Point, corePerPixel:Float):Null<PickResult<Tx, Ty>>;

	/** Stores the currently hovered element (null = none); `redrawHover` paints it. */
	public function setHovered(pick:Null<PickResult<Tx, Ty>>):Void;

	/**
	 * Clears the hover layer and draws the stored highlight into it, leaving the data layer
	 * untouched. Called on pointer moves instead of a full `refresh`.
	 */
	public function redrawHover():Void;

	/** Builds the full event object for the picked element (custom hover hooks). */
	public function buildEventObject(pick:PickResult<Tx, Ty>):EventObject;
}

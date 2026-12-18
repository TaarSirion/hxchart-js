package hxchart.js.trails;

import hxchart.core.axis.AxisTypes;
import hxchart.core.chart.Invalidation;
import hxchart.core.chart.InvalidationTools;
import hxchart.core.events.EventLayer.EventObject;
import hxchart.core.interaction.PickResult;
import hxchart.core.styling.StyleValue;
import hxchart.core.trails.Bar.BarDataRec;
import hxchart.core.trails.Bar in BarCalc;
import hxchart.core.trails.TrailInfo;
import hxchart.core.utils.Point;
import hxchart.js.axis.Axis.AxisLayout;
import hxchart.js.plot.PlotRect;
import hxchart.js.plot.TrailFrame;
import hxchart.js.render.Layer;
import hxchart.js.render.Renderer;
import hxchart.js.render.Shapes;
import hxchart.js.utils.ConvertCoords;

/**
 * Draws `bar` as one rounded rectangle per record over the core `hxchart.core.trails.Bar`
 * calculation: the core resolves the stacked or grouped geometry, the per-record color and the
 * border, so this renderer only converts and draws. Hidden groups are skipped in draw and pick;
 * the hover highlight goes into the hover layer only.
 */
class Bar<Tx, Ty> implements TrailRenderer<Tx, Ty> {
	static final BAR_CORNER_RADIUS:Float = 6;
	static final HOVER_FILL_BOOST:Float = 0.25;
	static final HOVER_ALPHA:Float = 0.9;
	static final HOVER_BORDER_GROWTH:Float = 2;
	static final FULL_ALPHA:Float = 1;

	public var id:String;
	public var trailInfo:TrailInfo<Tx, Ty>;
	public var hiddenGroups:Map<String, Bool>;
	public final barCalc:BarCalc<Tx, Ty>;

	final renderer:Renderer;
	final frameProvider:() -> TrailFrame;
	var hoveredPick:Null<PickResult<Tx, Ty>>;

	public function new(trailInfo:TrailInfo<Tx, Ty>, axisLayout:AxisLayout, renderer:Renderer, frameProvider:() -> TrailFrame, id:String) {
		this.id = id;
		this.trailInfo = trailInfo;
		this.renderer = renderer;
		this.frameProvider = frameProvider;
		this.barCalc = new BarCalc(trailInfo, axisLayout.axisCalc, frameProvider().coreCoordinateSystem);
		this.barCalc.validateChart();
	}

	public function setTrailInfo(info:TrailInfo<Tx, Ty>):Void {
		trailInfo = info;
		barCalc.trailInfo = info;
		if (info.id != null) {
			id = info.id;
		}
	}

	public function refresh(flags:Invalidation):Void {
		if (InvalidationTools.needsData(flags)) {
			barCalc.setData(trailInfo.data, trailInfo.style);
		}
		if (InvalidationTools.needsPosition(flags)) {
			barCalc.positionData(trailInfo.style);
		}
		if (InvalidationTools.needsRender(flags)) {
			drawBars(frameProvider());
		}
	}

	public function pick(local:Point, core:Point, corePerPixel:Float):Null<PickResult<Tx, Ty>> {
		final picked = barCalc.pick(core, corePerPixel);
		return picked != null && HiddenGroups.isHidden(hiddenGroups, trailInfo.style, picked.groupIndex) ? null : picked;
	}

	public function setHovered(pick:Null<PickResult<Tx, Ty>>):Void {
		hoveredPick = pick;
	}

	public function redrawHover():Void {
		renderer.beginLayer(Layer.hover);
		drawHover();
		renderer.endLayer();
	}

	public function buildEventObject(pick:PickResult<Tx, Ty>):EventObject {
		final record = recordAt(pick);
		if (record == null) {
			throw 'Bar: pick ${pick.groupIndex}/${pick.pointIndex} is outside the trail data';
		}
		return {
			coords: [record.coord],
			values: [record.values.x, record.values.y],
			color: record.color,
			alpha: record.alpha,
			size: null,
			border: {
				thickness: Global(record.borderWidth),
				color: Global(record.borderColor),
				alpha: Global(record.borderAlpha)
			},
			render: null
		};
	}

	function drawBars(frame:TrailFrame):Void {
		final style = trailInfo.style;
		for (groupIndex => group in barCalc.dataByGroup) {
			if (HiddenGroups.isHidden(hiddenGroups, style, groupIndex)) {
				continue;
			}
			for (record in group) {
				if (record.allowed) {
					drawBar(frame, record);
				}
			}
		}
	}

	function drawBar(frame:TrailFrame, record:BarDataRec<Tx, Ty>):Void {
		final rect = barRect(frame, record);
		if (rect.width <= 0 || rect.height <= 0) {
			return;
		}
		Shapes.borderedRoundedRect(renderer, rect.x, rect.y, rect.width, rect.height, BAR_CORNER_RADIUS, record.color, record.alpha,
			record.borderColor, record.borderAlpha, record.borderWidth);
	}

	function drawHover():Void {
		final picked = hoveredPick;
		if (picked == null) {
			return;
		}
		final record = recordAt(picked);
		if (record == null) {
			return;
		}
		final rect = barRect(frameProvider(), record);
		if (rect.width <= 0 || rect.height <= 0) {
			return;
		}
		Shapes.borderedRoundedRect(renderer, rect.x - HOVER_BORDER_GROWTH, rect.y - HOVER_BORDER_GROWTH, rect.width + HOVER_BORDER_GROWTH * 2,
			rect.height + HOVER_BORDER_GROWTH * 2, BAR_CORNER_RADIUS + HOVER_BORDER_GROWTH, record.color,
			Math.min(record.alpha + HOVER_FILL_BOOST, FULL_ALPHA), record.color, HOVER_ALPHA, record.borderWidth + HOVER_BORDER_GROWTH);
	}

	function barRect(frame:TrailFrame, record:BarDataRec<Tx, Ty>):PlotRect {
		final vertical = trailInfo.axisInfo[0].type == AxisTypes.categorical;
		final left = vertical ? record.coord.x : record.coord.x - record.width;
		final bottom = vertical ? record.coord.y - record.height : record.coord.y;
		final right = vertical ? record.coord.x + record.width : record.coord.x;
		final top = vertical ? record.coord.y : record.coord.y + record.height;
		return ConvertCoords.convertRect(frame.coreCoordinateSystem, frame.plotRect, new Point(left, bottom), new Point(right, top));
	}

	function recordAt(pick:PickResult<Tx, Ty>):Null<BarDataRec<Tx, Ty>> {
		if (pick.groupIndex < 0 || pick.groupIndex >= barCalc.dataByGroup.length) {
			return null;
		}
		final group = barCalc.dataByGroup[pick.groupIndex];
		if (pick.pointIndex < 0 || pick.pointIndex >= group.length) {
			return null;
		}
		return group[pick.pointIndex];
	}
}

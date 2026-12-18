package hxchart.js.trails;

import hxchart.core.chart.Invalidation;
import hxchart.core.chart.InvalidationTools;
import hxchart.core.events.EventLayer.EventObject;
import hxchart.core.interaction.PickResult;
import hxchart.core.styling.ChartTheme;
import hxchart.core.styling.StyleValue;
import hxchart.core.trails.TrailInfo;
import hxchart.core.trails.VoteBar.VoteBarDataRec;
import hxchart.core.trails.VoteBar in VoteBarCalc;
import hxchart.core.utils.Point;
import hxchart.js.axis.Axis.AxisLayout;
import hxchart.js.plot.PlotRect;
import hxchart.js.plot.TrailFrame;
import hxchart.js.render.Layer;
import hxchart.js.render.Renderer;
import hxchart.js.render.Shapes;
import hxchart.js.utils.ConvertCoords;

/**
 * Draws `voteBar` as one horizontal rounded bar per category over a full-length track, over the
 * core `hxchart.core.trails.VoteBar` calculation: the core sums duplicate categories, resolves each
 * share of the active span, the per-record color and the border. A category without votes still
 * shows its track. Hidden groups are skipped in draw and pick; the hover highlight goes into the
 * hover layer only.
 */
class VoteBar<Tx, Ty> implements TrailRenderer<Tx, Ty> {
	static final BAR_CORNER_RADIUS:Float = 6;
	static final TRACK_ALPHA:Float = 1;
	static final HOVER_FILL_BOOST:Float = 0.25;
	static final HOVER_ALPHA:Float = 0.9;
	static final HOVER_BORDER_GROWTH:Float = 2;
	static final FULL_ALPHA:Float = 1;

	public var id:String;
	public var trailInfo:TrailInfo<Tx, Ty>;
	public var hiddenGroups:Map<String, Bool>;
	public final voteBarCalc:VoteBarCalc<Tx, Ty>;

	final renderer:Renderer;
	final frameProvider:() -> TrailFrame;
	var hoveredPick:Null<PickResult<Tx, Ty>>;

	public function new(trailInfo:TrailInfo<Tx, Ty>, axisLayout:AxisLayout, renderer:Renderer, frameProvider:() -> TrailFrame, id:String) {
		this.id = id;
		this.trailInfo = trailInfo;
		this.renderer = renderer;
		this.frameProvider = frameProvider;
		this.voteBarCalc = new VoteBarCalc(trailInfo, axisLayout.axisCalc, frameProvider().coreCoordinateSystem);
		this.voteBarCalc.validateChart();
	}

	public function setTrailInfo(info:TrailInfo<Tx, Ty>):Void {
		trailInfo = info;
		voteBarCalc.trailInfo = info;
		if (info.id != null) {
			id = info.id;
		}
	}

	public function refresh(flags:Invalidation):Void {
		if (InvalidationTools.needsData(flags)) {
			voteBarCalc.setData(trailInfo.data, trailInfo.style);
		}
		if (InvalidationTools.needsPosition(flags)) {
			voteBarCalc.positionData(trailInfo.style);
		}
		if (InvalidationTools.needsRender(flags)) {
			drawBars(frameProvider());
		}
	}

	public function pick(local:Point, core:Point, corePerPixel:Float):Null<PickResult<Tx, Ty>> {
		final picked = voteBarCalc.pick(core, corePerPixel);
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
			throw 'VoteBar: pick ${pick.pointIndex} is outside the trail data';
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
		for (record in voteBarCalc.data) {
			if (HiddenGroups.isHidden(hiddenGroups, style, record.groupIndex)) {
				continue;
			}
			drawTrack(frame, record);
			drawBar(frame, record);
		}
	}

	function drawTrack(frame:TrailFrame, record:VoteBarDataRec<Tx, Ty>):Void {
		final rect = screenRectOf(frame, record, record.trackStart, record.trackWidth);
		if (rect.width <= 0 || rect.height <= 0) {
			return;
		}
		Shapes.roundedRect(renderer, rect.x, rect.y, rect.width, rect.height, BAR_CORNER_RADIUS, ChartTheme.trackColor, TRACK_ALPHA);
	}

	function drawBar(frame:TrailFrame, record:VoteBarDataRec<Tx, Ty>):Void {
		final rect = screenRectOf(frame, record, record.coord.x - record.width, record.width);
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
		final rect = screenRectOf(frameProvider(), record, record.coord.x - record.width, record.width);
		if (rect.width <= 0 || rect.height <= 0) {
			return;
		}
		Shapes.borderedRoundedRect(renderer, rect.x - HOVER_BORDER_GROWTH, rect.y - HOVER_BORDER_GROWTH, rect.width + HOVER_BORDER_GROWTH * 2,
			rect.height + HOVER_BORDER_GROWTH * 2, BAR_CORNER_RADIUS + HOVER_BORDER_GROWTH, record.color,
			Math.min(record.alpha + HOVER_FILL_BOOST, FULL_ALPHA), record.color, HOVER_ALPHA, record.borderWidth + HOVER_BORDER_GROWTH);
	}

	function screenRectOf(frame:TrailFrame, record:VoteBarDataRec<Tx, Ty>, startX:Float, length:Float):PlotRect {
		final low = new Point(startX, record.coord.y);
		final high = new Point(startX + length, record.coord.y + record.height);
		return ConvertCoords.convertRect(frame.coreCoordinateSystem, frame.plotRect, low, high);
	}

	function recordAt(pick:PickResult<Tx, Ty>):Null<VoteBarDataRec<Tx, Ty>> {
		final categories = voteBarCalc.data;
		return pick.pointIndex >= 0 && pick.pointIndex < categories.length ? categories[pick.pointIndex] : null;
	}
}

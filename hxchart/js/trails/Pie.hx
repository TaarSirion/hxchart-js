package hxchart.js.trails;

import hxchart.core.chart.Invalidation;
import hxchart.core.chart.InvalidationTools;
import hxchart.core.events.EventLayer.EventObject;
import hxchart.core.interaction.PickResult;
import hxchart.core.styling.StyleValue;
import hxchart.core.styling.TrailStyle.TrailStyleTools;
import hxchart.core.trails.Pie.PieData;
import hxchart.core.trails.Pie in PieCalc;
import hxchart.core.trails.TrailInfo;
import hxchart.core.utils.Point;
import hxchart.js.plot.PlotRect;
import hxchart.js.plot.TrailFrame;
import hxchart.js.render.Layer;
import hxchart.js.render.Renderer;
import hxchart.js.render.Shapes;

private typedef PieGeometry = {
	center:Point,
	radius:Float,
	holeRadius:Float
};

/**
 * Draws `pie` as one annulus sector per data record over the core
 * `hxchart.core.trails.Pie` calculation: the core assigns the slice angles and the per-record
 * color, alpha and border, resolves `TrailStyle.innerRadius` into the clamped donut hole and
 * groups the slices by category. A plain pie is the sector with a zero inner radius, so the donut
 * is the same shape with a hole.
 *
 * The pie is drawn around the centre of the plot rect with the smaller plot side as its diameter;
 * no axis pair is needed. Hidden groups are skipped in draw and pick. The hover highlight redraws
 * the hovered slice with a brighter fill and a thicker border into the hover layer only.
 */
class Pie<Tx, Ty> implements TrailRenderer<Tx, Ty> {
	static final PIE_PADDING:Float = 0.9;
	static final HOVER_FILL_BOOST:Float = 0.25;
	static final HOVER_BORDER_GROWTH:Float = 2;
	static final FULL_ALPHA:Float = 1;
	static final RADIANS_PER_DEGREE:Float = Math.PI / 180;
	static final DEGREES_PER_RADIAN:Float = 180 / Math.PI;
	static final DEGREES_PER_TURN:Float = 360;

	public var id:String;
	public var trailInfo:TrailInfo<Tx, Ty>;
	public var hiddenGroups:Map<String, Bool>;
	public final pieCalc:PieCalc<Tx, Ty>;

	final renderer:Renderer;
	final frameProvider:() -> TrailFrame;
	var hoveredPick:Null<PickResult<Tx, Ty>>;

	public function new(trailInfo:TrailInfo<Tx, Ty>, renderer:Renderer, frameProvider:() -> TrailFrame, id:String) {
		this.id = id;
		this.trailInfo = trailInfo;
		this.renderer = renderer;
		this.frameProvider = frameProvider;
		this.pieCalc = new PieCalc(trailInfo, frameProvider().coreCoordinateSystem);
		this.pieCalc.validateChart();
	}

	public function setTrailInfo(info:TrailInfo<Tx, Ty>):Void {
		trailInfo = info;
		pieCalc.trailInfo = info;
		if (info.id != null) {
			id = info.id;
		}
	}

	public function refresh(flags:Invalidation):Void {
		if (InvalidationTools.needsData(flags)) {
			pieCalc.setData(trailInfo.data, trailInfo.style);
		}
		if (InvalidationTools.needsPosition(flags)) {
			pieCalc.coordSystem = frameProvider().coreCoordinateSystem;
			pieCalc.positionData(trailInfo.style);
		}
		if (InvalidationTools.needsRender(flags)) {
			drawSlices(frameProvider());
		}
	}

	public function pick(local:Point, core:Point, corePerPixel:Float):Null<PickResult<Tx, Ty>> {
		final geometry = geometryOf(frameProvider().plotRect, pieCalc.innerRadius);
		final dx = local.x - geometry.center.x;
		final dy = local.y - geometry.center.y;
		final distanceSq = dx * dx + dy * dy;
		if (distanceSq > geometry.radius * geometry.radius) {
			return null;
		}
		if (geometry.holeRadius > 0 && distanceSq < geometry.holeRadius * geometry.holeRadius) {
			return null;
		}
		final rawAngle = Math.atan2(dy, dx) * DEGREES_PER_RADIAN;
		return sliceAt(rawAngle < 0 ? rawAngle + DEGREES_PER_TURN : rawAngle);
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
			throw 'Pie: pick ${pick.groupIndex}/${pick.pointIndex} is outside the trail data';
		}
		return {
			coords: [pieCalc.sliceAnchor(pick.groupIndex, pick.pointIndex)],
			values: [record.values.x, record.values.y],
			color: record.color,
			alpha: record.alpha,
			size: null,
			border: {
				thickness: Global(record.borderThickness),
				color: Global(record.borderColor),
				alpha: Global(record.borderAlpha)
			},
			render: null
		};
	}

	static function geometryOf(plot:PlotRect, innerRadius:Float):PieGeometry {
		final center = new Point(plot.x + plot.width / 2, plot.y + plot.height / 2);
		final radius = Math.min(plot.width, plot.height) / 2 * PIE_PADDING;
		return {center: center, radius: radius, holeRadius: radius * innerRadius};
	}

	function drawSlices(frame:TrailFrame):Void {
		final geometry = geometryOf(frame.plotRect, pieCalc.innerRadius);
		for (groupIndex => group in pieCalc.dataByGroup) {
			if (HiddenGroups.isHidden(hiddenGroups, trailInfo.style, groupIndex)) {
				continue;
			}
			for (record in group) {
				if (record.allowed && record.endAngle > record.startAngle) {
					drawSlice(geometry, record, record.alpha, 0);
				}
			}
		}
	}

	function drawHover():Void {
		final picked = hoveredPick;
		if (picked == null) {
			return;
		}
		final record = recordAt(picked);
		if (record == null || HiddenGroups.isHidden(hiddenGroups, trailInfo.style, picked.groupIndex)) {
			return;
		}
		final geometry = geometryOf(frameProvider().plotRect, pieCalc.innerRadius);
		final alpha = Math.min(record.alpha + HOVER_FILL_BOOST, FULL_ALPHA);
		drawSlice(geometry, record, alpha, HOVER_BORDER_GROWTH);
	}

	function drawSlice(geometry:PieGeometry, record:PieData<Tx, Ty>, alpha:Float, borderGrowth:Float):Void {
		final start = record.startAngle * RADIANS_PER_DEGREE;
		final end = record.endAngle * RADIANS_PER_DEGREE;
		Shapes.annulusSector(renderer, geometry.center.x, geometry.center.y, geometry.holeRadius, geometry.radius, start, end,
			record.color, alpha);
		Shapes.annulusSectorOutline(renderer, geometry.center.x, geometry.center.y, geometry.holeRadius, geometry.radius, start, end,
			record.borderThickness + borderGrowth, record.borderColor, record.borderAlpha);
	}

	function sliceAt(angle:Float):Null<PickResult<Tx, Ty>> {
		for (groupIndex => group in pieCalc.dataByGroup) {
			if (HiddenGroups.isHidden(hiddenGroups, trailInfo.style, groupIndex)) {
				continue;
			}
			for (pointIndex => record in group) {
				if (!record.allowed || angle < record.startAngle || angle >= record.endAngle) {
					continue;
				}
				return {
					trailId: id,
					pointIndex: pointIndex,
					groupIndex: groupIndex,
					group: TrailStyleTools.groupNameFor(trailInfo.style.groups, groupIndex),
					values: {x: record.values.x, y: record.values.y},
					color: record.color,
					alpha: record.alpha,
					size: null,
					borderThickness: record.borderThickness,
					corePoint: pieCalc.sliceAnchor(groupIndex, pointIndex)
				};
			}
		}
		return null;
	}

	function recordAt(pick:PickResult<Tx, Ty>):Null<PieData<Tx, Ty>> {
		if (pick.groupIndex < 0 || pick.groupIndex >= pieCalc.dataByGroup.length) {
			return null;
		}
		final group = pieCalc.dataByGroup[pick.groupIndex];
		return pick.pointIndex >= 0 && pick.pointIndex < group.length ? group[pick.pointIndex] : null;
	}
}

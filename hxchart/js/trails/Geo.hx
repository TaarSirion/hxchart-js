package hxchart.js.trails;

import hxchart.core.chart.Invalidation;
import hxchart.core.chart.InvalidationTools;
import hxchart.core.coordinates.CoordinateSystem;
import hxchart.core.data.DataLayer.TrailData;
import hxchart.core.events.EventLayer.EventObject;
import hxchart.core.interaction.PickResult;
import hxchart.core.styling.TrailStyle.TrailStyleTools;
import hxchart.core.trails.Geo.GeoData;
import hxchart.core.trails.Geo in GeoCalc;
import hxchart.core.trails.TrailInfo;
import hxchart.core.utils.Point;
import hxchart.js.plot.PlotRect;
import hxchart.js.plot.TrailFrame;
import hxchart.js.render.Layer;
import hxchart.js.render.Renderer;

private typedef GeoFit = {
	scale:Float,
	centerX:Float,
	centerY:Float,
	midX:Float,
	midY:Float
};

private typedef GeoRing = {
	groupIndex:Int,
	points:Array<Point>,
	area:Float
};

private typedef GeoRegion = {
	groupIndex:Int,
	ring:Array<Point>,
	holes:Array<Array<Point>>,
	area:Float
};

private typedef GeoStroke = {
	color:Int,
	thickness:Float,
	alpha:Float
};

/**
 * Draws `geo` by fitting the geometry projected by `hxchart.core.trails.Geo` (Equal Earth, fed by
 * `hxchart.core.geo.GeoJson`) into the plot rect with one uniform scale, so the map keeps its
 * aspect ratio in a square and in a wide frame. Every outer ring is one closed region filled with
 * its group's palette color and outlined with the trail's border color; rings wound the other way
 * are the holes of the smallest outer ring containing them and are added as further subpaths, so
 * the renderer's winding fill rule punches them instead of filling them.
 *
 * Hidden groups are skipped in draw and pick. A pick reports the region's group and the data
 * values of its nearest vertex; the hover highlight redraws the picked region with a brighter
 * fill and a thicker border into the hover layer only.
 */
class Geo<Tx, Ty> implements TrailRenderer<Tx, Ty> {
	static final PADDING:Float = 0.08;
	static final MIN_RING_POINTS:Int = 3;
	static final AREA_TOLERANCE:Float = 1e-6;
	static final DEFAULT_COLOR:Int = 0x000000;
	static final DEFAULT_FILL_ALPHA:Float = 0.5;
	static final DEFAULT_ALPHA:Float = 1;
	static final DEFAULT_BORDER_THICKNESS:Float = 1;
	static final HOVER_FILL_BOOST:Float = 0.25;
	static final HOVER_BORDER_GROWTH:Float = 2;
	static final FULL_ALPHA:Float = 1;

	public var id:String;
	public var trailInfo:TrailInfo<Tx, Ty>;
	public var hiddenGroups:Map<String, Bool>;
	public final geoCalc:GeoCalc<Tx, Ty>;

	final renderer:Renderer;
	final frameProvider:() -> TrailFrame;

	var regions:Array<GeoRegion> = [];
	var valuesByGroup:Array<Array<{x:Tx, y:Ty}>> = [];
	var hoveredPick:Null<PickResult<Tx, Ty>>;

	public function new(trailInfo:TrailInfo<Tx, Ty>, renderer:Renderer, frameProvider:() -> TrailFrame, id:String) {
		this.id = id;
		this.trailInfo = trailInfo;
		this.renderer = renderer;
		this.frameProvider = frameProvider;
		this.geoCalc = new GeoCalc(trailInfo, new CoordinateSystem());
		this.geoCalc.validateChart();
		rebuildGeometry();
	}

	public function setTrailInfo(info:TrailInfo<Tx, Ty>):Void {
		trailInfo = info;
		geoCalc.trailInfo = info;
		if (info.id != null) {
			id = info.id;
		}
	}

	public function refresh(flags:Invalidation):Void {
		final changedData = InvalidationTools.needsData(flags);
		final changedPosition = InvalidationTools.needsPosition(flags);
		if (changedData) {
			geoCalc.setData(trailInfo.data, trailInfo.style);
		}
		if (changedData || changedPosition) {
			geoCalc.positionData(trailInfo.style);
			rebuildGeometry();
		}
		if (InvalidationTools.needsRender(flags)) {
			draw(frameProvider());
		}
	}

	public function pick(local:Point, core:Point, corePerPixel:Float):Null<PickResult<Tx, Ty>> {
		final fit = fitOf(frameProvider().plotRect);
		if (fit == null || fit.scale == 0) {
			return null;
		}
		final point = new Point(fit.midX + (local.x - fit.centerX) / fit.scale, fit.midY - (local.y - fit.centerY) / fit.scale);
		for (region in regions) {
			if (HiddenGroups.isHidden(hiddenGroups, trailInfo.style, region.groupIndex)) {
				continue;
			}
			if (contains(region, point)) {
				return pickOf(region, point);
			}
		}
		return null;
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
		final stroke = strokeStyleOf(pick.groupIndex);
		return {
			coords: [pick.corePoint],
			values: [pick.values.x, pick.values.y],
			color: colorOf(pick.groupIndex),
			alpha: fillAlphaOf(),
			size: null,
			border: {
				thickness: Global(stroke.thickness),
				color: Global(stroke.color),
				alpha: Global(stroke.alpha)
			},
			render: null
		};
	}

	function draw(frame:TrailFrame):Void {
		final fit = fitOf(frame.plotRect);
		if (fit == null) {
			return;
		}
		for (region in regions) {
			if (!HiddenGroups.isHidden(hiddenGroups, trailInfo.style, region.groupIndex)) {
				fillRegion(fit, region, fillAlphaOf(), 0);
			}
		}
	}

	function drawHover():Void {
		final picked = hoveredPick;
		if (picked == null) {
			return;
		}
		final fit = fitOf(frameProvider().plotRect);
		if (fit == null) {
			return;
		}
		var region:Null<GeoRegion> = null;
		for (candidate in regions) {
			if (candidate.groupIndex == picked.groupIndex) {
				region = candidate;
				break;
			}
		}
		if (region == null || HiddenGroups.isHidden(hiddenGroups, trailInfo.style, region.groupIndex)) {
			return;
		}
		final alpha = Math.min(fillAlphaOf() + HOVER_FILL_BOOST, FULL_ALPHA);
		fillRegion(fit, region, alpha, HOVER_BORDER_GROWTH);
	}

	function fillRegion(fit:GeoFit, region:GeoRegion, alpha:Float, borderGrowth:Float):Void {
		renderer.beginPath();
		addRingToPath(fit, region.ring);
		for (hole in region.holes) {
			addRingToPath(fit, hole);
		}
		renderer.fill(colorOf(region.groupIndex), alpha);
		final stroke = strokeStyleOf(region.groupIndex);
		renderer.stroke(stroke.thickness + borderGrowth, stroke.color, stroke.alpha);
	}

	function addRingToPath(fit:GeoFit, ring:Array<Point>):Void {
		if (ring.length == 0) {
			return;
		}
		for (index => point in ring) {
			final x = fit.centerX + (point.x - fit.midX) * fit.scale;
			final y = fit.centerY - (point.y - fit.midY) * fit.scale;
			if (index == 0) {
				renderer.moveTo(x, y);
			} else {
				renderer.lineTo(x, y);
			}
		}
		renderer.closePath();
	}

	function rebuildGeometry():Void {
		valuesByGroup = valuesByGroupOf(trailInfo.data);
		regions = regionsOf(projectedRings());
	}

	function projectedRings():Array<GeoRing> {
		final rings:Array<GeoRing> = [];
		for (groupIndex => group in geoCalc.dataByGroup) {
			final points:Array<Point> = [];
			for (record in group) {
				final projected = record.coords;
				if (projected != null && Math.isFinite(projected.x) && Math.isFinite(projected.y)) {
					points.push(projected);
				}
			}
			if (points.length < MIN_RING_POINTS) {
				continue;
			}
			var sum = 0.0;
			for (index in 0...points.length) {
				final current = points[index];
				final next = points[(index + 1) % points.length];
				sum += current.x * next.y - next.x * current.y;
			}
			final area = sum / 2;
			rings.push({groupIndex: groupIndex, points: points, area: area});
		}
		return rings;
	}

	static function regionsOf(rings:Array<GeoRing>):Array<GeoRegion> {
		final regions:Array<GeoRegion> = [];
		if (rings.length == 0) {
			return regions;
		}
		var referenceRing = rings[0];
		for (ring in rings) {
			if (Math.abs(ring.area) > Math.abs(referenceRing.area)) {
				referenceRing = ring;
			}
		}
		final outerIsPositive = referenceRing.area >= 0;
		final holes:Array<GeoRing> = [];
		for (ring in rings) {
			if (ring.area == 0 || (ring.area > 0) == outerIsPositive) {
				regions.push({groupIndex: ring.groupIndex, ring: ring.points, holes: [], area: Math.abs(ring.area)});
			} else {
				holes.push(ring);
			}
		}
		for (hole in holes) {
			final holeArea = Math.abs(hole.area);
			var owner:Null<GeoRegion> = null;
			for (region in regions) {
				if (region.area <= holeArea * (1 + AREA_TOLERANCE) || !pointInRing(hole.points[0], region.ring)) {
					continue;
				}
				if (owner == null || region.area < owner.area) {
					owner = region;
				}
			}
			if (owner == null) {
				regions.push({groupIndex: hole.groupIndex, ring: hole.points, holes: [], area: holeArea});
				continue;
			}
			owner.holes.push(hole.points);
		}
		return regions;
	}

	static function contains(region:GeoRegion, point:Point):Bool {
		if (!pointInRing(point, region.ring)) {
			return false;
		}
		for (hole in region.holes) {
			if (pointInRing(point, hole)) {
				return false;
			}
		}
		return true;
	}

	static function pointInRing(point:Point, ring:Array<Point>):Bool {
		var inside = false;
		var previous = ring[ring.length - 1];
		for (current in ring) {
			if ((previous.y > point.y) != (current.y > point.y)) {
				final crossingX = previous.x + (point.y - previous.y) * (current.x - previous.x) / (current.y - previous.y);
				if (point.x < crossingX) {
					inside = !inside;
				}
			}
			previous = current;
		}
		return inside;
	}

	function valuesByGroupOf(data:TrailData<Tx, Ty>):Array<Array<{x:Tx, y:Ty}>> {
		final groups = data.getGroups();
		final registry = trailInfo.style != null ? trailInfo.style.groups : null;
		final buckets:Array<Array<{x:Tx, y:Ty}>> = [];
		for (_ in geoCalc.dataByGroup) {
			buckets.push([]);
		}
		for (index in 0...data.x.length) {
			final registered = registry != null ? registry.get(groups[index]) : null;
			final groupIndex = registered != null ? registered : 0;
			if (groupIndex < buckets.length) {
				buckets[groupIndex].push({x: data.x[index], y: data.y[index]});
			}
		}
		return buckets;
	}

	function pickOf(region:GeoRegion, point:Point):Null<PickResult<Tx, Ty>> {
		final vertexIndex = nearestIndex(region.ring, point);
		final values = valuesOf(region.groupIndex, vertexIndex);
		if (values == null) {
			return null;
		}
		return {
			trailId: id,
			pointIndex: vertexIndex,
			groupIndex: region.groupIndex,
			group: TrailStyleTools.groupNameFor(trailInfo.style.groups, region.groupIndex),
			values: values,
			color: colorOf(region.groupIndex),
			alpha: fillAlphaOf(),
			size: null,
			borderThickness: strokeStyleOf(region.groupIndex).thickness,
			corePoint: region.ring[vertexIndex]
		};
	}

	function valuesOf(groupIndex:Int, index:Int):Null<{x:Tx, y:Ty}> {
		if (groupIndex < 0 || groupIndex >= valuesByGroup.length) {
			return null;
		}
		final group = valuesByGroup[groupIndex];
		if (group.length == 0) {
			return null;
		}
		return group[index < group.length ? index : 0];
	}

	static function nearestIndex(ring:Array<Point>, point:Point):Int {
		var nearest = 0;
		var nearestDistance = Math.POSITIVE_INFINITY;
		for (index => vertex in ring) {
			final dx = point.x - vertex.x;
			final dy = point.y - vertex.y;
			final distance = dx * dx + dy * dy;
			if (distance < nearestDistance) {
				nearest = index;
				nearestDistance = distance;
			}
		}
		return nearest;
	}

	function fitOf(plot:PlotRect):Null<GeoFit> {
		if (plot.width <= 0 || plot.height <= 0) {
			return null;
		}
		var minX = Math.POSITIVE_INFINITY;
		var maxX = Math.NEGATIVE_INFINITY;
		var minY = Math.POSITIVE_INFINITY;
		var maxY = Math.NEGATIVE_INFINITY;
		for (group in geoCalc.dataByGroup) {
			for (record in group) {
				final point = record.coords;
				if (point == null || !Math.isFinite(point.x) || !Math.isFinite(point.y)) {
					continue;
				}
				minX = Math.min(minX, point.x);
				maxX = Math.max(maxX, point.x);
				minY = Math.min(minY, point.y);
				maxY = Math.max(maxY, point.y);
			}
		}
		if (minX > maxX || minY > maxY) {
			return null;
		}
		return {
			scale: scaleFor(maxX - minX, maxY - minY, plot.width * (1 - 2 * PADDING), plot.height * (1 - 2 * PADDING)),
			centerX: plot.x + plot.width / 2,
			centerY: plot.y + plot.height / 2,
			midX: (minX + maxX) / 2,
			midY: (minY + maxY) / 2
		};
	}

	static function scaleFor(spanX:Float, spanY:Float, availableWidth:Float, availableHeight:Float):Float {
		if (spanX <= 0 && spanY <= 0) {
			return 1;
		}
		if (spanX <= 0) {
			return availableHeight / spanY;
		}
		if (spanY <= 0) {
			return availableWidth / spanX;
		}
		return Math.min(availableWidth / spanX, availableHeight / spanY);
	}

	function colorOf(groupIndex:Int):Int {
		final palette = trailInfo.style != null ? trailInfo.style.colorPalette : null;
		if (palette == null || palette.length == 0) {
			return DEFAULT_COLOR;
		}
		return palette[groupIndex % palette.length];
	}

	function fillAlphaOf():Float {
		final style = trailInfo.style;
		return style != null && style.fillAlpha != null ? style.fillAlpha : DEFAULT_FILL_ALPHA;
	}

	function strokeStyleOf(groupIndex:Int):GeoStroke {
		final style = trailInfo.style;
		final border = style != null ? style.borderStyle : null;
		final styleSize = style != null ? style.size : null;
		final styleAlpha = style != null ? style.alpha : null;
		final fallbackThickness = styleSize != null ? TrailStyleTools.resolve(styleSize, 0, groupIndex) : DEFAULT_BORDER_THICKNESS;
		final fallbackAlpha = styleAlpha != null ? TrailStyleTools.resolve(styleAlpha, 0, groupIndex) : DEFAULT_ALPHA;
		if (border == null) {
			return {color: colorOf(groupIndex), thickness: fallbackThickness, alpha: fallbackAlpha};
		}
		return {
			color: border.color != null ? TrailStyleTools.resolve(border.color, 0, groupIndex) : colorOf(groupIndex),
			thickness: border.thickness != null ? TrailStyleTools.resolve(border.thickness, 0, groupIndex) : fallbackThickness,
			alpha: border.alpha != null ? TrailStyleTools.resolve(border.alpha, 0, groupIndex) : fallbackAlpha
		};
	}
}

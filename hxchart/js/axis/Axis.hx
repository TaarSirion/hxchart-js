package hxchart.js.axis;

import hxchart.core.axis.Axis in AxisCalc;
import hxchart.core.axis.AxisInfo;
import hxchart.core.axis.AxisTitle;
import hxchart.core.coordinates.CoordinateSystem;
import hxchart.core.styling.ChartTheme;
import hxchart.core.tick.Tick;
import hxchart.core.tickinfo.DateTickInfo;
import hxchart.core.tickinfo.DomainEvent;
import hxchart.core.tickinfo.NumericTickInfo;
import hxchart.core.utils.CompassOrientation;
import hxchart.core.utils.Point;
import hxchart.js.axis.AxisTools.LabelBox;
import hxchart.js.plot.PlotRect;
import hxchart.js.render.Renderer;
import hxchart.js.render.TextStyle.TextAlign;
import hxchart.js.render.TextStyle.TextBaseline;

/**
 * Layout of one axis pair: a core axis calculation over the pair's infos, plus the
 * conversion from its layout units (0..100) to chart pixels. One instance is shared by all
 * axes of the pair.
 */
class AxisLayout {
	static final LAYOUT_MIN:Float = 0;
	static final LAYOUT_MAX:Float = 100;

	public final pairKey:String;
	public final infos:Array<AxisInfo>;
	public var width(default, null):Float = 0;
	public var height(default, null):Float = 0;
	public var x(default, null):Float = 0;
	public var y(default, null):Float = 0;

	/** Core axis calculation shared with the trail renderers: ticks and layout in 0..100 units. */
	public final axisCalc:AxisCalc;

	final space:CoordinateSystem;

	public function new(pairKey:String, infos:Array<AxisInfo>) {
		this.pairKey = pairKey;
		this.infos = infos;
		space = new CoordinateSystem();
		space.start = new Point(LAYOUT_MIN, LAYOUT_MIN);
		space.end = new Point(LAYOUT_MAX, LAYOUT_MAX);
		axisCalc = new AxisCalc(infos, space);
	}

	/** Sets the chart area in CSS pixels the layout converts against and its top-left corner. */
	public function setSize(width:Float, height:Float, x:Float = 0, y:Float = 0):Void {
		this.width = width;
		this.height = height;
		this.x = x;
		this.y = y;
	}

	/** Recomputes the pair's axis start points, tick spans and ticks for the current domains. */
	public function refresh():Void {
		axisCalc.positionStartPoint();
		axisCalc.setTicks(false);
	}

	/** Ticks of one info, in the order the core calculation produced them. */
	public function ticksOf(info:AxisInfo):Array<Tick> {
		final index = infos.indexOf(info);
		return index < 0 ? [] : axisCalc.ticksPerInfo[index];
	}

	/** The plot axis with the given rotation, skipping right-edge value axes. */
	public function plotAxis(rotation:Int):Null<AxisInfo> {
		return axisCalc.plotAxisOf(rotation);
	}

	/** Zero point of the pair in layout units, or null before the first refresh. */
	public function zeroPoint():Null<Point> {
		return axisCalc.zeroPoint;
	}

	/** Converts a layout point (0..100, y up) to chart pixels (y down). */
	public function toScreen(point:Point):Point {
		final scaleX = width / (space.end.x - space.start.x);
		final scaleY = height / (space.end.y - space.start.y);
		return new Point(x + scaleX * (point.x - space.start.x), y + height - scaleY * (point.y - space.start.y));
	}
}

/**
 * One axis of a pair: its ticks, measured gutter requirements and overlay drawing. The axis
 * mutates the shared `AxisInfo` (tick info, tick margin) and draws into whichever layer is
 * active; it owns no renderer state.
 */
class Axis {
	public final pairKey:String;
	public final info:AxisInfo;

	var layout:Null<AxisLayout>;
	var ticks:Array<Tick> = [];

	public function new(pairKey:String, info:AxisInfo) {
		this.pairKey = pairKey;
		this.info = info;
	}

	/** Binds the shared pair layout that positions this axis; called by the chart. */
	public function attach(layout:AxisLayout):Void {
		this.layout = layout;
	}

	/**
	 * Pulls the ticks of the last layout refresh and rewrites their labels from the axis
	 * tick info and style. The shared layout must be refreshed first.
	 */
	public function refresh():Void {
		final current = layout;
		if (current == null) {
			return;
		}
		ticks = current.ticksOf(info).copy();
		final tickInfo = info.tickInfo;
		if (tickInfo == null) {
			return;
		}
		for (index in 0...ticks.length) {
			if (index < tickInfo.labels.length) {
				ticks[index].text = AxisTools.tickLabelText(info, tickInfo.labels[index]);
			}
		}
	}

	/**
	 * Re-ticks this axis for a new domain. Linear and date axes regenerate their ticks
	 * through the core tick infos; a categorical axis keeps its labels.
	 */
	public function setDomain(min:Float, max:Float, event:DomainEvent):Void {
		final tickInfo = info.tickInfo;
		if (tickInfo == null) {
			return;
		}
		switch (info.type) {
			case linear:
				final previous = Std.isOfType(tickInfo, NumericTickInfo) ? cast(tickInfo, NumericTickInfo) : null;
				info.tickInfo = NumericTickInfo.forDomain(min, max, event, previous);
			case date:
				final previous = Std.isOfType(tickInfo, DateTickInfo) ? cast(tickInfo, DateTickInfo) : null;
				info.tickInfo = DateTickInfo.forDomain(min, max, event, previous);
			case categorical, null:
				return;
		}
		final current = layout;
		if (current != null) {
			current.refresh();
		}
		refresh();
	}

	/**
	 * Gutter this axis needs in CSS pixels, measured from its visible tick labels, title and
	 * subtitle. `thickness` is the near-side gutter, `endThickness` the far-side gutter of a
	 * right-edge value axis. Growing and capping the axis info's margins stays with the chart.
	 */
	public function measure(renderer:Renderer):{thickness:Float, endThickness:Float} {
		final labelExtent = maxLabelExtent(renderer);
		final labelNeed = labelExtent <= 0 ? 0.0 : AxisTools.TICK_LENGTH / 2 + AxisTools.LABEL_GAP + labelExtent
			+ AxisTools.LABEL_PADDING;
		final needed = Math.max(labelNeed, titleExtent(renderer));
		if (needed <= 0) {
			return {thickness: 0, endThickness: 0};
		}
		return info.isValueAxis() ? {thickness: 0, endThickness: needed} : {thickness: needed, endThickness: 0};
	}

	/**
	 * Draws the axis line, tick marks, labels and titles into the active layer. Gridlines are
	 * drawn separately with `drawGridlines`, below the trails; labels are skipped when they would
	 * collide.
	 */
	public function draw(renderer:Renderer):Void {
		final current = layout;
		if (current == null) {
			return;
		}
		drawAxisLine(renderer, current);
		drawTickMarks(renderer, current);
		drawLabels(renderer, current);
		drawTitles(renderer, current);
	}

	/** Draws this axis' gridlines into the active layer; the chart draws them below the trails. */
	public function drawGridlines(renderer:Renderer, plot:PlotRect):Void {
		final current = layout;
		if (current == null) {
			return;
		}
		if (info.gridlines == false || info.isValueAxis() || !AxisTools.isStandardOrientation(info)) {
			return;
		}
		if (plot.width <= 0 || plot.height <= 0) {
			return;
		}
		renderer.beginPath();
		var hasLine = false;
		for (tick in ticks) {
			if (tick.hidden || tick.isSub) {
				continue;
			}
			final center = screenOf(current, tick.middlePos);
			if (center == null) {
				continue;
			}
			addGridline(renderer, info.rotation, center, plot);
			hasLine = true;
		}
		if (hasLine) {
			renderer.stroke(AXIS_LINE_WIDTH, ChartTheme.gridColor, FULL_ALPHA);
		}
	}

	function maxLabelExtent(renderer:Renderer):Float {
		final usesWidth = info.rotation == 90;
		var extent = 0.0;
		for (tick in ticks) {
			if (tick.hidden || tick.isSub) {
				continue;
			}
			final measured = renderer.measureText(tick.text, AxisTools.tickFontSize(tick));
			extent = Math.max(extent, usesWidth ? measured.width : measured.height);
		}
		return extent;
	}

	function titleExtent(renderer:Renderer):Float {
		final title = info.title;
		final subTitle = info.subTitle;
		var extent = 0.0;
		if (title != null) {
			extent = AxisTools.TITLE_MARGIN + renderer.measureText(title.text, AxisTools.TITLE_FONT_SIZE).height;
		}
		if (subTitle != null) {
			final gap = title != null ? AxisTools.SUB_TITLE_GAP : AxisTools.TITLE_MARGIN;
			extent += gap + renderer.measureText(subTitle.text, AxisTools.SUB_TITLE_FONT_SIZE).height;
		}
		return extent;
	}

	static function addGridline(renderer:Renderer, rotation:Int, center:Point, plot:PlotRect):Void {
		if (rotation == 0) {
			final x = AxisTools.crisp(center.x);
			renderer.moveTo(x, plot.y);
			renderer.lineTo(x, plot.y + plot.height);
			return;
		}
		final y = AxisTools.crisp(center.y);
		renderer.moveTo(plot.x, y);
		renderer.lineTo(plot.x + plot.width, y);
	}

	function drawAxisLine(renderer:Renderer, current:AxisLayout):Void {
		if (info.showLine == false) {
			return;
		}
		final start = screenOf(current, info.start);
		final end = screenOf(current, info.end);
		if (start == null || end == null) {
			return;
		}
		snapLine(start, end);
		renderer.beginPath();
		renderer.moveTo(start.x, start.y);
		renderer.lineTo(end.x, end.y);
		renderer.stroke(AXIS_LINE_WIDTH, ChartTheme.axisColor, FULL_ALPHA);
	}

	function drawTickMarks(renderer:Renderer, current:AxisLayout):Void {
		if (info.showTicks == false) {
			return;
		}
		renderer.beginPath();
		var hasTick = false;
		for (tick in ticks) {
			if (tick.hidden) {
				continue;
			}
			final center = screenOf(current, tick.middlePos);
			if (center == null) {
				continue;
			}
			final endpoints = AxisTools.tickEndpoints(center, tick.tickRotation, AxisTools.tickLength(tick));
			snapLine(endpoints.start, endpoints.end);
			renderer.moveTo(endpoints.start.x, endpoints.start.y);
			renderer.lineTo(endpoints.end.x, endpoints.end.y);
			hasTick = true;
		}
		if (hasTick) {
			renderer.stroke(AXIS_LINE_WIDTH, ChartTheme.axisColor, FULL_ALPHA);
		}
	}

	function drawLabels(renderer:Renderer, current:AxisLayout):Void {
		final horizontal = info.rotation == 0;
		final checkOverlap = AxisTools.isStandardOrientation(info);
		var lastStart:Null<Float> = null;
		var lastEnd:Null<Float> = null;
		for (tick in ticks) {
			if (tick.hidden || tick.isSub) {
				continue;
			}
			final center = screenOf(current, tick.middlePos);
			if (center == null) {
				continue;
			}
			final size = AxisTools.tickFontSize(tick);
			final measured = renderer.measureText(tick.text, size);
			final distance = AxisTools.tickLength(tick) / 2 + AxisTools.LABEL_GAP;
			final box = AxisTools.labelBoxFor(tick.labelPosition, center, distance, measured.width, measured.height);
			if (checkOverlap) {
				final start = horizontal ? box.x : box.y;
				final end = start + (horizontal ? box.width : box.height);
				if (!isClearOfPrevious(start, end, lastStart, lastEnd)) {
					continue;
				}
				lastStart = start;
				lastEnd = end;
			}
			renderer.text(box.x + box.width / 2, box.y + box.height / 2, tick.text, size, ChartTheme.textColor, TextAlign.middle,
				TextBaseline.middle);
		}
	}

	static function isClearOfPrevious(start:Float, end:Float, previousStart:Null<Float>, previousEnd:Null<Float>):Bool {
		if (previousStart == null || previousEnd == null) {
			return true;
		}
		return start >= previousEnd + AxisTools.OVERLAP_GAP || end <= previousStart - AxisTools.OVERLAP_GAP;
	}

	function drawTitles(renderer:Renderer, current:AxisLayout):Void {
		final title = info.title;
		final subTitle = info.subTitle;
		if (title != null) {
			final titleBox = drawTitle(renderer, current, title, AxisTools.TITLE_FONT_SIZE, null);
			if (subTitle != null) {
				drawTitle(renderer, current, subTitle, AxisTools.SUB_TITLE_FONT_SIZE, titleBox);
			}
			return;
		}
		if (subTitle != null) {
			drawTitle(renderer, current, subTitle, AxisTools.SUB_TITLE_FONT_SIZE, null);
		}
	}

	function drawTitle(renderer:Renderer, current:AxisLayout, title:AxisTitle, size:Float, previous:Null<LabelBox>):LabelBox {
		final measured = renderer.measureText(title.text, size);
		final rotation = title.rotation != null ? title.rotation : info.rotation;
		final position = title.position;
		if (position != null) {
			final point = current.toScreen(position);
			renderer.textRotated(point.x, point.y, title.text, size, ChartTheme.textColor, TextAlign.start, TextBaseline.top, rotation);
			return {x: point.x, y: point.y, width: measured.width, height: measured.height};
		}
		final center = autoTitleCenter(current, measured, previous, rotation);
		renderer.textRotated(center.x, center.y, title.text, size, ChartTheme.textColor, TextAlign.middle, TextBaseline.middle, rotation);
		return {x: center.x - measured.width / 2, y: center.y - measured.height / 2, width: measured.width, height: measured.height};
	}

	function autoTitleCenter(current:AxisLayout, measured:{width:Float, height:Float}, previous:Null<LabelBox>,
			rotation:Int):Point {
		final start = screenOf(current, info.start);
		final end = screenOf(current, info.end);
		if (start == null || end == null) {
			return new Point(current.x + current.width / 2, current.y + current.height / 2);
		}
		final middleX = (start.x + end.x) / 2;
		final middleY = (start.y + end.y) / 2;
		final offset = titleOffset(measured, previous);
		final side = AxisTools.labelSideOf(info);
		final center = switch (side) {
			case N, NE, NW: new Point(middleX, start.y - offset);
			case E: new Point(start.x + offset, middleY);
			case W: new Point(start.x - offset, middleY);
			case S, SE, SW: new Point(middleX, start.y + offset);
		}
		final isQuarterTurn = Math.abs(rotation % HALF_TURN) == QUARTER_TURN;
		final visualWidth = isQuarterTurn ? measured.height : measured.width;
		final visualHeight = isQuarterTurn ? measured.width : measured.height;
		return new Point(clamp(center.x, current.x + visualWidth / 2 + EDGE_PADDING,
			current.x + current.width - visualWidth / 2 - EDGE_PADDING), clamp(center.y, current.y + visualHeight / 2 + EDGE_PADDING,
			current.y + current.height - visualHeight / 2 - EDGE_PADDING));
	}

	static function titleOffset(measured:{width:Float, height:Float}, previous:Null<LabelBox>):Float {
		if (previous == null) {
			return AxisTools.TITLE_MARGIN + measured.height / 2;
		}
		return AxisTools.TITLE_MARGIN + previous.height + AxisTools.SUB_TITLE_GAP + measured.height / 2;
	}

	static function clamp(value:Float, low:Float, high:Float):Float {
		if (high < low) {
			return (low + high) / 2;
		}
		return value < low ? low : (value > high ? high : value);
	}

	static function snapLine(start:Point, end:Point):Void {
		if (Math.abs(start.x - end.x) < SNAP_TOLERANCE) {
			final x = AxisTools.crisp(start.x);
			start.x = x;
			end.x = x;
			return;
		}
		final y = AxisTools.crisp(start.y);
		start.y = y;
		end.y = y;
	}

	static function screenOf(current:AxisLayout, point:Null<Point>):Null<Point> {
		return point == null ? null : current.toScreen(point);
	}

	static final AXIS_LINE_WIDTH:Float = 1;
	static final FULL_ALPHA:Float = 1;
	static final SNAP_TOLERANCE:Float = 0.01;
	static final EDGE_PADDING:Float = 1;
	static final HALF_TURN:Int = 180;
	static final QUARTER_TURN:Int = 90;
}

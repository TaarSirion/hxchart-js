package hxchart.js.axis;

import hxchart.core.axis.AxisInfo;
import hxchart.core.styling.ValueFormat;
import hxchart.core.tick.Tick;
import hxchart.core.utils.CompassOrientation;
import hxchart.core.utils.Point;
import hxchart.core.utils.TextFormatting;
import hxchart.core.utils.Trigonometry;

/**
 * A tick or title label box in CSS pixels: its top-left corner and measured size.
 */
typedef LabelBox = {
	var x:Float;
	var y:Float;
	var width:Float;
	var height:Float;
}

/**
 * Pure layout helpers shared by the axis overlay: label text, tick endpoints and label
 * anchoring. Nothing here touches the renderer or mutable axis state.
 */
class AxisTools {
	/** Major tick mark length in CSS pixels. */
	public static final TICK_LENGTH:Float = 7;

	/** Sub tick mark length in CSS pixels. */
	public static final SUB_TICK_LENGTH:Float = 4;

	/** Tick label font size in CSS pixels. */
	public static final TICK_FONT_SIZE:Float = 10;

	/** Sub tick label font size in CSS pixels. */
	public static final SUB_TICK_FONT_SIZE:Float = 8;

	/** Gap between a tick mark and its label in CSS pixels. */
	public static final LABEL_GAP:Float = 8;

	/** Extra label padding in CSS pixels folded into the measured gutter. */
	public static final LABEL_PADDING:Float = 4;

	/** Axis title font size in CSS pixels. */
	public static final TITLE_FONT_SIZE:Float = 17;

	/** Axis subtitle font size in CSS pixels. */
	public static final SUB_TITLE_FONT_SIZE:Float = 15;

	/** Distance between an axis line and its title in CSS pixels. */
	public static final TITLE_MARGIN:Float = 30;

	/** Gap between an axis title and its subtitle in CSS pixels. */
	public static final SUB_TITLE_GAP:Float = 4;

	/** Gap kept clear between two drawn tick labels in CSS pixels. */
	public static final OVERLAP_GAP:Float = 8;

	/** Upper bound for an auto-grown tick margin, in layout units (0..100). */
	public static final MAX_TICK_MARGIN:Float = 25;

	static final HALF_TURN:Float = 180;

	/**
	 * Text of one tick label. Numeric and date text comes already formatted from the tick
	 * info; only the style-level `percent` format is applied here.
	 */
	public static function tickLabelText(info:AxisInfo, rawLabel:String):String {
		final total = info.tickFormatTotal;
		if (info.tickFormat != ValueFormat.percent || total == null || total == 0 || !Math.isFinite(total)) {
			return rawLabel;
		}
		if (!TextFormatting.isPlainNumber(rawLabel)) {
			return rawLabel;
		}
		return TextFormatting.formatPercentLabel(Std.parseFloat(rawLabel), total);
	}

	/**
	 * Side of the axis the tick labels are placed on. Defaults to south for a horizontal
	 * axis and west for a vertical one.
	 */
	public static function labelSideOf(info:AxisInfo):CompassOrientation {
		final side = info.labelSide;
		if (side != null) {
			return side;
		}
		return info.rotation == 90 ? W : S;
	}

	/** Font size in CSS pixels for the given tick. */
	public static function tickFontSize(tick:Tick):Float {
		return tick.isSub ? SUB_TICK_FONT_SIZE : TICK_FONT_SIZE;
	}

	/** Tick mark length in CSS pixels for the given tick. */
	public static function tickLength(tick:Tick):Float {
		return tick.isSub ? SUB_TICK_LENGTH : TICK_LENGTH;
	}

	/**
	 * The two ends of a tick mark centered on `center`, perpendicular to the axis (its
	 * `rotation` already includes the quarter turn).
	 */
	public static function tickEndpoints(center:Point, rotation:Int, length:Float):{start:Point, end:Point} {
		return {
			start: Trigonometry.positionEndpoint(center, rotation, length / 2),
			end: Trigonometry.positionEndpoint(center, rotation + HALF_TURN, length / 2)
		};
	}

	/**
	 * Box of a label anchored at `center` with the given compass side, `distance` pixels
	 * away from the axis. Mirrors the reference backend's per-side anchoring.
	 */
	public static function labelBoxFor(labelPosition:CompassOrientation, center:Point, distance:Float, width:Float,
			height:Float):LabelBox {
		final point = Trigonometry.positionEndpoint(center, angleOf(labelPosition), distance);
		return switch (labelPosition) {
			case S: {x: point.x - width / 2, y: point.y - height / 2, width: width, height: height};
			case N: {x: point.x - width / 2, y: point.y + height, width: width, height: height};
			case E: {x: point.x, y: point.y - height / 2, width: width, height: height};
			case W: {x: point.x - width, y: point.y - height / 2, width: width, height: height};
			case NE: {x: point.x + width / 2, y: point.y + height, width: width, height: height};
			case NW: {x: point.x - width, y: point.y + height, width: width, height: height};
			case SE: {x: point.x + width / 2, y: point.y - height / 2, width: width, height: height};
			case SW: {x: point.x - width, y: point.y - height / 2, width: width, height: height};
		}
	}

	/** Snaps a coordinate to the pixel grid so a 1px stroke stays crisp. */
	public static function crisp(value:Float):Float {
		return Math.round(value) + 0.5;
	}

	/** Whether the axis runs along a standard orientation whose labels can be overlap-checked. */
	public static function isStandardOrientation(info:AxisInfo):Bool {
		return info.rotation == 0 || info.rotation == 90;
	}

	static function angleOf(labelPosition:CompassOrientation):Float {
		return switch (labelPosition) {
			case E: 0;
			case S, NE, NW: 90;
			case W: 180;
			case N, SE, SW: 270;
		}
	}
}

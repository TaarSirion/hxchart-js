package hxchart.js.axis;

import hxchart.core.axis.AxisInfo;
import hxchart.core.axis.AxisTitle;
import hxchart.core.tickinfo.DateTickInfo;
import hxchart.core.tickinfo.NumericTickInfo;
import hxchart.core.tickinfo.TickInfo;
import hxchart.core.utils.Point;

/**
 * Compares and merges normalized axis infos across an update. Only the fields the spec
 * owns are compared; the sticky layout fields (margins and title reservations) are kept
 * from the target so an update never shrinks a gutter.
 */
class AxisInfoTools {
	public static function isSameConfig(current:AxisInfo, next:AxisInfo):Bool {
		if (current.type != next.type) {
			return false;
		}
		if (current.rotation != next.rotation) {
			return false;
		}
		if (current.gridlines != next.gridlines) {
			return false;
		}
		if (current.showLine != next.showLine) {
			return false;
		}
		if (current.showTicks != next.showTicks) {
			return false;
		}
		if (current.labelSide != next.labelSide) {
			return false;
		}
		if (current.showZeroTick != next.showZeroTick) {
			return false;
		}
		if (current.tickFormat != next.tickFormat) {
			return false;
		}
		if (current.tickFormatTotal != next.tickFormatTotal) {
			return false;
		}
		return isSameTitle(current.title, next.title) && isSameTitle(current.subTitle, next.subTitle);
	}

	public static function isSameTickInfo(current:Null<TickInfo>, next:Null<TickInfo>):Bool {
		if (current == next) {
			return true;
		}
		if (current == null || next == null) {
			return false;
		}
		if (isNumeric(current) || isNumeric(next)) {
			if (!isNumeric(current) || !isNumeric(next)) {
				return false;
			}
			return isSameNumeric(cast(current, NumericTickInfo), cast(next, NumericTickInfo));
		}
		if (isDate(current) || isDate(next)) {
			if (!isDate(current) || !isDate(next)) {
				return false;
			}
			return isSameDate(cast(current, DateTickInfo), cast(next, DateTickInfo));
		}
		return isSameLabels(current, next) && current.zeroIndex == next.zeroIndex;
	}

	/**
	 * Copies the spec-owned fields of `source` onto `target` and grows the target's sticky
	 * margins, keeping `target.tickInfo` unless `shouldReplaceTickInfo` is set.
	 */
	public static function mergeInto(target:AxisInfo, source:AxisInfo, shouldReplaceTickInfo:Bool):Void {
		target.type = source.type;
		target.values = source.values;
		target.rotation = source.rotation;
		target.showZeroTick = source.showZeroTick;
		target.gridlines = source.gridlines;
		target.title = source.title;
		target.subTitle = source.subTitle;
		target.labelSide = source.labelSide;
		target.showLine = source.showLine;
		target.showTicks = source.showTicks;
		target.tickFormat = source.tickFormat;
		target.tickFormatTotal = source.tickFormatTotal;
		target.tickMargin = Math.max(target.tickMargin, source.tickMargin);
		target.endMargin = growMargin(target.endMargin, source.endMargin);
		if (target.titleReservation == null) {
			target.titleReservation = source.titleReservation;
		}
		if (target.subTitleReservation == null) {
			target.subTitleReservation = source.subTitleReservation;
		}
		if (shouldReplaceTickInfo) {
			target.tickInfo = source.tickInfo;
		}
	}

	static function isNumeric(info:TickInfo):Bool {
		return Std.isOfType(info, NumericTickInfo);
	}

	static function isDate(info:TickInfo):Bool {
		return Std.isOfType(info, DateTickInfo);
	}

	static function isSameNumeric(first:NumericTickInfo, second:NumericTickInfo):Bool {
		return first.min == second.min && first.max == second.max && isSameLabels(first, second)
			&& first.zeroIndex == second.zeroIndex;
	}

	static function isSameDate(first:DateTickInfo, second:DateTickInfo):Bool {
		return isSameDateValue(first.min, second.min) && isSameDateValue(first.max, second.max)
			&& first.format == second.format && isSameLabels(first, second) && first.zeroIndex == second.zeroIndex;
	}

	static function isSameDateValue(first:Null<Date>, second:Null<Date>):Bool {
		if (first == null || second == null) {
			return first == second;
		}
		return first.getTime() == second.getTime();
	}

	static function isSameLabels(first:TickInfo, second:TickInfo):Bool {
		if (first.tickNum != second.tickNum) {
			return false;
		}
		if (first.labels == null || second.labels == null) {
			return first.labels == second.labels;
		}
		if (first.labels.length != second.labels.length) {
			return false;
		}
		for (index in 0...first.labels.length) {
			if (first.labels[index] != second.labels[index]) {
				return false;
			}
		}
		return true;
	}

	static function isSameTitle(first:Null<AxisTitle>, second:Null<AxisTitle>):Bool {
		if (first == second) {
			return true;
		}
		if (first == null || second == null) {
			return false;
		}
		return first.text == second.text && first.rotation == second.rotation && isSamePoint(first.position, second.position);
	}

	static function isSamePoint(first:Null<Point>, second:Null<Point>):Bool {
		if (first == second) {
			return true;
		}
		if (first == null || second == null) {
			return false;
		}
		return first.x == second.x && first.y == second.y;
	}

	static function growMargin(current:Null<Float>, next:Null<Float>):Null<Float> {
		if (current == null) {
			return next;
		}
		if (next == null) {
			return current;
		}
		return Math.max(current, next);
	}
}

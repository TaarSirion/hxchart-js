package hxchart.js.plot;

import hxchart.core.legend.LegendInfo;
import hxchart.core.legend.LegendNodeData;
import hxchart.core.legend.LegendNodeStyling;
import hxchart.core.legend.LegendPosition;
import hxchart.core.legend.LegendSymbols;
import hxchart.core.legend.LegendTitle;
import hxchart.core.spec.InteractionSpec;
import hxchart.core.spec.LayoutSpec;
import hxchart.core.axis.AxisTitle;
import hxchart.core.utils.Point;

private enum LegendPositionKind {
	LeftSide;
	RightSide;
	TopSide;
	BottomSide;
	FreePosition;
}

private typedef LegendPositionKey = {
	kind:LegendPositionKind,
	x:Float,
	y:Float,
	vertical:Bool
};

/**
 * Value comparisons for the spec parts `SpecDiff` does not cover: layout and interactions.
 * Layout changes re-measure the chart, interaction changes recreate the listeners.
 */
class SpecCompare {
	static final DEFAULT_LEGEND_COLOR:Int = 0x000000;

	public static function isSameLayout(first:Null<LayoutSpec>, second:Null<LayoutSpec>):Bool {
		if (first == second) {
			return true;
		}
		if (first == null || second == null) {
			return false;
		}
		return isSameTitle(first.title, second.title) && isSameTitle(first.subTitle, second.subTitle)
			&& isSameLegend(first.legend, second.legend);
	}

	public static function isSameGroupNames(first:Array<String>, second:Array<String>):Bool {
		if (first.length != second.length) {
			return false;
		}
		for (index in 0...first.length) {
			if (first[index] != second[index]) {
				return false;
			}
		}
		return true;
	}

	public static function isSameInteractions(first:Null<Array<InteractionSpec>>, second:Null<Array<InteractionSpec>>):Bool {
		final firstInteractions = first != null ? first : [Tooltip];
		final secondInteractions = second != null ? second : [Tooltip];
		if (firstInteractions.contains(Tooltip) != secondInteractions.contains(Tooltip)
			|| firstInteractions.contains(LegendToggle) != secondInteractions.contains(LegendToggle)) {
			return false;
		}
		final firstZoom = zoomAxesOf(firstInteractions);
		final secondZoom = zoomAxesOf(secondInteractions);
		if ((firstZoom == null) != (secondZoom == null)) {
			return false;
		}
		if (firstZoom == null || secondZoom == null) {
			return true;
		}
		if (firstZoom.length != secondZoom.length) {
			return false;
		}
		for (id in firstZoom) {
			if (!secondZoom.contains(id)) {
				return false;
			}
		}
		return true;
	}

	static function zoomAxesOf(interactions:Array<InteractionSpec>):Null<Array<String>> {
		for (interaction in interactions) {
			switch interaction {
				case Zoom(axes):
					return axes;
				case Tooltip | Brush | LegendToggle:
			}
		}
		return null;
	}

	static function isSameLegend(first:Null<LegendInfo>, second:Null<LegendInfo>):Bool {
		if (first == second) {
			return true;
		}
		if (first == null || second == null) {
			return false;
		}
		if (first.useLegend != second.useLegend) {
			return false;
		}
		if (!isSamePosition(first.position, second.position)) {
			return false;
		}
		if (!isSameLegendTitle(first.title, second.title) || !isSameLegendTitle(first.subTitle, second.subTitle)) {
			return false;
		}
		if (first.nodeFontSize != second.nodeFontSize) {
			return false;
		}
		return isSameNodeStyle(first.nodeStyle, second.nodeStyle) && isSameNodeData(first.data, second.data);
	}

	static function isSameLegendTitle(first:Null<LegendTitle>, second:Null<LegendTitle>):Bool {
		if (first == second) {
			return true;
		}
		if (first == null || second == null) {
			return false;
		}
		return first.text == second.text;
	}

	static function isSameNodeStyle(first:Null<LegendNodeStyling>, second:Null<LegendNodeStyling>):Bool {
		if (first == second) {
			return true;
		}
		final firstColor = first != null && first.symbolColor != null ? first.symbolColor : DEFAULT_LEGEND_COLOR;
		final secondColor = second != null && second.symbolColor != null ? second.symbolColor : DEFAULT_LEGEND_COLOR;
		final firstSymbol = first != null && first.symbol != null ? first.symbol : LegendSymbols.rectangle;
		final secondSymbol = second != null && second.symbol != null ? second.symbol : LegendSymbols.rectangle;
		return firstColor == secondColor && firstSymbol == secondSymbol;
	}

	static function isSameNodeData(first:Null<Array<LegendNodeData>>, second:Null<Array<LegendNodeData>>):Bool {
		if (first == second) {
			return true;
		}
		if (first == null || second == null) {
			return false;
		}
		if (first.length != second.length) {
			return false;
		}
		for (index in 0...first.length) {
			if (first[index].text != second[index].text || !isSameNodeStyle(first[index].style, second[index].style)) {
				return false;
			}
		}
		return true;
	}

	static function isSamePosition(first:Null<LegendPosition>, second:Null<LegendPosition>):Bool {
		if (first == second) {
			return true;
		}
		if (first == null || second == null) {
			return false;
		}
		final firstKey = positionKey(first);
		final secondKey = positionKey(second);
		return firstKey.kind == secondKey.kind && firstKey.x == secondKey.x && firstKey.y == secondKey.y
			&& firstKey.vertical == secondKey.vertical;
	}

	static function positionKey(position:LegendPosition):LegendPositionKey {
		return switch position {
			case left: {kind: LeftSide, x: 0, y: 0, vertical: false};
			case right: {kind: RightSide, x: 0, y: 0, vertical: false};
			case top: {kind: TopSide, x: 0, y: 0, vertical: false};
			case bottom: {kind: BottomSide, x: 0, y: 0, vertical: false};
			case Point(x, y, vertical): {kind: FreePosition, x: x, y: y, vertical: vertical};
		};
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
}

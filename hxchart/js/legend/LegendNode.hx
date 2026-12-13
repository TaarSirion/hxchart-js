package hxchart.js.legend;

import hxchart.core.legend.LegendSymbols;
import hxchart.core.styling.ChartTheme;
import hxchart.js.plot.PlotRect;

/**
 * One legend entry: the group it names, the label drawn next to the symbol, the symbol shape and
 * its palette color. The row box is filled in while the legend draws and is what `Legend.hit`
 * tests.
 */
class LegendNode {
	public final group:String;
	public final label:String;
	public final symbol:LegendSymbols;
	public final color:Int;

	/** Row box in chart CSS pixels; set by `Legend.draw` before the node is hit-tested. */
	public var rect:PlotRect = {x: 0, y: 0, width: 0, height: 0};

	public function new(group:String, label:String, symbol:LegendSymbols, color:Int) {
		this.group = group;
		this.label = label;
		this.symbol = symbol;
		this.color = color;
	}

	/**
	 * Palette color of the node, or `ChartTheme.dimmedColor` while its group is hidden.
	 */
	public function colorFor(isHidden:Bool):Int {
		return isHidden ? ChartTheme.dimmedColor : color;
	}
}

package hxchart.js.plot;

/**
 * The plot area in CSS pixels: the rectangle left between the measured axis gutters, the legend
 * and the title, where trails are drawn. `x` and `y` are the top-left corner relative to the chart
 * container.
 */
typedef PlotRect = {
	var x:Float;
	var y:Float;
	var width:Float;
	var height:Float;
}

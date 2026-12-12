package hxchart.js.render;

/**
 * Draw layers of one chart, stacked from bottom to top: `data`, `axisOverlay`, `layout`, `hover`.
 */
enum abstract Layer(String) {
	var data = "data";
	var axisOverlay = "axisOverlay";
	var layout = "layout";
	var hover = "hover";
}

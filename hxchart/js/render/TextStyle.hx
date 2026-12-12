package hxchart.js.render;

/**
 * Horizontal anchoring of text around its x coordinate.
 */
enum abstract TextAlign(String) {
	var start = "start";
	var middle = "middle";
	var end = "end";
}

/**
 * Vertical anchoring of text around its y coordinate.
 */
enum abstract TextBaseline(String) {
	var top = "top";
	var middle = "middle";
	var bottom = "bottom";
}

/**
 * Typography shared by every renderer and chart decoration, so no renderer hardcodes a font.
 */
class TextStyle {
	/** Font family used for all chart text. */
	public static final FAMILY:String = "sans-serif";

	/** Base font size in CSS pixels, used for axis ticks and plain labels. */
	public static final SIZE:Float = 12;

	/** Font size in CSS pixels of the chart title. */
	public static final TITLE_SIZE:Float = 20;

	/** Font size in CSS pixels of the chart subtitle. */
	public static final SUBTITLE_SIZE:Float = 15;

	/** Font size in CSS pixels of legend entries. */
	public static final LEGEND_SIZE:Float = 15;
}

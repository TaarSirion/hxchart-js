package hxchart.js.colors;

/**
 * CSS color strings for the `0xRRGGBB` colors the renderer API uses.
 */
class Colors {
	static final RED_SHIFT:Int = 16;
	static final GREEN_SHIFT:Int = 8;
	static final BLUE_SHIFT:Int = 0;

	/**
	 * Formats `color` as `#rrggbb`.
	 */
	public static function css(color:Int):String {
		return "#" + hexByte(channel(color, RED_SHIFT)) + hexByte(channel(color, GREEN_SHIFT)) + hexByte(channel(color, BLUE_SHIFT));
	}

	/**
	 * Formats `color` as `rgba(r, g, b, a)` with `alpha` in `0..1`.
	 */
	public static function rgba(color:Int, alpha:Float):String {
		return 'rgba(${channel(color, RED_SHIFT)}, ${channel(color, GREEN_SHIFT)}, ${channel(color, BLUE_SHIFT)}, ${alpha})';
	}

	static function channel(color:Int, shift:Int):Int {
		return (color >> shift) & 0xFF;
	}

	static function hexByte(value:Int):String {
		return StringTools.hex(value, 2).toLowerCase();
	}
}

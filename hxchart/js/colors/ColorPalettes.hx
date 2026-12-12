package hxchart.js.colors;

/**
 * Named gradient palettes, one `0xRRGGBB` color per group. Values and names match the haxeui
 * backend so a spec picks the same colors on both.
 */
enum ColorPaletteEnum {
	normal;
	blue;
	green;
	red;
	grey;
	blueGreen;
	pastellBlueGreen;
	blueRed;
	pastellBlueRed;
	greenRed;
	pastellGreenRed;
}

/**
 * Color sets for groups. `defaultColors` is the palette a chart uses when the spec names none.
 */
class ColorPalettes {
	static final RED_SHIFT:Int = 16;
	static final GREEN_SHIFT:Int = 8;
	static final BLUE_SHIFT:Int = 0;

	static final BLUE:Int = 0x0000FF;
	static final GREEN:Int = 0x008000;
	static final RED:Int = 0xFF0000;
	static final GREY:Int = 0x808080;
	static final ORANGE:Int = 0xFFA500;
	static final PURPLE:Int = 0x800080;
	static final PINK:Int = 0xFFC0CB;
	static final BROWN:Int = 0xA52A2A;
	static final WHITE:Int = 0xFFFFFF;
	static final YELLOW:Int = 0xFFFF00;
	static final BLACK:Int = 0x000000;

	static final LIGHT_BLUE:Int = 0xB9DDF1;
	static final LIGHT_GREEN:Int = 0xB3E0A6;
	static final LIGHT_RED:Int = 0xFFBEB2;
	static final LIGHT_GREY:Int = 0xD5D5D5;
	static final CREAM:Int = 0xFEFFD9;
	static final TEAL:Int = 0x41B7C4;
	static final CORAL:Int = 0xFF6961;

	static final SOFT_BLUE:Int = 0x6699FF;
	static final OLIVE:Int = 0x99991E;
	static final PALE_CYAN:Int = 0xCCFFFF;
	static final LEAF_GREEN:Int = 0x79CC3D;
	static final DARK_BROWN:Int = 0x3F2327;

	public static function blue(count:Int):Array<Int> {
		return gradient(LIGHT_BLUE, BLUE, count);
	}

	public static function green(count:Int):Array<Int> {
		return gradient(LIGHT_GREEN, GREEN, count);
	}

	public static function red(count:Int):Array<Int> {
		return gradient(LIGHT_RED, RED, count);
	}

	public static function grey(count:Int):Array<Int> {
		return gradient(LIGHT_GREY, GREY, count);
	}

	public static function blueGreen(count:Int):Array<Int> {
		return gradient(BLUE, GREEN, count);
	}

	public static function pastellBlueGreen(count:Int):Array<Int> {
		return gradient(CREAM, TEAL, count);
	}

	public static function blueRed(count:Int):Array<Int> {
		return gradient(BLUE, RED, count);
	}

	public static function pastellBlueRed(count:Int):Array<Int> {
		return gradient(CREAM, CORAL, count);
	}

	public static function greenRed(count:Int):Array<Int> {
		return gradient(GREEN, RED, count);
	}

	public static function pastellGreenRed(count:Int):Array<Int> {
		return gradient(TEAL, CORAL, count);
	}

	public static function defaultColors(count:Int):Array<Int> {
		if (count == 1) {
			return [BLACK];
		}
		final palette = [RED, ORANGE, GREEN, SOFT_BLUE, PURPLE, OLIVE, GREY, PINK, BROWN, WHITE, YELLOW, BLUE, PALE_CYAN, LEAF_GREEN, DARK_BROWN, BLACK];
		return [for (index in 0...count) palette[index % palette.length]];
	}

	static function gradient(start:Int, end:Int, count:Int):Array<Int> {
		if (count <= 0) {
			return [];
		}
		if (count == 1) {
			return [start];
		}
		final steps = count - 1;
		return [for (index in 0...count) blend(start, end, index / steps)];
	}

	static function blend(start:Int, end:Int, ratio:Float):Int {
		final red = blendChannel(start, end, RED_SHIFT, ratio);
		final green = blendChannel(start, end, GREEN_SHIFT, ratio);
		final blue = blendChannel(start, end, BLUE_SHIFT, ratio);
		return (red << RED_SHIFT) | (green << GREEN_SHIFT) | blue;
	}

	static function blendChannel(start:Int, end:Int, shift:Int, ratio:Float):Int {
		final from = (start >> shift) & 0xFF;
		final to = (end >> shift) & 0xFF;
		return Math.round(from + (to - from) * ratio);
	}
}

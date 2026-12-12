package hxchart.js.render;

/**
 * The rendering technique a chart is drawn with. It is fixed when the chart is created.
 */
enum abstract RendererKind(String) {
	var svg = "svg";
	var canvas = "canvas";
	var webgl = "webgl";

	/**
	 * Returns the kind named by `name`, or `defaultKind()` when the name is unknown.
	 */
	public static function fromString(name:String):RendererKind {
		return switch name {
			case "canvas": canvas;
			case "webgl": webgl;
			default: defaultKind();
		}
	}

	/**
	 * Returns the renderer used when a chart does not request one.
	 */
	public static function defaultKind():RendererKind {
		return svg;
	}

	public function toString():String {
		return this;
	}
}

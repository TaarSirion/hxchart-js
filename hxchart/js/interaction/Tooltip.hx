package hxchart.js.interaction;

import hxchart.core.styling.ChartTheme;
import hxchart.js.colors.Colors;
import hxchart.js.render.TextStyle;
import js.Browser;
import js.html.Element;
import js.html.Node;

/**
 * The chart's hover panel: one absolutely positioned `<div>` inside the chart container, offset
 * from the pointer and flipped or clamped so it stays inside the container.
 *
 * The panel is `pointer-events: none`, so it never becomes a hover target itself. `show` replaces
 * the content only when a different node is passed and otherwise just moves the panel, so
 * following the pointer costs no DOM rebuild.
 */
class Tooltip {
	static final CURSOR_OFFSET:Float = 4;
	static final PADDING:Float = 10;
	static final LINE_HEIGHT:Float = 1.4;

	final container:Element;
	final panel:Element;
	var shownContent:Null<Node>;

	public function new(container:Element) {
		this.container = container;
		makePositioned(container);
		panel = createPanel();
		container.appendChild(panel);
	}

	/**
	 * Shows `content` at (`x`, `y`) in container pixels, keeping the panel fully visible: it flips
	 * to the other side of the pointer near an edge and clamps to the container when both sides
	 * run out of room.
	 */
	public function show(x:Float, y:Float, content:Node):Void {
		if (shownContent != content) {
			replaceContent(content);
		}
		panel.style.display = "block";
		place(x, y);
	}

	/** Hides the panel without dropping its content. */
	public function hide():Void {
		panel.style.display = "none";
	}

	/** Removes the panel from the chart container. */
	public function destroy():Void {
		panel.remove();
		shownContent = null;
	}

	/**
	 * Default tooltip content: the x and y values and, when `group` carries a name, the group.
	 */
	public static function defaultContent(xValue:String, yValue:String, ?group:String):Node {
		final content = Browser.document.createElement("div");
		appendRow(content, 'X: $xValue');
		appendRow(content, 'Y: $yValue');
		if (group != null && group != "") {
			appendRow(content, 'Group: $group');
		}
		return content;
	}

	static function makePositioned(container:Element):Void {
		if (Browser.window.getComputedStyle(container).position == "static") {
			container.style.position = "relative";
		}
	}

	static function createPanel():Element {
		final panel = Browser.document.createElement("div");
		panel.style.position = "absolute";
		panel.style.display = "none";
		panel.style.pointerEvents = "none";
		panel.style.backgroundColor = Colors.css(ChartTheme.panelBackground);
		panel.style.color = Colors.css(ChartTheme.textColor);
		panel.style.border = '1px solid ${Colors.css(ChartTheme.panelBorder)}';
		panel.style.padding = '${PADDING}px';
		panel.style.fontFamily = TextStyle.FAMILY;
		panel.style.fontSize = '${TextStyle.SIZE}px';
		panel.style.lineHeight = Std.string(LINE_HEIGHT);
		panel.style.whiteSpace = "nowrap";
		return panel;
	}

	function replaceContent(content:Node):Void {
		panel.textContent = "";
		panel.appendChild(content);
		shownContent = content;
	}

	function place(x:Float, y:Float):Void {
		panel.style.left = '${clampPosition(x, panel.offsetWidth, container.clientWidth)}px';
		panel.style.top = '${clampPosition(y, panel.offsetHeight, container.clientHeight)}px';
	}

	static function clampPosition(cursor:Float, size:Int, available:Int):Float {
		final after = cursor + CURSOR_OFFSET;
		final before = cursor - CURSOR_OFFSET - size;
		final preferred = after + size > available ? before : after;
		return Math.max(0, Math.min(preferred, available - size));
	}

	static function appendRow(content:Element, text:String):Void {
		final row = Browser.document.createElement("div");
		row.textContent = text;
		content.appendChild(row);
	}
}

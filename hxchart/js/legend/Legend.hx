package hxchart.js.legend;

import hxchart.core.legend.Legend in CoreLegend;
import hxchart.core.legend.LegendInfo;
import hxchart.core.legend.LegendNodeData;
import hxchart.core.legend.LegendPosition;
import hxchart.core.legend.LegendSymbols;
import hxchart.core.styling.ChartTheme;
import hxchart.core.utils.Point;
import hxchart.js.axis.AxisTools;
import hxchart.js.plot.PlotRect;
import hxchart.js.render.Renderer;
import hxchart.js.render.Shapes;
import hxchart.js.render.TextStyle;
import hxchart.js.render.TextStyle.TextAlign;
import hxchart.js.render.TextStyle.TextBaseline;

private typedef NodeRow = {
	nodes:Array<LegendNode>,
	widths:Array<Float>,
	width:Float,
	height:Float
};

private typedef TitleBlock = {
	width:Float,
	height:Float
};

/**
 * The legend panel of one chart: its nodes, title and position. The chart measures the panel and
 * reserves its space before it computes the plot rect, then draws it into the layout layer. The
 * panel size always comes from the measured content, never from a fixed width, so a long group
 * name widens the panel and shrinks the plot.
 */
class Legend {
	static final DEFAULT_TITLE:String = "Legend";
	static final PANEL_PADDING:Float = 10;
	static final PANEL_BORDER_WIDTH:Float = 1;
	static final SYMBOL_SIZE:Float = 10;
	static final SYMBOL_GAP:Float = 5;
	static final SYMBOL_LINE_WIDTH:Float = 1;
	static final NODE_GAP:Float = 4;
	static final HORIZONTAL_GAP:Float = 16;
	static final TITLE_GAP:Float = 2;
	static final TITLE_BLOCK_GAP:Float = 4;
	static final FALLBACK_COLOR:Int = 0x000000;
	static final FULL_ALPHA:Float = 1;

	public final nodes:Array<LegendNode>;
	public final position:LegendPosition;
	public final title:String;
	public final subTitle:Null<String>;
	public final fontSize:Float;

	/** Group visibility map owned by the chart; read on every draw, never copied. */
	public var hiddenGroups:Map<String, Bool> = new Map();

	public var maxWidth(default, null):Float = Math.POSITIVE_INFINITY;

	public function new(info:LegendInfo, groupNames:Array<String>, palette:Array<Int>) {
		final parsed = new CoreLegend(info);
		title = parsed.title != null ? parsed.title : DEFAULT_TITLE;
		subTitle = parsed.subTitle;
		position = parsed.legendPosition;
		fontSize = info.nodeFontSize != null ? info.nodeFontSize : TextStyle.LEGEND_SIZE;
		nodes = buildNodes(info, groupNames, palette);
	}

	/** Sets the width in CSS pixels a horizontal panel may wrap within; vertical panels ignore it. */
	public function setMaxWidth(value:Float):Void {
		maxWidth = value;
	}

	/**
	 * Panel size in CSS pixels for the chosen position, measured from the title, subtitle and
	 * node labels. A horizontal panel wraps at `maxWidth`.
	 */
	public function measure(renderer:Renderer):{width:Float, height:Float} {
		final titleBlock = measureTitleBlock(renderer);
		if (isHorizontal()) {
			final naturalWidth = Math.max(titleBlock.width, naturalNodesWidth(renderer));
			final width = Math.min(naturalWidth + 2 * PANEL_PADDING, maxWidth);
			final contentWidth = Math.max(0, width - 2 * PANEL_PADDING);
			final rows = horizontalRows(renderer, contentWidth);
			return {width: width, height: 2 * PANEL_PADDING + titleBlock.height + rowsHeight(rows)};
		}
		final contentWidth = Math.max(titleBlock.width, widestNode(renderer));
		final height = 2 * PANEL_PADDING + titleBlock.height + verticalNodesHeight(renderer);
		return {width: contentWidth + 2 * PANEL_PADDING, height: height};
	}

	/**
	 * Draws the panel, the title lines and the nodes into the active layer, in chart CSS pixels.
	 * `area` is the panel box the chart measured; `measure` must run first.
	 */
	public function draw(renderer:Renderer, area:PlotRect):Void {
		drawPanel(renderer, area);
		drawTitles(renderer, area);
		final contentTop = area.y + PANEL_PADDING + measureTitleBlock(renderer).height;
		if (isHorizontal()) {
			drawRowNodes(renderer, area, contentTop);
		} else {
			drawColumnNodes(renderer, area, contentTop);
		}
	}

	/**
	 * Group name of the node whose row box contains `local` in chart CSS pixels, or null outside
	 * every node.
	 */
	public function hit(local:Point):Null<String> {
		for (node in nodes) {
			final rect = node.rect;
			if (local.x >= rect.x && local.x <= rect.x + rect.width && local.y >= rect.y && local.y <= rect.y + rect.height) {
				return node.group;
			}
		}
		return null;
	}

	function isHorizontal():Bool {
		return switch position {
			case top | bottom: true;
			case left | right: false;
			case Point(_, _, vertical): !vertical;
		}
	}

	static function buildNodes(info:LegendInfo, groupNames:Array<String>, palette:Array<Int>):Array<LegendNode> {
		final data = info.data;
		if (data != null && data.length > 0) {
			return [for (entry in data) explicitNode(entry, info)];
		}
		final symbol = defaultSymbol(info);
		final nodes:Array<LegendNode> = [];
		for (index in 0...groupNames.length) {
			final group = groupNames[index];
			final color = index < palette.length ? palette[index] : FALLBACK_COLOR;
			nodes.push(new LegendNode(group, group, symbol, color));
		}
		return nodes;
	}

	static function explicitNode(entry:LegendNodeData, info:LegendInfo):LegendNode {
		final style = entry.style;
		final symbol = style != null && style.symbol != null ? style.symbol : defaultSymbol(info);
		final color = style != null && style.symbolColor != null ? style.symbolColor : defaultColor(info);
		return new LegendNode(entry.text, entry.text, symbol, color);
	}

	static function defaultSymbol(info:LegendInfo):LegendSymbols {
		final nodeStyle = info.nodeStyle;
		return nodeStyle != null && nodeStyle.symbol != null ? nodeStyle.symbol : LegendSymbols.rectangle;
	}

	static function defaultColor(info:LegendInfo):Int {
		final nodeStyle = info.nodeStyle;
		return nodeStyle != null && nodeStyle.symbolColor != null ? nodeStyle.symbolColor : FALLBACK_COLOR;
	}

	function measureTitleBlock(renderer:Renderer):TitleBlock {
		final titleHeight = hasText(title) ? renderer.measureText(title, TextStyle.TITLE_SIZE).height : 0.0;
		final subTitleHeight = hasText(subTitle) ? renderer.measureText(subTitle, TextStyle.SUBTITLE_SIZE).height : 0.0;
		final titleWidth = hasText(title) ? renderer.measureText(title, TextStyle.TITLE_SIZE).width : 0.0;
		final subTitleWidth = hasText(subTitle) ? renderer.measureText(subTitle, TextStyle.SUBTITLE_SIZE).width : 0.0;
		var height = titleHeight + subTitleHeight;
		if (titleHeight > 0 && subTitleHeight > 0) {
			height += TITLE_GAP;
		}
		if (height > 0 && nodes.length > 0) {
			height += TITLE_BLOCK_GAP;
		}
		return {width: Math.max(titleWidth, subTitleWidth), height: height};
	}

	function verticalNodesHeight(renderer:Renderer):Float {
		var height = 0.0;
		for (index in 0...nodes.length) {
			if (index > 0) {
				height += NODE_GAP;
			}
			height += nodeHeight(renderer, nodes[index]);
		}
		return height;
	}

	function naturalNodesWidth(renderer:Renderer):Float {
		var width = 0.0;
		for (index in 0...nodes.length) {
			if (index > 0) {
				width += HORIZONTAL_GAP;
			}
			width += nodeWidth(renderer, nodes[index]);
		}
		return width;
	}

	function widestNode(renderer:Renderer):Float {
		var width = 0.0;
		for (node in nodes) {
			width = Math.max(width, nodeWidth(renderer, node));
		}
		return width;
	}

	function horizontalRows(renderer:Renderer, contentWidth:Float):Array<NodeRow> {
		final rows:Array<NodeRow> = [];
		var rowNodes:Array<LegendNode> = [];
		var rowWidths:Array<Float> = [];
		var rowWidth = 0.0;
		var rowHeight = 0.0;
		for (node in nodes) {
			final width = nodeWidth(renderer, node);
			final height = nodeHeight(renderer, node);
			final needed = rowNodes.length == 0 ? width : rowWidth + HORIZONTAL_GAP + width;
			if (rowNodes.length > 0 && needed > contentWidth) {
				rows.push({nodes: rowNodes, widths: rowWidths, width: rowWidth, height: rowHeight});
				rowNodes = [];
				rowWidths = [];
				rowWidth = 0;
				rowHeight = 0;
			}
			rowWidth = rowNodes.length == 0 ? width : rowWidth + HORIZONTAL_GAP + width;
			rowHeight = Math.max(rowHeight, height);
			rowNodes.push(node);
			rowWidths.push(width);
		}
		if (rowNodes.length > 0) {
			rows.push({nodes: rowNodes, widths: rowWidths, width: rowWidth, height: rowHeight});
		}
		return rows;
	}

	static function rowsHeight(rows:Array<NodeRow>):Float {
		var height = 0.0;
		for (index in 0...rows.length) {
			if (index > 0) {
				height += NODE_GAP;
			}
			height += rows[index].height;
		}
		return height;
	}

	function nodeWidth(renderer:Renderer, node:LegendNode):Float {
		return SYMBOL_SIZE + SYMBOL_GAP + renderer.measureText(node.label, fontSize).width;
	}

	function nodeHeight(renderer:Renderer, node:LegendNode):Float {
		return Math.max(SYMBOL_SIZE, renderer.measureText(node.label, fontSize).height);
	}

	static function drawPanel(renderer:Renderer, area:PlotRect):Void {
		Shapes.rect(renderer, area.x, area.y, area.width, area.height, ChartTheme.panelBackground, FULL_ALPHA);
		final left = AxisTools.crisp(area.x);
		final top = AxisTools.crisp(area.y);
		final right = AxisTools.crisp(area.x + area.width);
		final bottom = AxisTools.crisp(area.y + area.height);
		renderer.beginPath();
		renderer.moveTo(left, top);
		renderer.lineTo(right, top);
		renderer.lineTo(right, bottom);
		renderer.lineTo(left, bottom);
		renderer.closePath();
		renderer.stroke(PANEL_BORDER_WIDTH, ChartTheme.panelBorder, FULL_ALPHA);
	}

	function drawTitles(renderer:Renderer, area:PlotRect):Void {
		final centerX = area.x + area.width / 2;
		var y = area.y + PANEL_PADDING;
		if (hasText(title)) {
			renderer.text(centerX, y, title, TextStyle.TITLE_SIZE, ChartTheme.textColor, TextAlign.middle, TextBaseline.top);
			y += renderer.measureText(title, TextStyle.TITLE_SIZE).height;
			if (hasText(subTitle)) {
				y += TITLE_GAP;
			}
		}
		if (hasText(subTitle)) {
			renderer.text(centerX, y, subTitle, TextStyle.SUBTITLE_SIZE, ChartTheme.textColor, TextAlign.middle, TextBaseline.top);
		}
	}

	function drawRowNodes(renderer:Renderer, area:PlotRect, top:Float):Void {
		final contentWidth = Math.max(0, area.width - 2 * PANEL_PADDING);
		final rows = horizontalRows(renderer, contentWidth);
		var rowTop = top;
		for (row in rows) {
			var x = area.x + (area.width - row.width) / 2;
			for (index in 0...row.nodes.length) {
				final node = row.nodes[index];
				final height = nodeHeight(renderer, node);
				final rect:PlotRect = {x: x, y: rowTop + (row.height - height) / 2, width: row.widths[index], height: height};
				drawNode(renderer, node, rect);
				node.rect = rect;
				x += row.widths[index] + HORIZONTAL_GAP;
			}
			rowTop += row.height + NODE_GAP;
		}
	}

	function drawColumnNodes(renderer:Renderer, area:PlotRect, top:Float):Void {
		var y = top;
		for (node in nodes) {
			final height = nodeHeight(renderer, node);
			final rect:PlotRect = {x: area.x + PANEL_PADDING, y: y, width: nodeWidth(renderer, node), height: height};
			drawNode(renderer, node, rect);
			node.rect = rect;
			y += height + NODE_GAP;
		}
	}

	function drawNode(renderer:Renderer, node:LegendNode, rect:PlotRect):Void {
		final color = node.colorFor(hiddenGroups.exists(node.group));
		final centerY = rect.y + rect.height / 2;
		switch node.symbol {
			case LegendSymbols.point:
				Shapes.point(renderer, rect.x + SYMBOL_SIZE / 2, centerY, SYMBOL_SIZE / 2, color, FULL_ALPHA);
			case LegendSymbols.line:
				Shapes.polyline(renderer, [new Point(rect.x, centerY), new Point(rect.x + SYMBOL_SIZE, centerY)], SYMBOL_LINE_WIDTH, color,
					FULL_ALPHA);
			case LegendSymbols.rectangle:
				Shapes.rect(renderer, rect.x, centerY - SYMBOL_SIZE / 2, SYMBOL_SIZE, SYMBOL_SIZE, color, FULL_ALPHA);
		}
		renderer.text(rect.x + SYMBOL_SIZE + SYMBOL_GAP, centerY, node.label, fontSize, color, TextAlign.start, TextBaseline.middle);
	}

	static function hasText(value:Null<String>):Bool {
		return value != null && value.length > 0;
	}
}

package hxchart.js.plot;

import hxchart.core.coordinates.CoordinateSystem;

/**
 * The chart geometry a trail renderer draws against: the current plot rect in CSS pixels and the
 * core span (axis layout units) that maps onto it. The chart hands out a fresh frame per draw, so
 * a resized plot never leaves a trail with a stale rect.
 */
typedef TrailFrame = {
	var plotRect:PlotRect;
	var coreCoordinateSystem:CoordinateSystem;
}

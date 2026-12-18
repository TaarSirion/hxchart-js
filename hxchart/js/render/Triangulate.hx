package hxchart.js.render;

import hxchart.core.utils.Point;

/**
 * Ear-clipping triangulation for simple polygons, with a fan fast path for convex polygons and no
 * rendering dependencies. Points live in caller coordinates and either winding; outputs use a
 * consistent counter-clockwise winding.
 */
class Triangulate {
	static final CROSS_EPSILON:Float = 1e-9;
	static final POINT_EPSILON:Float = 1e-9;

	/**
	 * Returns the triangles of `points` as a flat list of three vertices per triangle. Consecutive
	 * duplicate points and a repeated closing point are ignored, and the polygon is treated as
	 * closed. Fewer than three distinct points or zero area yields an empty list.
	 */
	public static function triangulate(points:Array<Point>):Array<Point> {
		final cleaned = clean(points);
		if (cleaned.length < 3) {
			return [];
		}
		final area = signedArea(cleaned);
		if (Math.abs(area) <= CROSS_EPSILON) {
			return [];
		}
		final polygon = area > 0 ? cleaned : reversed(cleaned);
		return isConvex(polygon) ? fan(polygon) : earClip(polygon);
	}

	static function clean(points:Array<Point>):Array<Point> {
		final cleaned:Array<Point> = [];
		for (point in points) {
			if (cleaned.length == 0 || !samePoint(cleaned[cleaned.length - 1], point)) {
				cleaned.push(point);
			}
		}
		while (cleaned.length > 1 && samePoint(cleaned[0], cleaned[cleaned.length - 1])) {
			cleaned.pop();
		}
		return removeCollinear(cleaned);
	}

	static function removeCollinear(points:Array<Point>):Array<Point> {
		var index = 0;
		while (points.length > 3 && index < points.length) {
			final previous = points[(index + points.length - 1) % points.length];
			final current = points[index];
			final next = points[(index + 1) % points.length];
			if (Math.abs(cross(previous, current, next)) > CROSS_EPSILON) {
				index++;
				continue;
			}
			final forwardX = current.x - previous.x;
			final forwardY = current.y - previous.y;
			final nextX = next.x - current.x;
			final nextY = next.y - current.y;
			if (forwardX * nextX + forwardY * nextY >= 0) {
				points.remove(current);
				index = 0;
				continue;
			}
			index++;
		}
		return points;
	}

	static function samePoint(first:Point, second:Point):Bool {
		return Math.abs(first.x - second.x) <= POINT_EPSILON && Math.abs(first.y - second.y) <= POINT_EPSILON;
	}

	static function reversed(points:Array<Point>):Array<Point> {
		final result:Array<Point> = [];
		var index = points.length - 1;
		while (index >= 0) {
			result.push(points[index]);
			index--;
		}
		return result;
	}

	static function signedArea(points:Array<Point>):Float {
		var sum = 0.0;
		for (index in 0...points.length) {
			final current = points[index];
			final next = points[(index + 1) % points.length];
			sum += current.x * next.y - next.x * current.y;
		}
		return sum / 2;
	}

	static function isConvex(points:Array<Point>):Bool {
		for (index in 0...points.length) {
			final previous = points[(index + points.length - 1) % points.length];
			final next = points[(index + 1) % points.length];
			if (cross(previous, points[index], next) < -CROSS_EPSILON) {
				return false;
			}
		}
		return true;
	}

	static function fan(points:Array<Point>):Array<Point> {
		final triangles:Array<Point> = [];
		if (points.length < 3) {
			return triangles;
		}
		final first = points[0];
		for (index in 1...(points.length - 1)) {
			triangles.push(first);
			triangles.push(points[index]);
			triangles.push(points[index + 1]);
		}
		return triangles;
	}

	static function earClip(points:Array<Point>):Array<Point> {
		final count = points.length;
		final previous:Array<Int> = [];
		final next:Array<Int> = [];
		final removed:Array<Bool> = [];
		for (index in 0...count) {
			previous.push((index + count - 1) % count);
			next.push((index + 1) % count);
			removed.push(false);
		}
		final ears:Array<Bool> = [];
		for (index in 0...count) {
			ears.push(isEar(points, previous, next, removed, index));
		}
		final triangles:Array<Point> = [];
		var remaining = count;
		var cursor = 0;
		while (remaining > 3) {
			final ear = findEar(ears, removed, next, cursor);
			if (ear < 0) {
				break;
			}
			final before = previous[ear];
			final after = next[ear];
			triangles.push(points[before]);
			triangles.push(points[ear]);
			triangles.push(points[after]);
			removed[ear] = true;
			ears[ear] = false;
			next[before] = after;
			previous[after] = before;
			remaining--;
			ears[before] = isEar(points, previous, next, removed, before);
			ears[after] = isEar(points, previous, next, removed, after);
			cursor = after;
		}
		appendRemainder(points, removed, next, remaining, triangles);
		return triangles;
	}

	static function findEar(ears:Array<Bool>, removed:Array<Bool>, next:Array<Int>, start:Int):Int {
		var index = start;
		for (_ in 0...ears.length) {
			if (!removed[index] && ears[index]) {
				return index;
			}
			index = next[index];
		}
		return -1;
	}

	static function isEar(points:Array<Point>, previous:Array<Int>, next:Array<Int>, removed:Array<Bool>, index:Int):Bool {
		final before = previous[index];
		final after = next[index];
		final first = points[before];
		final middle = points[index];
		final last = points[after];
		if (cross(first, middle, last) <= CROSS_EPSILON) {
			return false;
		}
		final minX = Math.min(first.x, Math.min(middle.x, last.x));
		final maxX = Math.max(first.x, Math.max(middle.x, last.x));
		final minY = Math.min(first.y, Math.min(middle.y, last.y));
		final maxY = Math.max(first.y, Math.max(middle.y, last.y));
		for (candidate in 0...points.length) {
			if (candidate == index || candidate == before || candidate == after || removed[candidate]) {
				continue;
			}
			final point = points[candidate];
			if (point.x < minX || point.x > maxX || point.y < minY || point.y > maxY) {
				continue;
			}
			if (cross(first, middle, point) > CROSS_EPSILON && cross(middle, last, point) > CROSS_EPSILON
				&& cross(last, first, point) > CROSS_EPSILON) {
				return false;
			}
		}
		return true;
	}

	static function appendRemainder(points:Array<Point>, removed:Array<Bool>, next:Array<Int>, remaining:Int,
			triangles:Array<Point>):Void {
		if (remaining < 3) {
			return;
		}
		var first = -1;
		for (index in 0...removed.length) {
			if (!removed[index]) {
				first = index;
				break;
			}
		}
		if (first < 0) {
			return;
		}
		final remainder:Array<Point> = [];
		var index = first;
		for (_ in 0...remaining) {
			remainder.push(points[index]);
			index = next[index];
		}
		for (point in fan(remainder)) {
			triangles.push(point);
		}
	}

	static function cross(first:Point, second:Point, third:Point):Float {
		return (second.x - first.x) * (third.y - first.y) - (second.y - first.y) * (third.x - first.x);
	}
}

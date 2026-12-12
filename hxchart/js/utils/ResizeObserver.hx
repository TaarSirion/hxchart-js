package hxchart.js.utils;

import js.html.Element;

/**
 * Minimal binding for the browser `ResizeObserver`: `callback` runs whenever an observed element's
 * content box changes size. It is constructed with the callback and owns no other state.
 */
@:native("ResizeObserver")
extern class ResizeObserver {
	public function new(callback:() -> Void);

	public function observe(target:Element):Void;

	public function unobserve(target:Element):Void;

	public function disconnect():Void;
}

class_name FrameBudgetHooks
extends RefCounted
## How the budget overlay fits a game. This base works for any 3D project:
## while the overlay is on, it puts GPU marks (GpuMark) in the compositor
## of the current camera, or else of the scene's WorldEnvironment, so the
## budget file's gpu:<from>,<to> rows can split the GPU frame:
##   m_pre_opaque, m_post_opaque, m_post_sky, m_pre_transparent,
##   m_post_transparent (before the scene's own post-transparent effects),
##   m_after_effects (after them); vp_begin / vp_end are the main viewport's.
## A game extends it (project setting frame_budget/hooks_script) to put the
## marks elsewhere or add rows' data. See addons/frame_budget/README.md.

const MARKS := [
	[CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_OPAQUE, "m_pre_opaque"],
	[CompositorEffect.EFFECT_CALLBACK_TYPE_POST_OPAQUE, "m_post_opaque"],
	[CompositorEffect.EFFECT_CALLBACK_TYPE_POST_SKY, "m_post_sky"],
	[CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT, "m_pre_transparent"],
	[CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT, "m_post_transparent"],
]

## The FrameBudget autoload.
var fb: Node
var _comp: Compositor


## The compositor the marks go in (null: no GPU split).
func compositor() -> Compositor:
	var tree := fb.get_tree()
	var cam := fb.get_viewport().get_camera_3d()
	if cam and cam.compositor:
		return cam.compositor
	var scene := tree.current_scene
	if scene == null:
		return null
	for we in scene.find_children("*", "WorldEnvironment", true, false):
		if we.compositor == null:
			we.compositor = Compositor.new() # empty but for the marks: draws nothing
		return we.compositor
	return null


## Puts the marks in (on) or takes them out. Called when the overlay opens
## or closes, and a few times a second while on (it re-adds them after a
## scene or camera change).
func marks(on: bool) -> void:
	var c := compositor() if on else null
	if _comp and (c != _comp or not on):
		var keep: Array[CompositorEffect] = []
		for e in _comp.compositor_effects:
			if not e is GpuMark:
				keep.append(e)
		_comp.compositor_effects = keep
		_comp = null
	if c and c != _comp:
		var effects := c.compositor_effects
		for m in MARKS:
			effects.insert(0, GpuMark.new(m[0], m[1]))
		effects.append(GpuMark.new(CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT, "m_after_effects"))
		c.compositor_effects = effects
		_comp = c


## Extra values for this frame, row name -> ms (for rows with source "hook").
func values() -> Dictionary:
	return {}

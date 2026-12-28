@tool
class_name GpuMark
extends CompositorEffect
## A GPU timestamp at one point of the frame: draws nothing, only
## RenderingDevice.capture_timestamp(mark) when the renderer reaches its
## callback. The Frame Budget add-on puts a set of these in the scene's
## compositor while its overlay is on, to split the GPU frame into passes.

@export var mark := ""


func _init(at: int = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT, n: String = "") -> void:
	effect_callback_type = at as EffectCallbackType
	mark = n


func _render_callback(_type: int, _data: RenderData) -> void:
	RenderingServer.get_rendering_device().capture_timestamp(mark)

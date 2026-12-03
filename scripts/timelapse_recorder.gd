class_name TimelapseRecorder
extends Node

## Captures clean, UI-free 3D frames after each stroke/fill/undo using an offscreen SubViewport.

signal frames_changed(count: int)

@export var capture_size: int = 512 if (OS.has_feature("mobile") or OS.has_feature("android")) else 640
@export var turntable_enabled: bool = true
@export var orbit_step_deg: float = 0.8

var _viewport: SubViewport
var _cam: Camera3D
var _frames: Array[PackedByteArray] = []
var _angle_deg: float = 35.0
var _pitch_deg: float = 22.0
var _capture_busy: bool = false
var _last_capture_ms: int = 0


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "TimelapseViewport"
	_viewport.size = Vector2i(capture_size, capture_size)
	_viewport.own_world_3d = false
	_viewport.transparent_bg = false
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	_cam = Camera3D.new()
	_cam.name = "TimelapseCamera"
	_cam.fov = 45.0
	_cam.near = 0.05
	_cam.far = 100.0
	_viewport.add_child(_cam)


func clear_frames() -> void:
	_frames.clear()
	_angle_deg = 35.0
	frames_changed.emit(0)


func get_frames() -> Array[PackedByteArray]:
	return _frames


func set_frames(frames: Array[PackedByteArray]) -> void:
	_frames = frames.duplicate()
	_angle_deg = 35.0 + float(_frames.size()) * orbit_step_deg
	frames_changed.emit(_frames.size())


func get_frame_count() -> int:
	return _frames.size()


func get_frame_texture(idx: int) -> ImageTexture:
	if idx < 0 or idx >= _frames.size():
		return null
	var img := Image.new()
	if img.load_jpg_from_buffer(_frames[idx]) != OK:
		return null
	return ImageTexture.create_from_image(img)


func capture_stroke_progress(min_interval_ms: int = 180) -> void:
	if _capture_busy:
		return
	var now := Time.get_ticks_msec()
	if now - _last_capture_ms >= min_interval_ms:
		capture_frame()


func capture_frame() -> void:
	if _capture_busy or _viewport == null or _cam == null:
		return
	_capture_busy = true
	_last_capture_ms = Time.get_ticks_msec()
	_position_camera()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var tex := _viewport.get_texture()
	if tex != null:
		var img := tex.get_image()
		if img != null and not img.is_empty():
			var jpg := img.save_jpg_to_buffer(0.86)
			if not jpg.is_empty():
				_frames.append(jpg)
				if turntable_enabled:
					_angle_deg = fmod(_angle_deg + orbit_step_deg, 360.0)
				frames_changed.emit(_frames.size())
	_capture_busy = false


func _position_camera() -> void:
	var yaw := deg_to_rad(_angle_deg)
	var pitch := deg_to_rad(_pitch_deg)
	var dist := 3.1
	var pos := Vector3(
		dist * cos(pitch) * sin(yaw),
		dist * sin(pitch),
		dist * cos(pitch) * cos(yaw)
	)
	_cam.look_at_from_position(pos, Vector3.ZERO, Vector3.UP)

class_name OrbitCamera
extends Node3D

## Smooth 3D orbit, pan, and zoom camera rig with animated view-preset snapping.

signal camera_rotated(cam_basis: Basis)

@export var target: Vector3 = Vector3.ZERO
@export var distance: float = 3.6
@export var min_distance: float = 0.08
@export var max_distance: float = 14.0
@export var orbit_sensitivity: float = 0.0065
@export var pan_sensitivity: float = 0.0022
@export var touch_orbit_sensitivity: float = 0.0028
@export var touch_pan_sensitivity: float = 0.00032

var _yaw: float = 0.65
var _pitch: float = 0.42
var _target_yaw: float = 0.65
var _target_pitch: float = 0.42
var _target_distance: float = 3.6
var _target_center: Vector3 = Vector3.ZERO

@onready var camera: Camera3D = $Camera3D


func _ready() -> void:
	_apply_transform(true)


func is_moving() -> bool:
	return (
		absf(_target_yaw - _yaw) > 1e-4
		or absf(_target_pitch - _pitch) > 1e-4
		or absf(_target_distance - distance) > 1e-4
		or _target_center.distance_squared_to(target) > 1e-7
	)


func _process(delta: float) -> void:
	if not is_moving():
		return
	var t := clampf(delta * 14.0, 0.0, 1.0)
	_yaw = lerp_angle(_yaw, _target_yaw, t)
	_pitch = lerpf(_pitch, _target_pitch, t)
	distance = lerpf(distance, _target_distance, t)
	target = target.lerp(_target_center, t)
	if not is_moving():
		_apply_transform(true)
	else:
		_apply_transform(false)


func _apply_transform(immediate: bool) -> void:
	if immediate:
		_yaw = _target_yaw
		_pitch = _target_pitch
		distance = _target_distance
		target = _target_center

	var rot := Basis.from_euler(Vector3(-_pitch, _yaw, 0.0), EULER_ORDER_YXZ)
	var offset := rot * Vector3(0.0, 0.0, distance)
	global_position = target + offset
	look_at(target, Vector3.UP)
	if camera:
		camera.near = clampf(distance * 0.02, 0.004, 0.05)
		camera_rotated.emit(global_transform.basis)


func orbit_by(delta: Vector2, is_touch: bool = false) -> void:
	var sens := touch_orbit_sensitivity if is_touch else orbit_sensitivity
	_target_yaw -= delta.x * sens
	_target_pitch = clampf(_target_pitch + delta.y * sens, deg_to_rad(-88.0), deg_to_rad(88.0))


func pan_by(delta: Vector2, is_touch: bool = false) -> void:
	var right := global_transform.basis.x
	var up := global_transform.basis.y
	var sens := touch_pan_sensitivity if is_touch else pan_sensitivity
	var factor := distance * sens
	_target_center += (-right * delta.x + up * delta.y) * factor


func zoom_by(factor: float) -> void:
	_target_distance = clampf(_target_distance * factor, min_distance, max_distance)


func zoom_step(delta_amount: float) -> void:
	_target_distance = clampf(_target_distance + delta_amount, min_distance, max_distance)


func reset_view() -> void:
	_target_yaw = 0.65
	_target_pitch = 0.42
	_target_distance = 3.6
	_target_center = Vector3.ZERO


func focus_on(world_pos: Vector3, focus_distance: float = -1.0) -> void:
	_target_center = world_pos
	if focus_distance > 0.0:
		_target_distance = clampf(focus_distance, min_distance, max_distance)


func snap_to_view(view_name: String) -> void:
	_target_center = Vector3.ZERO
	match view_name:
		"front":
			_target_yaw = 0.0
			_target_pitch = 0.0
		"back":
			_target_yaw = PI
			_target_pitch = 0.0
		"right":
			_target_yaw = PI * 0.5
			_target_pitch = 0.0
		"left":
			_target_yaw = -PI * 0.5
			_target_pitch = 0.0
		"top":
			_target_yaw = 0.0
			_target_pitch = deg_to_rad(88.0)
		"bottom":
			_target_yaw = 0.0
			_target_pitch = deg_to_rad(-88.0)
		_:
			reset_view()

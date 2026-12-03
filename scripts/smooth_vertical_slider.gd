class_name SmoothVerticalSlider
extends Control

## Ultra-smooth Procreate-style vertical pill slider with exponential smoothing
## and horizontal precision-drag mode for touch and desktop.

signal value_changed(new_value: float)
signal drag_started
signal drag_ended

@export var min_value: float = 0.0
@export var max_value: float = 1.0
@export var accent_color: Color = Color(0.24, 0.55, 0.98, 1.0):
	set(v):
		accent_color = v
		queue_redraw()
@export var is_opacity_mode: bool = false:
	set(v):
		is_opacity_mode = v
		queue_redraw()

var value: float = 0.5
var target_value: float = 0.5
var is_precision_mode: bool = false

var _is_dragging: bool = false
var _drag_touch_idx: int = -1
var _drag_start_pos: Vector2 = Vector2.ZERO
var _last_drag_pos: Vector2 = Vector2.ZERO
var _hovering: bool = false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_entered.connect(func():
		_hovering = true
		queue_redraw()
	)
	mouse_exited.connect(func():
		_hovering = false
		queue_redraw()
	)


func setup(p_min: float, p_max: float, p_val: float) -> void:
	min_value = p_min
	max_value = p_max
	value = clampf(p_val, min_value, max_value)
	target_value = value
	queue_redraw()


func set_value_no_signal(p_val: float) -> void:
	value = clampf(p_val, min_value, max_value)
	target_value = value
	queue_redraw()


func get_normalized() -> float:
	var span := maxf(max_value - min_value, 1e-6)
	return clampf((value - min_value) / span, 0.0, 1.0)


func _process(delta: float) -> void:
	if absf(target_value - value) > 0.0001:
		var t := 1.0 - exp(-26.0 * delta)
		value = lerpf(value, target_value, t)
		if absf(target_value - value) <= 0.0002:
			value = target_value
		value_changed.emit(value)
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and not _is_dragging:
			_begin_drag(touch.position, touch.index)
			accept_event()
		elif not touch.pressed and _is_dragging and touch.index == _drag_touch_idx:
			_end_drag()
			accept_event()
		return

	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _is_dragging and drag.index == _drag_touch_idx:
			_update_drag(drag.position)
			accept_event()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_drag(mb.position, -1)
			elif _is_dragging and _drag_touch_idx == -1:
				_end_drag()
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_nudge_normalized(0.03)
			accept_event()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_nudge_normalized(-0.03)
			accept_event()
		return

	if event is InputEventMouseMotion and _is_dragging and _drag_touch_idx == -1:
		_update_drag((event as InputEventMouseMotion).position)
		accept_event()


func _begin_drag(pos: Vector2, touch_idx: int) -> void:
	_is_dragging = true
	_drag_touch_idx = touch_idx
	_drag_start_pos = pos
	_last_drag_pos = pos
	is_precision_mode = false
	drag_started.emit()
	queue_redraw()


func _update_drag(pos: Vector2) -> void:
	var dy := _last_drag_pos.y - pos.y
	_last_drag_pos = pos
	var track_h := maxf(size.y - 12.0, 40.0)
	var hx := absf(pos.x - _drag_start_pos.x)
	var sens := 1.0
	if hx > 28.0:
		is_precision_mode = true
		sens = lerpf(1.0, 0.22, clampf((hx - 28.0) / 80.0, 0.0, 1.0))
	else:
		is_precision_mode = false

	var span := max_value - min_value
	target_value = clampf(target_value + (dy / track_h) * sens * span, min_value, max_value)


func _end_drag() -> void:
	_is_dragging = false
	_drag_touch_idx = -1
	is_precision_mode = false
	drag_ended.emit()
	queue_redraw()


func _nudge_normalized(delta_norm: float) -> void:
	var span := max_value - min_value
	target_value = clampf(target_value + delta_norm * span, min_value, max_value)


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 16.0:
		return

	var pad_x := 4.0
	var track_w := w - pad_x * 2.0
	var track_rect := Rect2(pad_x, 2.0, track_w, h - 4.0)
	var radius := track_w * 0.5

	# Outer capsule track
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.08, 0.095, 0.13, 0.92)
	bg_sb.border_width_left = 1
	bg_sb.border_width_top = 1
	bg_sb.border_width_right = 1
	bg_sb.border_width_bottom = 1
	bg_sb.border_color = Color(1, 1, 1, 0.24 if (_is_dragging or _hovering) else 0.12)
	bg_sb.set_corner_radius_all(int(ceil(radius)))
	bg_sb.draw(get_canvas_item(), track_rect)

	var norm := get_normalized()
	var inner_pad := 3.0
	var inner_w := maxf(track_w - inner_pad * 2.0, 4.0)
	var inner_h := maxf(track_rect.size.y - inner_pad * 2.0, 4.0)
	var min_fill_h := inner_w
	var fill_h := lerpf(min_fill_h, inner_h, norm)
	var fill_y := track_rect.position.y + inner_pad + (inner_h - fill_h)
	var fill_rect := Rect2(track_rect.position.x + inner_pad, fill_y, inner_w, fill_h)

	var fill_col := accent_color
	if is_opacity_mode:
		fill_col.a = lerpf(0.22, 0.96, norm)
	else:
		fill_col.a = 0.92 if _is_dragging else 0.84

	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = fill_col
	fill_sb.set_corner_radius_all(int(ceil(inner_w * 0.5)))
	fill_sb.draw(get_canvas_item(), fill_rect)

	# Thumb indicator dot/bar near top of fill
	var knob_center := Vector2(w * 0.5, fill_rect.position.y + inner_w * 0.5)
	if is_opacity_mode:
		draw_circle(knob_center, inner_w * 0.24, Color(0.98, 0.98, 1.0, 0.92))
	else:
		var dot_r := lerpf(2.5, inner_w * 0.34, norm)
		draw_circle(knob_center, dot_r, Color(0.98, 0.99, 1.0, 0.95))

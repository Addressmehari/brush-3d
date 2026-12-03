class_name ViewGizmo
extends SubViewportContainer

## Interactive top-right 3D orientation gizmo synced with the main camera.
## Tapping/clicking any axis handle snaps the main camera to that side;
## dragging anywhere on the gizmo orbits the main camera around its current target.

signal view_selected(view_name: String)
signal orbit_dragged(delta: Vector2, is_touch: bool)

var _subviewport: SubViewport
var _gizmo_camera: Camera3D
var _pivot: Node3D
var _handles: Array[Dictionary] = []
var _is_pressed: bool = false
var _is_dragging: bool = false
var _drag_touch_idx: int = -1
var _press_pos: Vector2 = Vector2.ZERO
var _last_pos: Vector2 = Vector2.ZERO


func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_STOP

	_subviewport = SubViewport.new()
	_subviewport.own_world_3d = true
	_subviewport.transparent_bg = true
	_subviewport.msaa_3d = Viewport.MSAA_DISABLED if OS.has_feature("mobile") else Viewport.MSAA_2X
	_subviewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_subviewport.size = Vector2i(132, 132)
	add_child(_subviewport)

	_gizmo_camera = Camera3D.new()
	_gizmo_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_gizmo_camera.size = 2.8
	_gizmo_camera.position = Vector3(0.0, 0.0, 4.0)
	_gizmo_camera.look_at(Vector3.ZERO, Vector3.UP)
	_subviewport.add_child(_gizmo_camera)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35.0, 35.0, 0.0)
	_subviewport.add_child(light)

	_pivot = Node3D.new()
	_subviewport.add_child(_pivot)

	_build_gizmo_geometry()


func _build_gizmo_geometry() -> void:
	# Center hub
	var hub := MeshInstance3D.new()
	var hub_sphere := SphereMesh.new()
	hub_sphere.radius = 0.14
	hub_sphere.height = 0.28
	hub.mesh = hub_sphere
	var hub_mat := StandardMaterial3D.new()
	hub_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hub_mat.albedo_color = Color(0.85, 0.85, 0.9, 1.0)
	hub.material_override = hub_mat
	_pivot.add_child(hub)

	var specs := [
		{"dir": Vector3.RIGHT,   "color": Color(0.95, 0.28, 0.28), "label": "X",  "view": "right",  "positive": true},
		{"dir": Vector3.LEFT,    "color": Color(0.60, 0.20, 0.22), "label": "-X", "view": "left",   "positive": false},
		{"dir": Vector3.UP,      "color": Color(0.28, 0.88, 0.40), "label": "Y",  "view": "top",    "positive": true},
		{"dir": Vector3.DOWN,    "color": Color(0.18, 0.52, 0.25), "label": "-Y", "view": "bottom", "positive": false},
		{"dir": Vector3.BACK,    "color": Color(0.30, 0.56, 0.98), "label": "Z",  "view": "front",  "positive": true},
		{"dir": Vector3.FORWARD, "color": Color(0.20, 0.34, 0.62), "label": "-Z", "view": "back",   "positive": false},
	]

	for s in specs:
		var dir: Vector3 = s["dir"]
		var col: Color = s["color"]
		var pos: Vector3 = dir * 0.85

		# Axis rod for positive axes
		if s["positive"]:
			var rod := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.045
			cyl.bottom_radius = 0.045
			cyl.height = 0.85
			rod.mesh = cyl
			var rod_mat := StandardMaterial3D.new()
			rod_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			rod_mat.albedo_color = col
			rod.material_override = rod_mat
			rod.position = dir * 0.425
			if absf(dir.dot(Vector3.UP)) > 0.99:
				pass
			elif absf(dir.dot(Vector3.RIGHT)) > 0.99:
				rod.rotation_degrees.z = 90.0
			else:
				rod.rotation_degrees.x = 90.0
			_pivot.add_child(rod)

		# Handle sphere
		var knob := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.22 if s["positive"] else 0.16
		sp.height = sp.radius * 2.0
		knob.mesh = sp
		var kmat := StandardMaterial3D.new()
		kmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		kmat.albedo_color = col
		knob.material_override = kmat
		knob.position = pos
		_pivot.add_child(knob)

		# Crisp billboard label
		var lbl := Label3D.new()
		lbl.text = s["label"]
		lbl.font_size = 38 if s["positive"] else 28
		lbl.outline_size = 6
		lbl.modulate = Color.WHITE
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.position = pos
		_pivot.add_child(lbl)

		_handles.append({
			"local_pos": pos,
			"view": s["view"],
			"node": knob
		})


func sync_camera_basis(cam_basis: Basis) -> void:
	if _pivot:
		_pivot.basis = cam_basis.inverse()
	if _subviewport:
		_subviewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and not _is_pressed:
			_is_pressed = true
			_is_dragging = false
			_drag_touch_idx = touch.index
			_press_pos = touch.position
			_last_pos = touch.position
			accept_event()
		elif not touch.pressed and _is_pressed and touch.index == _drag_touch_idx:
			if not _is_dragging:
				_try_select_handle(_press_pos)
			_is_pressed = false
			_is_dragging = false
			_drag_touch_idx = -1
			accept_event()
		return

	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if _is_pressed and drag.index == _drag_touch_idx:
			var delta := drag.position - _last_pos
			_last_pos = drag.position
			if not _is_dragging and _press_pos.distance_to(drag.position) > 6.0:
				_is_dragging = true
			if _is_dragging:
				orbit_dragged.emit(delta * 1.4, true)
			accept_event()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_is_pressed = true
				_is_dragging = false
				_drag_touch_idx = -1
				_press_pos = mb.position
				_last_pos = mb.position
			elif _is_pressed and _drag_touch_idx == -1:
				if not _is_dragging:
					_try_select_handle(_press_pos)
				_is_pressed = false
				_is_dragging = false
			accept_event()
		return

	if event is InputEventMouseMotion and _is_pressed and _drag_touch_idx == -1:
		var mm := event as InputEventMouseMotion
		var delta := mm.position - _last_pos
		_last_pos = mm.position
		if not _is_dragging and _press_pos.distance_to(mm.position) > 5.0:
			_is_dragging = true
		if _is_dragging:
			orbit_dragged.emit(delta * 1.35, false)
		accept_event()


func _try_select_handle(tap_pos: Vector2) -> void:
	# Scale tap_pos from widget size to subviewport size
	var vp_size := Vector2(_subviewport.size)
	var scaled_pos: Vector2 = tap_pos * (vp_size / size.max(Vector2.ONE))

	var best_view := ""
	var best_z := -INF
	var hit_radius := 24.0

	for h in _handles:
		var world_p: Vector3 = (h["node"] as Node3D).global_position
		var screen_p := _gizmo_camera.unproject_position(world_p)
		if screen_p.distance_to(scaled_pos) <= hit_radius:
			# Prefer the handle closest to the gizmo camera (largest Z)
			if world_p.z > best_z:
				best_z = world_p.z
				best_view = h["view"]

	if not best_view.is_empty():
		view_selected.emit(best_view)

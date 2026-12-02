extends Node3D

## Main controller for the 3D Brushing App prototype (Android & Desktop).

enum ToolMode { PAINT, ORBIT }
enum ActiveTool { BRUSH, ERASER, FILL, PICK }

const PALETTE_COLORS: Array[Color] = [
	Color(0.92, 0.24, 0.24), # Red
	Color(0.96, 0.55, 0.18), # Orange
	Color(0.96, 0.84, 0.22), # Yellow
	Color(0.24, 0.80, 0.42), # Green
	Color(0.18, 0.78, 0.88), # Cyan
	Color(0.24, 0.48, 0.96), # Blue
	Color(0.62, 0.34, 0.92), # Purple
	Color(0.94, 0.38, 0.70), # Pink
	Color(0.96, 0.96, 0.98), # White
	Color(0.16, 0.17, 0.20), # Charcoal
]

@onready var orbit_camera: OrbitCamera = $OrbitCamera
@onready var camera: Camera3D = $OrbitCamera/Camera3D
@onready var model_container: Node3D = $ModelContainer
@onready var paint_canvas: PaintCanvas3D = $PaintCanvas3D
@onready var view_gizmo: ViewGizmo = $UI/GizmoPanel/ViewGizmo
@onready var file_dialog: FileDialog = $UI/FileDialog
@onready var export_dialog: FileDialog = $UI/ExportDialog

@onready var import_btn: Button = $UI/TopBar/TopScroll/HBox/ImportBtn
@onready var sample_btn: Button = $UI/TopBar/TopScroll/HBox/SampleBtn
@onready var mode_btn: Button = $UI/TopBar/TopScroll/HBox/ModeBtn
@onready var reset_view_btn: Button = $UI/TopBar/TopScroll/HBox/ResetViewBtn
@onready var undo_btn: Button = $UI/TopBar/TopScroll/HBox/UndoBtn
@onready var redo_btn: Button = $UI/TopBar/TopScroll/HBox/RedoBtn
@onready var projects_btn: Button = $UI/TopBar/TopScroll/HBox/ProjectsBtn
@onready var parts_btn: Button = $UI/TopBar/TopScroll/HBox/PartsBtn
@onready var export_btn: Button = $UI/TopBar/TopScroll/HBox/ExportBtn
@onready var status_label: Label = $UI/TopBar/TopScroll/HBox/StatusLabel

@onready var zoom_in_btn: Button = $UI/ZoomControls/ZoomInBtn
@onready var zoom_out_btn: Button = $UI/ZoomControls/ZoomOutBtn

@onready var brush_btn: Button = $UI/BottomBar/VBox/ToolScroll/ToolRow/BrushBtn
@onready var eraser_btn: Button = $UI/BottomBar/VBox/ToolScroll/ToolRow/EraserBtn
@onready var fill_btn: Button = $UI/BottomBar/VBox/ToolScroll/ToolRow/FillBtn
@onready var pick_btn: Button = $UI/BottomBar/VBox/ToolScroll/ToolRow/PickBtn
@onready var clear_btn: Button = $UI/BottomBar/VBox/ToolScroll/ToolRow/ClearBtn
@onready var mirror_x_btn: Button = $UI/BottomBar/VBox/ToolScroll/ToolRow/MirrorXBtn
@onready var mirror_y_btn: Button = $UI/BottomBar/VBox/ToolScroll/ToolRow/MirrorYBtn
@onready var mirror_z_btn: Button = $UI/BottomBar/VBox/ToolScroll/ToolRow/MirrorZBtn

@onready var radius_slider: HSlider = $UI/BottomBar/VBox/BrushRow/RadiusSlider
@onready var radius_value_label: Label = $UI/BottomBar/VBox/BrushRow/RadiusValueLabel
@onready var opacity_slider: HSlider = $UI/BottomBar/VBox/BrushDetailRow/OpacitySlider
@onready var opacity_value_label: Label = $UI/BottomBar/VBox/BrushDetailRow/OpacityValueLabel
@onready var hardness_slider: HSlider = $UI/BottomBar/VBox/BrushDetailRow/HardnessSlider
@onready var hardness_value_label: Label = $UI/BottomBar/VBox/BrushDetailRow/HardnessValueLabel
@onready var color_hbox: HBoxContainer = $UI/BottomBar/VBox/ColorScroll/ColorHBox
@onready var custom_color_btn: ColorPickerButton = $UI/BottomBar/VBox/ColorScroll/ColorHBox/CustomColorBtn

@onready var projects_modal: PanelContainer = $UI/ProjectsModal
@onready var close_projects_btn: Button = $UI/ProjectsModal/VBox/Header/CloseProjectsBtn
@onready var project_name_input: LineEdit = $UI/ProjectsModal/VBox/SaveRow/ProjectNameInput
@onready var save_project_btn: Button = $UI/ProjectsModal/VBox/SaveRow/SaveProjectBtn
@onready var project_list: VBoxContainer = $UI/ProjectsModal/VBox/ProjectScroll/ProjectList

@onready var inspector_panel: PanelContainer = $UI/InspectorPanel
@onready var show_all_btn: Button = $UI/InspectorPanel/VBox/Header/ShowAllBtn
@onready var close_parts_btn: Button = $UI/InspectorPanel/VBox/Header/ClosePartsBtn
@onready var parts_list: VBoxContainer = $UI/InspectorPanel/VBox/PartsScroll/PartsList

var _current_model: Node3D = null
var _tool_mode: ToolMode = ToolMode.PAINT
var _active_tool: ActiveTool = ActiveTool.BRUSH
var _sample_kinds := ["sphere", "cube", "torus"]
var _sample_idx := 0

# Input tracking
var _touches: Dictionary = {} # touch_index -> Vector2
var _is_painting := false
var _is_orbiting_touch := false
var _mouse_left_down := false
var _mouse_orbit_from_bg := false
var _mouse_right_down := false
var _mouse_middle_down := false
var _swatch_buttons: Array[Button] = []
var _two_finger_tap_start_ms := 0
var _two_finger_moved := false


func _ready() -> void:
	# Wire camera -> gizmo sync
	orbit_camera.camera_rotated.connect(view_gizmo.sync_camera_basis)
	view_gizmo.view_selected.connect(_on_gizmo_view_selected)
	view_gizmo.sync_camera_basis(camera.global_transform.basis)

	# Wire top bar buttons
	import_btn.pressed.connect(_on_import_pressed)
	sample_btn.pressed.connect(_on_sample_pressed)
	mode_btn.pressed.connect(_on_mode_toggled)
	reset_view_btn.pressed.connect(_on_reset_view_pressed)
	undo_btn.pressed.connect(func(): paint_canvas.undo())
	redo_btn.pressed.connect(func(): paint_canvas.redo())
	projects_btn.pressed.connect(_on_projects_pressed)
	parts_btn.toggled.connect(func(on: bool): inspector_panel.visible = on)
	export_btn.pressed.connect(_on_export_pressed)
	paint_canvas.history_changed.connect(_update_history_buttons)
	paint_canvas.parts_changed.connect(_refresh_parts_inspector)

	show_all_btn.pressed.connect(func(): paint_canvas.show_all_parts())
	close_parts_btn.pressed.connect(func(): parts_btn.button_pressed = false)

	# Wire zoom buttons
	zoom_in_btn.pressed.connect(func(): orbit_camera.zoom_by(0.82))
	zoom_out_btn.pressed.connect(func(): orbit_camera.zoom_by(1.22))

	# Wire tools & symmetry
	brush_btn.pressed.connect(func(): _set_active_tool(ActiveTool.BRUSH))
	eraser_btn.pressed.connect(func(): _set_active_tool(ActiveTool.ERASER))
	fill_btn.pressed.connect(func(): _set_active_tool(ActiveTool.FILL))
	pick_btn.pressed.connect(func(): _set_active_tool(ActiveTool.PICK))
	mirror_x_btn.toggled.connect(func(on: bool): paint_canvas.set_mirror("x", on))
	mirror_y_btn.toggled.connect(func(on: bool): paint_canvas.set_mirror("y", on))
	mirror_z_btn.toggled.connect(func(on: bool): paint_canvas.set_mirror("z", on))

	# Wire brush controls
	radius_slider.value_changed.connect(_on_radius_changed)
	opacity_slider.value_changed.connect(_on_opacity_changed)
	hardness_slider.value_changed.connect(_on_hardness_changed)
	clear_btn.pressed.connect(func(): paint_canvas.clear_paint())
	custom_color_btn.color_changed.connect(_on_custom_color_changed)

	# Wire projects modal
	close_projects_btn.pressed.connect(func(): projects_modal.visible = false)
	save_project_btn.pressed.connect(_on_save_project_pressed)

	# Configure FileDialogs
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	file_dialog.filters = PackedStringArray([
		"*.glb, *.gltf, *.obj, *.fbx ; 3D Models",
		"*.glb ; GLB Binary",
		"*.gltf ; glTF Scene",
		"*.obj ; Wavefront OBJ",
		"*.fbx ; Autodesk FBX"
	])
	file_dialog.file_selected.connect(_on_file_selected)

	export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	export_dialog.access = FileDialog.ACCESS_FILESYSTEM
	export_dialog.use_native_dialog = true
	export_dialog.filters = PackedStringArray(["*.glb ; glTF Binary"])
	export_dialog.file_selected.connect(_on_export_file_selected)

	_build_color_swatches()
	_select_color(PALETTE_COLORS[0], 0)
	_on_radius_changed(radius_slider.value)
	_on_opacity_changed(opacity_slider.value)
	_on_hardness_changed(hardness_slider.value)
	_update_mode_button()
	_update_history_buttons()

	# Load initial sample model so user can paint right away
	_load_sample_model(_sample_kinds[_sample_idx])


func _build_color_swatches() -> void:
	for i in PALETTE_COLORS.size():
		var col := PALETTE_COLORS[i]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(44, 44)
		btn.tooltip_text = "Brush Color"

		var style := StyleBoxFlat.new()
		style.bg_color = col
		style.corner_radius_top_left = 22
		style.corner_radius_top_right = 22
		style.corner_radius_bottom_left = 22
		style.corner_radius_bottom_right = 22
		style.border_width_left = 2
		style.border_width_right = 2
		style.border_width_top = 2
		style.border_width_bottom = 2
		style.border_color = Color(1, 1, 1, 0.35)

		var hover := style.duplicate()
		hover.border_color = Color(1, 1, 1, 0.85)

		btn.add_theme_stylebox_override("normal", style)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_stylebox_override("pressed", hover)
		btn.add_theme_stylebox_override("focus", hover)

		var idx := i
		btn.pressed.connect(func(): _select_color(col, idx))
		color_hbox.add_child(btn)
		color_hbox.move_child(btn, color_hbox.get_child_count() - 2) # keep CustomColorBtn at the end
		_swatch_buttons.append(btn)


func _select_color(col: Color, active_idx: int) -> void:
	paint_canvas.set_brush_color(col)
	custom_color_btn.color = col
	for i in _swatch_buttons.size():
		var style := _swatch_buttons[i].get_theme_stylebox("normal") as StyleBoxFlat
		if style:
			if i == active_idx:
				style.border_width_left = 4
				style.border_width_right = 4
				style.border_width_top = 4
				style.border_width_bottom = 4
				style.border_color = Color.WHITE
			else:
				style.border_width_left = 2
				style.border_width_right = 2
				style.border_width_top = 2
				style.border_width_bottom = 2
				style.border_color = Color(1, 1, 1, 0.35)


func _on_custom_color_changed(col: Color) -> void:
	_select_color(col, -1)


func _on_radius_changed(val: float) -> void:
	paint_canvas.set_brush_radius(val)
	radius_value_label.text = "%.2f" % val


func _on_opacity_changed(val: float) -> void:
	paint_canvas.set_brush_opacity(val)
	opacity_value_label.text = "%d%%" % int(round(val * 100.0))


func _on_hardness_changed(val: float) -> void:
	paint_canvas.set_brush_hardness(val)
	hardness_value_label.text = "%d%%" % int(round(val * 100.0))


func _set_active_tool(tool: ActiveTool) -> void:
	_active_tool = tool
	brush_btn.set_pressed_no_signal(tool == ActiveTool.BRUSH)
	eraser_btn.set_pressed_no_signal(tool == ActiveTool.ERASER)
	fill_btn.set_pressed_no_signal(tool == ActiveTool.FILL)
	pick_btn.set_pressed_no_signal(tool == ActiveTool.PICK)
	paint_canvas.set_eraser(tool == ActiveTool.ERASER)
	if tool != ActiveTool.BRUSH and tool != ActiveTool.ERASER:
		paint_canvas.update_cursor(camera, Vector2.ZERO, false)


func _on_projects_pressed() -> void:
	_refresh_project_list()
	projects_modal.visible = true


func _refresh_project_list() -> void:
	for child in project_list.get_children():
		child.queue_free()
	var names := ProjectStorage.list_projects()
	if names.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No saved projects yet."
		project_list.add_child(empty_lbl)
		return
	for p_name in names:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var lbl := Label.new()
		lbl.text = p_name
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)

		var load_b := Button.new()
		load_b.text = "Load"
		load_b.custom_minimum_size = Vector2(72, 36)
		var name_copy := p_name
		load_b.pressed.connect(func(): _on_load_project(name_copy))
		row.add_child(load_b)

		var del_b := Button.new()
		del_b.text = "Del"
		del_b.custom_minimum_size = Vector2(56, 36)
		del_b.pressed.connect(func():
			ProjectStorage.delete_project(name_copy)
			_refresh_project_list()
		)
		row.add_child(del_b)
		project_list.add_child(row)


func _refresh_parts_inspector() -> void:
	for child in parts_list.get_children():
		child.queue_free()

	var parts := paint_canvas.get_parts()
	if parts.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No parts"
		parts_list.add_child(empty_lbl)
		return

	for p in parts:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		var eye_btn := Button.new()
		eye_btn.custom_minimum_size = Vector2(58, 34)
		var is_vis: bool = p["visible"]
		eye_btn.text = "Show" if is_vis else "Hide"
		eye_btn.modulate = Color(0.55, 1.0, 0.65) if is_vis else Color(0.6, 0.6, 0.65)
		var t_idx: int = p["target_idx"]
		var p_idx: int = p["part_idx"]
		eye_btn.pressed.connect(func(): paint_canvas.set_part_visible(t_idx, p_idx, not is_vis))
		row.add_child(eye_btn)

		var name_lbl := Label.new()
		name_lbl.text = p["name"]
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.modulate = Color.WHITE if is_vis else Color(0.55, 0.55, 0.6)
		row.add_child(name_lbl)

		parts_list.add_child(row)


func _on_save_project_pressed() -> void:
	if _current_model == null:
		return
	paint_canvas.show_all_parts()
	var p_name := project_name_input.text.strip_edges()
	if p_name.is_empty():
		p_name = "Brush3D_%d" % Time.get_unix_time_from_system()
	status_label.text = "Saving project..."
	var res := ProjectStorage.save_project(p_name, _current_model, paint_canvas.get_base_images())
	if not res["ok"]:
		status_label.text = res["error"]
		return
	project_name_input.text = ""
	status_label.text = "Saved: %s" % res["name"]
	_refresh_project_list()


func _on_load_project(p_name: String) -> void:
	status_label.text = "Loading %s..." % p_name
	var res := ProjectStorage.load_project(p_name)
	if not res["ok"]:
		status_label.text = res["error"]
		return
	projects_modal.visible = false
	_set_active_model(res["node"], "Project: %s" % p_name)
	var base_imgs: Array[Image] = res["base_images"]
	if not base_imgs.is_empty():
		paint_canvas.set_base_images(base_imgs)


func _update_history_buttons() -> void:
	undo_btn.disabled = not paint_canvas.can_undo()
	redo_btn.disabled = not paint_canvas.can_redo()


func _on_export_pressed() -> void:
	if _current_model == null:
		return
	export_dialog.current_file = "painted_model.glb"
	export_dialog.popup_centered_ratio(0.8)


func _on_export_file_selected(path: String) -> void:
	if _current_model == null:
		return
	paint_canvas.show_all_parts()
	var out_path := path if path.to_lower().ends_with(".glb") else (path + ".glb")
	status_label.text = "Exporting %s..." % out_path.get_file()

	var export_root := _current_model.duplicate()
	_strip_paint_colliders(export_root)

	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_scene(export_root, state)
	export_root.queue_free()

	if err != OK:
		status_label.text = "Export failed (error %d)" % err
		return

	var write_err := gltf.write_to_filesystem(state, out_path)
	if write_err != OK:
		status_label.text = "Save failed (error %d)" % write_err
		return

	status_label.text = "Saved: %s" % out_path.get_file()


func _strip_paint_colliders(node: Node) -> void:
	for child in node.get_children():
		if child is StaticBody3D and child.name == "PaintCollider":
			node.remove_child(child)
			child.queue_free()
		else:
			_strip_paint_colliders(child)


func _on_mode_toggled() -> void:
	_tool_mode = ToolMode.ORBIT if _tool_mode == ToolMode.PAINT else ToolMode.PAINT
	_update_mode_button()


func _update_mode_button() -> void:
	if _tool_mode == ToolMode.PAINT:
		mode_btn.text = "Mode: Paint"
	else:
		mode_btn.text = "Mode: Orbit"
		paint_canvas.update_cursor(camera, Vector2.ZERO, false)


func _on_reset_view_pressed() -> void:
	orbit_camera.reset_view()


func _on_gizmo_view_selected(view_name: String) -> void:
	orbit_camera.snap_to_view(view_name)


func _on_import_pressed() -> void:
	file_dialog.popup_centered_ratio(0.8)


func _on_sample_pressed() -> void:
	_sample_idx = (_sample_idx + 1) % _sample_kinds.size()
	_load_sample_model(_sample_kinds[_sample_idx])


func _load_sample_model(kind: String) -> void:
	var model := ModelImporter.create_sample_model(kind)
	_set_active_model(model, "Sample: %s" % kind.capitalize())


func _on_file_selected(path: String) -> void:
	status_label.text = "Loading %s..." % path.get_file()
	var res := ModelImporter.import_model(path)
	if not res["ok"]:
		status_label.text = res["error"]
		return
	_set_active_model(res["node"], path.get_file())


func _set_active_model(model: Node3D, display_name: String) -> void:
	if _current_model != null:
		_current_model.queue_free()
		_current_model = null

	_current_model = model
	model_container.add_child(_current_model)
	ModelImporter.prepare_and_normalize_model(_current_model)
	paint_canvas.setup_model(_current_model)
	orbit_camera.reset_view()
	status_label.text = display_name


func _handle_tool_press(screen_pos: Vector2) -> bool:
	match _active_tool:
		ActiveTool.PICK:
			var res := paint_canvas.pick_color_at_screen_pos(camera, screen_pos)
			if res["ok"]:
				_select_color(res["color"], -1)
				_set_active_tool(ActiveTool.BRUSH)
				return true
			return false
		ActiveTool.FILL:
			return paint_canvas.fill_at_screen_pos(camera, screen_pos)
		_:
			return paint_canvas.paint_at_screen_pos(camera, screen_pos, false)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.ctrl_pressed:
			if key_ev.keycode == KEY_Z:
				if key_ev.shift_pressed:
					paint_canvas.redo()
				else:
					paint_canvas.undo()
				return
			elif key_ev.keycode == KEY_Y:
				paint_canvas.redo()
				return

	# Touch input (Android & touchscreens)
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			if _touches.size() == 1:
				if _tool_mode == ToolMode.PAINT:
					var hit := _handle_tool_press(event.position)
					_is_painting = hit and (_active_tool == ActiveTool.BRUSH or _active_tool == ActiveTool.ERASER)
					_is_orbiting_touch = not hit
				else:
					_is_painting = false
					_is_orbiting_touch = true
			elif _touches.size() >= 2:
				# Multi-touch cancels painting and switches to pinch-zoom / orbit
				_is_painting = false
				_is_orbiting_touch = false
				paint_canvas.end_stroke()
				if _touches.size() == 2:
					_two_finger_tap_start_ms = Time.get_ticks_msec()
					_two_finger_moved = false
		else:
			_touches.erase(event.index)
			if _touches.is_empty():
				_is_painting = false
				_is_orbiting_touch = false
				paint_canvas.end_stroke()
				if _two_finger_tap_start_ms > 0 and not _two_finger_moved:
					if (Time.get_ticks_msec() - _two_finger_tap_start_ms) < 320:
						paint_canvas.undo()
				_two_finger_tap_start_ms = 0
				_two_finger_moved = false
		return

	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		var prev_pos: Vector2 = _touches.get(drag.index, drag.position)
		_touches[drag.index] = drag.position

		if _touches.size() >= 2:
			if drag.relative.length() > 4.0:
				_two_finger_moved = true
			# 2-finger pinch zoom & orbit
			var keys := _touches.keys()
			var other_idx: int = keys[0] if keys[1] == drag.index else keys[1]
			var other_pos: Vector2 = _touches[other_idx]

			var prev_dist: float = prev_pos.distance_to(other_pos)
			var curr_dist: float = drag.position.distance_to(other_pos)
			if prev_dist > 5.0 and curr_dist > 5.0:
				orbit_camera.zoom_by(prev_dist / curr_dist)

			orbit_camera.orbit_by(drag.relative * 0.5)
		elif _touches.size() == 1:
			if _is_painting:
				paint_canvas.paint_at_screen_pos(camera, drag.position, true)
			elif _is_orbiting_touch:
				orbit_camera.orbit_by(drag.relative)
		return

	# Mouse input (Desktop)
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_mouse_left_down = event.pressed
				if event.pressed:
					if _tool_mode == ToolMode.PAINT:
						var hit := _handle_tool_press(event.position)
						_mouse_orbit_from_bg = not hit
					else:
						_mouse_orbit_from_bg = true
				else:
					_mouse_orbit_from_bg = false
					paint_canvas.end_stroke()
			MOUSE_BUTTON_RIGHT:
				_mouse_right_down = event.pressed
			MOUSE_BUTTON_MIDDLE:
				_mouse_middle_down = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					orbit_camera.zoom_by(0.88)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					orbit_camera.zoom_by(1.14)
		return

	if event is InputEventMouseMotion:
		if _mouse_right_down or _mouse_middle_down:
			if Input.is_key_pressed(KEY_SHIFT):
				orbit_camera.pan_by(event.relative)
			else:
				orbit_camera.orbit_by(event.relative)
		elif _mouse_left_down:
			if _mouse_orbit_from_bg or _tool_mode == ToolMode.ORBIT:
				orbit_camera.orbit_by(event.relative)
			elif _active_tool == ActiveTool.BRUSH or _active_tool == ActiveTool.ERASER:
				paint_canvas.paint_at_screen_pos(camera, event.position, true)
		else:
			var show_cursor := (_tool_mode == ToolMode.PAINT) and (_active_tool == ActiveTool.BRUSH or _active_tool == ActiveTool.ERASER)
			paint_canvas.update_cursor(camera, event.position, show_cursor)

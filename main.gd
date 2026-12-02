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

@onready var projects_btn: Button = $UI/TopBar/HBox/ProjectsBtn
@onready var more_menu_btn: MenuButton = $UI/TopBar/HBox/MoreMenuBtn
@onready var sym_btn: Button = $UI/TopBar/HBox/SymBtn
@onready var mode_btn: Button = $UI/TopBar/HBox/ModeBtn
@onready var brush_btn: Button = $UI/TopBar/HBox/BrushBtn
@onready var fill_btn: Button = $UI/TopBar/HBox/FillBtn
@onready var eraser_btn: Button = $UI/TopBar/HBox/EraserBtn
@onready var parts_btn: Button = $UI/TopBar/HBox/PartsBtn
@onready var color_dot_btn: Button = $UI/TopBar/HBox/ColorDotBtn

@onready var status_label: Label = $UI/StatusLabel
@onready var show_ui_btn: Button = $UI/ShowUIBtn

@onready var top_bar: PanelContainer = $UI/TopBar
@onready var brush_sidebar: PanelContainer = $UI/BrushSidebar
@onready var gizmo_panel: PanelContainer = $UI/GizmoPanel
@onready var zoom_controls: VBoxContainer = $UI/ZoomControls

@onready var zoom_in_btn: Button = $UI/ZoomControls/ZoomInBtn
@onready var zoom_out_btn: Button = $UI/ZoomControls/ZoomOutBtn

@onready var radius_slider: VSlider = $UI/BrushSidebar/VBox/RadiusSlider
@onready var pick_btn: Button = $UI/BrushSidebar/VBox/PickBtn
@onready var opacity_slider: VSlider = $UI/BrushSidebar/VBox/OpacitySlider
@onready var undo_btn: Button = $UI/BrushSidebar/VBox/UndoBtn
@onready var redo_btn: Button = $UI/BrushSidebar/VBox/RedoBtn

@onready var sym_popover: PanelContainer = $UI/SymPopover
@onready var mirror_x_btn: Button = $UI/SymPopover/SymHBox/MirrorXBtn
@onready var mirror_y_btn: Button = $UI/SymPopover/SymHBox/MirrorYBtn
@onready var mirror_z_btn: Button = $UI/SymPopover/SymHBox/MirrorZBtn

@onready var color_popover: PanelContainer = $UI/ColorPopover
@onready var color_grid: GridContainer = $UI/ColorPopover/VBox/ColorGrid
@onready var custom_color_btn: ColorPickerButton = $UI/ColorPopover/VBox/CustomColorBtn
@onready var hardness_slider: HSlider = $UI/ColorPopover/VBox/HardnessRow/HardnessSlider
@onready var hardness_value_label: Label = $UI/ColorPopover/VBox/HardnessRow/HardnessValueLabel

@onready var projects_home: PanelContainer = $UI/ProjectsHome
@onready var home_import_btn: Button = $UI/ProjectsHome/Margin/VBox/CreateScroll/CreateRow/HomeImportBtn
@onready var home_sphere_btn: Button = $UI/ProjectsHome/Margin/VBox/CreateScroll/CreateRow/HomeSphereBtn
@onready var home_cube_btn: Button = $UI/ProjectsHome/Margin/VBox/CreateScroll/CreateRow/HomeCubeBtn
@onready var home_torus_btn: Button = $UI/ProjectsHome/Margin/VBox/CreateScroll/CreateRow/HomeTorusBtn
@onready var projects_grid: GridContainer = $UI/ProjectsHome/Margin/VBox/HomeScroll/ProjectsGrid

@onready var resolution_modal: PanelContainer = $UI/ResolutionModal
@onready var res_128_btn: Button = $UI/ResolutionModal/VBox/Res128Btn
@onready var res_256_btn: Button = $UI/ResolutionModal/VBox/Res256Btn
@onready var res_512_btn: Button = $UI/ResolutionModal/VBox/Res512Btn
@onready var res_1024_btn: Button = $UI/ResolutionModal/VBox/Res1024Btn
@onready var cancel_res_btn: Button = $UI/ResolutionModal/VBox/CancelResBtn

@onready var inspector_panel: PanelContainer = $UI/InspectorPanel
@onready var show_all_btn: Button = $UI/InspectorPanel/VBox/Header/ShowAllBtn
@onready var close_parts_btn: Button = $UI/InspectorPanel/VBox/Header/ClosePartsBtn
@onready var parts_list: VBoxContainer = $UI/InspectorPanel/VBox/PartsScroll/PartsList

var _current_model: Node3D = null
var _active_project_id: String = ""
var _active_project_name: String = ""
var _active_tex_size: int = 512
var _pending_import_path: String = ""
var _pending_sample_kind: String = ""
var _project_dirty: bool = false
var _auto_save_timer: Timer
var _tool_mode: ToolMode = ToolMode.PAINT
var _active_tool: ActiveTool = ActiveTool.BRUSH
var _sample_kinds := ["sphere", "cube", "torus"]
var _sample_idx := 0

# Input tracking
var _touches: Dictionary = {} # touch_index -> Vector2
var _touch_start_pos: Dictionary = {} # touch_index -> Vector2
var _is_painting := false
var _is_orbiting_touch := false
var _mouse_left_down := false
var _mouse_orbit_from_bg := false
var _mouse_right_down := false
var _mouse_middle_down := false
var _swatch_buttons: Array[Button] = []
var _first_touch_ms := 0
var _gesture_start_ms := 0
var _gesture_max_fingers := 0
var _gesture_max_move := 0.0
var _prev_two_mid := Vector2.ZERO
var _prev_two_dist := 0.0
var _three_swipe_triggered := false
var _had_multi_touch := false
var _pending_tool_press := false
var _pending_touch_pos := Vector2.ZERO
var _long_press_timer: Timer
var _long_press_pos := Vector2.ZERO
var _confirm_dialog: ConfirmationDialog
var _confirm_callback: Callable
var _is_ui_hidden: bool = false


func _ready() -> void:
	# Scale UI cleanly for high-DPI mobile screens without overflowing narrow portrait widths
	if OS.has_feature("mobile") or OS.has_feature("android"):
		var win_size := get_window().size
		var short_side := minf(float(win_size.x), float(win_size.y))
		var scale_f := clampf(short_side / 580.0, 1.25, 1.80) if short_side > 0.0 else 1.65
		get_window().content_scale_factor = scale_f

	# Wire camera -> gizmo sync
	orbit_camera.camera_rotated.connect(view_gizmo.sync_camera_basis)
	view_gizmo.view_selected.connect(_on_gizmo_view_selected)
	view_gizmo.sync_camera_basis(camera.global_transform.basis)

	# Wire top bar & popovers
	projects_btn.pressed.connect(_on_projects_pressed)
	sym_btn.toggled.connect(func(on: bool):
		sym_popover.visible = on
		if on:
			color_dot_btn.button_pressed = false
	)
	mode_btn.toggled.connect(func(on: bool):
		_tool_mode = ToolMode.ORBIT if on else ToolMode.PAINT
		_update_mode_button()
	)
	undo_btn.pressed.connect(func(): paint_canvas.undo())
	redo_btn.pressed.connect(func(): paint_canvas.redo())
	parts_btn.toggled.connect(func(on: bool):
		if on:
			color_dot_btn.button_pressed = false
			sym_btn.button_pressed = false
		_toggle_inspector_animated(on)
	)
	color_dot_btn.toggled.connect(func(on: bool):
		color_popover.visible = on
		if on:
			sym_btn.button_pressed = false
			parts_btn.button_pressed = false
	)
	show_ui_btn.pressed.connect(func(): _on_focus_toggled(false))

	var more_popup := more_menu_btn.get_popup()
	more_popup.add_item("Import 3D Model", 0)
	more_popup.add_item("Switch Sample Model", 1)
	more_popup.add_item("Export GLB", 2)
	more_popup.add_item("Reset Camera View", 3)
	more_popup.add_separator()
	more_popup.add_item("Clear All Paint", 4)
	more_popup.add_item("Hide UI (Full Screen)", 5)
	more_popup.id_pressed.connect(_on_more_menu_selected)
	paint_canvas.history_changed.connect(_on_history_changed)
	paint_canvas.parts_changed.connect(_refresh_parts_inspector)
	get_viewport().size_changed.connect(_update_responsive_layout)

	_auto_save_timer = Timer.new()
	_auto_save_timer.wait_time = 4.0 if (OS.has_feature("mobile") or OS.has_feature("android")) else 2.5
	_auto_save_timer.one_shot = true
	_auto_save_timer.timeout.connect(_on_auto_save_timeout)
	add_child(_auto_save_timer)

	_long_press_timer = Timer.new()
	_long_press_timer.wait_time = 0.45
	_long_press_timer.one_shot = true
	_long_press_timer.timeout.connect(_on_long_press_timeout)
	add_child(_long_press_timer)

	_confirm_dialog = ConfirmationDialog.new()
	_confirm_dialog.confirmed.connect(func():
		if _confirm_callback.is_valid():
			_confirm_callback.call()
			_confirm_callback = Callable()
	)
	$UI.add_child(_confirm_dialog)

	# Wire ProjectsHome & ResolutionModal buttons
	res_128_btn.pressed.connect(func(): _on_resolution_chosen(128))
	res_256_btn.pressed.connect(func(): _on_resolution_chosen(256))
	res_512_btn.pressed.connect(func(): _on_resolution_chosen(512))
	res_1024_btn.pressed.connect(func(): _on_resolution_chosen(1024))
	cancel_res_btn.pressed.connect(func():
		resolution_modal.visible = false
		_pending_import_path = ""
		_pending_sample_kind = ""
	)
	_style_mirror_axis_btn(res_512_btn, Color(0.24, 0.55, 0.98))
	var rec_sb := res_512_btn.get_theme_stylebox("pressed") as StyleBoxFlat
	if rec_sb:
		res_512_btn.add_theme_stylebox_override("normal", rec_sb)

	home_import_btn.pressed.connect(_on_import_pressed)
	home_import_btn.modulate = Color(0.75, 0.88, 1.0)
	home_sphere_btn.pressed.connect(func(): _create_new_sample_project("sphere"))
	home_cube_btn.pressed.connect(func(): _create_new_sample_project("cube"))
	home_torus_btn.pressed.connect(func(): _create_new_sample_project("torus"))

	show_all_btn.pressed.connect(func(): paint_canvas.show_all_parts())
	close_parts_btn.pressed.connect(func(): parts_btn.button_pressed = false)

	_apply_procreate_theme()
	_update_responsive_layout()

	# Wire zoom buttons
	zoom_in_btn.pressed.connect(func(): orbit_camera.zoom_by(0.82))
	zoom_out_btn.pressed.connect(func(): orbit_camera.zoom_by(1.22))

	# Wire tools & symmetry
	brush_btn.pressed.connect(func(): _set_active_tool(ActiveTool.BRUSH))
	eraser_btn.pressed.connect(func(): _set_active_tool(ActiveTool.ERASER))
	fill_btn.pressed.connect(func(): _set_active_tool(ActiveTool.FILL))
	pick_btn.pressed.connect(func(): _set_active_tool(ActiveTool.PICK))
	mirror_x_btn.toggled.connect(func(on: bool): _on_mirror_toggled("x", on))
	mirror_y_btn.toggled.connect(func(on: bool): _on_mirror_toggled("y", on))
	mirror_z_btn.toggled.connect(func(on: bool): _on_mirror_toggled("z", on))

	# Wire brush controls
	radius_slider.value_changed.connect(_on_radius_changed)
	opacity_slider.value_changed.connect(_on_opacity_changed)
	hardness_slider.value_changed.connect(_on_hardness_changed)
	custom_color_btn.color_changed.connect(_on_custom_color_changed)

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

	# Start on the dedicated Projects Home Page
	_show_projects_home()


func _build_color_swatches() -> void:
	for i in PALETTE_COLORS.size():
		var col := PALETTE_COLORS[i]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(36, 36)
		btn.tooltip_text = "Brush Color"

		var style := StyleBoxFlat.new()
		style.bg_color = col
		style.corner_radius_top_left = 18
		style.corner_radius_top_right = 18
		style.corner_radius_bottom_left = 18
		style.corner_radius_bottom_right = 18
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
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

		var idx := i
		btn.pressed.connect(func():
			_select_color(col, idx)
			color_dot_btn.button_pressed = false
		)
		color_grid.add_child(btn)
		_swatch_buttons.append(btn)


func _select_color(col: Color, active_idx: int) -> void:
	paint_canvas.set_brush_color(col)
	custom_color_btn.color = col

	var dot_sb := StyleBoxFlat.new()
	dot_sb.bg_color = col
	dot_sb.corner_radius_top_left = 19
	dot_sb.corner_radius_top_right = 19
	dot_sb.corner_radius_bottom_left = 19
	dot_sb.corner_radius_bottom_right = 19
	dot_sb.border_width_left = 2
	dot_sb.border_width_right = 2
	dot_sb.border_width_top = 2
	dot_sb.border_width_bottom = 2
	dot_sb.border_color = Color(1, 1, 1, 0.7)
	color_dot_btn.add_theme_stylebox_override("normal", dot_sb)
	color_dot_btn.add_theme_stylebox_override("hover", dot_sb)
	color_dot_btn.add_theme_stylebox_override("pressed", dot_sb)
	color_dot_btn.add_theme_stylebox_override("hover_pressed", dot_sb)
	color_dot_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	for i in _swatch_buttons.size():
		var style := _swatch_buttons[i].get_theme_stylebox("normal") as StyleBoxFlat
		if style:
			if i == active_idx:
				style.border_width_left = 3
				style.border_width_right = 3
				style.border_width_top = 3
				style.border_width_bottom = 3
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
	if status_label and not _active_project_name.is_empty():
		status_label.text = "Brush Size: %.2f" % val


func _on_opacity_changed(val: float) -> void:
	paint_canvas.set_brush_opacity(val)
	if status_label and not _active_project_name.is_empty():
		status_label.text = "Opacity: %d%%" % int(round(val * 100.0))


func _on_hardness_changed(val: float) -> void:
	paint_canvas.set_brush_hardness(val)
	hardness_value_label.text = "%d%%" % int(round(val * 100.0))


func _on_more_menu_selected(id: int) -> void:
	match id:
		0: _on_import_pressed()
		1: _on_sample_pressed()
		2: _on_export_pressed()
		3: _on_reset_view_pressed()
		4:
			_confirm_action(
				"Clear All Paint?",
				"Reset all painted strokes on this model back to its base?",
				"Clear",
				func(): paint_canvas.clear_paint()
			)
		5: _on_focus_toggled(true)


func _on_focus_toggled(hide_ui: bool) -> void:
	_is_ui_hidden = hide_ui
	top_bar.visible = not hide_ui
	brush_sidebar.visible = not hide_ui
	gizmo_panel.visible = not hide_ui
	zoom_controls.visible = not hide_ui
	status_label.visible = not hide_ui
	if hide_ui:
		inspector_panel.visible = false
		sym_popover.visible = false
		color_popover.visible = false
	else:
		inspector_panel.visible = parts_btn.button_pressed
	show_ui_btn.visible = hide_ui


func _update_responsive_layout() -> void:
	var vp_size := get_viewport().get_visible_rect().size
	var is_compact := vp_size.x < 680.0

	var gizmo_size := 94.0 if is_compact else 112.0
	view_gizmo.custom_minimum_size = Vector2(gizmo_size, gizmo_size)
	gizmo_panel.offset_left = -(gizmo_size + 12.0)
	gizmo_panel.offset_right = -8.0
	gizmo_panel.offset_top = 64.0
	gizmo_panel.offset_bottom = 64.0 + gizmo_size + 4.0

	zoom_controls.offset_top = gizmo_panel.offset_bottom + 8.0
	zoom_controls.offset_bottom = zoom_controls.offset_top + 84.0

	sym_popover.offset_top = 64.0
	sym_popover.offset_bottom = 112.0
	color_popover.offset_top = 64.0
	color_popover.offset_bottom = 232.0

	inspector_panel.offset_left = -minf(256.0, vp_size.x - 16.0)
	inspector_panel.offset_right = -8.0
	inspector_panel.offset_top = 64.0
	inspector_panel.offset_bottom = minf(340.0, vp_size.y * 0.45)

	if projects_grid:
		if vp_size.x < 620.0:
			projects_grid.columns = 2
		elif vp_size.x < 980.0:
			projects_grid.columns = 3
		else:
			projects_grid.columns = 4


func _apply_procreate_theme() -> void:
	var ui_root := $UI
	var normal_sb := StyleBoxFlat.new()
	normal_sb.bg_color = Color(0.15, 0.17, 0.22, 0.92)
	normal_sb.corner_radius_top_left = 10
	normal_sb.corner_radius_top_right = 10
	normal_sb.corner_radius_bottom_left = 10
	normal_sb.corner_radius_bottom_right = 10
	normal_sb.content_margin_left = 8.0
	normal_sb.content_margin_right = 8.0
	normal_sb.content_margin_top = 4.0
	normal_sb.content_margin_bottom = 4.0

	var hover_sb := normal_sb.duplicate()
	hover_sb.bg_color = Color(0.22, 0.25, 0.32, 0.96)

	var pressed_sb := normal_sb.duplicate()
	pressed_sb.bg_color = Color(0.24, 0.55, 0.98, 1.0)

	var disabled_sb := normal_sb.duplicate()
	disabled_sb.bg_color = Color(0.11, 0.12, 0.16, 0.55)

	var theme := Theme.new()
	theme.set_stylebox("normal", "Button", normal_sb)
	theme.set_stylebox("hover", "Button", hover_sb)
	theme.set_stylebox("pressed", "Button", pressed_sb)
	theme.set_stylebox("hover_pressed", "Button", pressed_sb)
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_stylebox("disabled", "Button", disabled_sb)
	theme.set_color("font_color", "Button", Color(0.94, 0.95, 0.98))
	theme.set_color("font_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_disabled_color", "Button", Color(0.5, 0.52, 0.58))

	var home_sb := StyleBoxFlat.new()
	home_sb.bg_color = Color(0.055, 0.062, 0.085, 1.0)
	projects_home.add_theme_stylebox_override("panel", home_sb)

	# Procreate-style thick rounded sliders & circular grabbers
	var h_track := StyleBoxFlat.new()
	h_track.bg_color = Color(0.16, 0.18, 0.24, 0.95)
	h_track.corner_radius_top_left = 5
	h_track.corner_radius_top_right = 5
	h_track.corner_radius_bottom_left = 5
	h_track.corner_radius_bottom_right = 5
	h_track.content_margin_top = 4.0
	h_track.content_margin_bottom = 4.0

	var h_fill := h_track.duplicate()
	h_fill.bg_color = Color(0.24, 0.55, 0.98, 1.0)

	var h_fill_hi := h_track.duplicate()
	h_fill_hi.bg_color = Color(0.38, 0.66, 1.0, 1.0)

	var v_track := StyleBoxFlat.new()
	v_track.bg_color = Color(0.16, 0.17, 0.21, 0.95)
	v_track.corner_radius_top_left = 11
	v_track.corner_radius_top_right = 11
	v_track.corner_radius_bottom_left = 11
	v_track.corner_radius_bottom_right = 11
	v_track.content_margin_left = 10.0
	v_track.content_margin_right = 10.0

	var v_fill := v_track.duplicate()
	v_fill.bg_color = Color(0.32, 0.35, 0.42, 0.95)

	var v_fill_hi := v_track.duplicate()
	v_fill_hi.bg_color = Color(0.24, 0.55, 0.98, 1.0)

	var grabber_tex := _create_circle_texture(9, Color(0.96, 0.97, 1.0), Color(0.12, 0.14, 0.18, 0.6))
	var grabber_hi_tex := _create_circle_texture(11, Color.WHITE, Color(0.24, 0.55, 0.98, 0.9))
	var pill_tex := _create_pill_texture(24, 12, Color(0.84, 0.86, 0.90), Color(0.1, 0.11, 0.14, 0.55))
	var pill_hi_tex := _create_pill_texture(26, 13, Color.WHITE, Color(0.24, 0.55, 0.98, 0.85))

	theme.set_icon("grabber", "HSlider", grabber_tex)
	theme.set_icon("grabber_highlight", "HSlider", grabber_hi_tex)
	theme.set_icon("grabber", "VSlider", pill_tex)
	theme.set_icon("grabber_highlight", "VSlider", pill_hi_tex)

	theme.set_stylebox("slider", "HSlider", h_track)
	theme.set_stylebox("grabber_area", "HSlider", h_fill)
	theme.set_stylebox("grabber_area_highlight", "HSlider", h_fill_hi)

	theme.set_stylebox("slider", "VSlider", v_track)
	theme.set_stylebox("grabber_area", "VSlider", v_fill)
	theme.set_stylebox("grabber_area_highlight", "VSlider", v_fill_hi)

	for child in ui_root.get_children():
		if child is Control and not (child is FileDialog):
			(child as Control).theme = theme

	_style_mirror_axis_btn(mirror_x_btn, Color(0.90, 0.27, 0.27))
	_style_mirror_axis_btn(mirror_y_btn, Color(0.24, 0.78, 0.38))
	_style_mirror_axis_btn(mirror_z_btn, Color(0.24, 0.55, 0.98))


func _style_mirror_axis_btn(btn: Button, active_col: Color) -> void:
	var on_sb := StyleBoxFlat.new()
	on_sb.bg_color = active_col
	on_sb.corner_radius_top_left = 9
	on_sb.corner_radius_top_right = 9
	on_sb.corner_radius_bottom_left = 9
	on_sb.corner_radius_bottom_right = 9

	var on_hover_sb := on_sb.duplicate()
	on_hover_sb.bg_color = active_col.lightened(0.12)

	btn.add_theme_stylebox_override("pressed", on_sb)
	btn.add_theme_stylebox_override("hover_pressed", on_hover_sb)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _on_mirror_toggled(axis: String, on: bool) -> void:
	paint_canvas.set_mirror(axis, on)
	var active: Array[String] = []
	if paint_canvas.mirror_x: active.append("X")
	if paint_canvas.mirror_y: active.append("Y")
	if paint_canvas.mirror_z: active.append("Z")
	if not _active_project_name.is_empty():
		var sym_text := ("Mirror: " + ", ".join(active)) if not active.is_empty() else "Mirror: Off"
		status_label.text = "%s • %s" % [_active_project_name, sym_text]


static func _create_circle_texture(radius: int, fill: Color, border_col: Color) -> ImageTexture:
	var size := radius * 2 + 4
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center := Vector2(size * 0.5, size * 0.5)
	var r_outer := float(radius) + 1.0
	var r_inner := float(radius) - 1.2
	for y in range(size):
		for x in range(size):
			var d := Vector2(float(x) + 0.5, float(y) + 0.5).distance_to(center)
			if d <= r_inner:
				img.set_pixel(x, y, fill)
			elif d <= r_outer:
				var t := clampf((r_outer - d) / (r_outer - r_inner), 0.0, 1.0)
				var col := border_col.lerp(fill, t)
				col.a = clampf(t * 1.4, 0.0, 1.0)
				img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


static func _create_pill_texture(w: int, h: int, fill: Color, border_col: Color) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var r := float(h) * 0.5
	var c_left := Vector2(r, r)
	var c_right := Vector2(float(w) - r, r)
	for y in range(h):
		for x in range(w):
			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			var cx := clampf(p.x, c_left.x, c_right.x)
			var d := p.distance_to(Vector2(cx, r))
			if d <= r - 1.2:
				img.set_pixel(x, y, fill)
			elif d <= r:
				var t := clampf((r - d) / 1.2, 0.0, 1.0)
				var col := border_col.lerp(fill, t)
				col.a = clampf(t * 1.4, 0.0, 1.0)
				img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


func _toggle_inspector_animated(on: bool) -> void:
	if on:
		var target_x := inspector_panel.offset_left
		inspector_panel.modulate.a = 0.0
		inspector_panel.visible = true
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_CUBIC)
		tw.set_ease(Tween.EASE_OUT)
		tw.tween_property(inspector_panel, "modulate:a", 1.0, 0.2)
		inspector_panel.offset_left = target_x - 16.0
		tw.parallel().tween_property(inspector_panel, "offset_left", target_x, 0.2)
	else:
		if not inspector_panel.visible:
			return
		var tw := create_tween()
		tw.set_trans(Tween.TRANS_CUBIC)
		tw.set_ease(Tween.EASE_IN)
		tw.tween_property(inspector_panel, "modulate:a", 0.0, 0.14)
		tw.tween_callback(func(): inspector_panel.visible = false)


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
	_auto_save_timer.stop()
	paint_canvas.show_all_parts()
	if _project_dirty and _current_model != null:
		_perform_auto_save()
	_show_projects_home()


func _fade_in_control(ctrl: Control, duration: float = 0.18) -> void:
	ctrl.modulate.a = 0.0
	ctrl.visible = true
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_CUBIC)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(ctrl, "modulate:a", 1.0, duration)


func _show_projects_home() -> void:
	top_bar.visible = false
	brush_sidebar.visible = false
	gizmo_panel.visible = false
	zoom_controls.visible = false
	inspector_panel.visible = false
	sym_popover.visible = false
	color_popover.visible = false
	status_label.visible = false
	show_ui_btn.visible = false
	_refresh_project_grid()
	_fade_in_control(projects_home, 0.2)


func _show_editor_ui() -> void:
	projects_home.visible = false
	_is_ui_hidden = false
	_fade_in_control(top_bar, 0.18)
	_fade_in_control(brush_sidebar, 0.18)
	_fade_in_control(gizmo_panel, 0.18)
	zoom_controls.visible = true
	status_label.visible = true
	inspector_panel.visible = parts_btn.button_pressed
	sym_popover.visible = false
	color_popover.visible = false
	sym_btn.set_pressed_no_signal(false)
	color_dot_btn.set_pressed_no_signal(false)
	show_ui_btn.visible = false


func _refresh_project_grid() -> void:
	for child in projects_grid.get_children():
		child.queue_free()

	var projects := ProjectStorage.list_projects()
	if projects.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No projects yet. Tap + Sphere, + Cube, + Torus, or + Import 3D above!"
		projects_grid.add_child(empty_lbl)
		return

	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = Color(0.11, 0.125, 0.165, 1.0)
	card_sb.border_width_left = 1
	card_sb.border_width_top = 1
	card_sb.border_width_right = 1
	card_sb.border_width_bottom = 1
	card_sb.border_color = Color(1, 1, 1, 0.12)
	card_sb.corner_radius_top_left = 14
	card_sb.corner_radius_top_right = 14
	card_sb.corner_radius_bottom_left = 14
	card_sb.corner_radius_bottom_right = 14
	card_sb.content_margin_left = 10.0
	card_sb.content_margin_right = 10.0
	card_sb.content_margin_top = 10.0
	card_sb.content_margin_bottom = 10.0

	var thumb_bg_sb := StyleBoxFlat.new()
	thumb_bg_sb.bg_color = Color(0.06, 0.07, 0.095, 1.0)
	thumb_bg_sb.corner_radius_top_left = 10
	thumb_bg_sb.corner_radius_top_right = 10
	thumb_bg_sb.corner_radius_bottom_left = 10
	thumb_bg_sb.corner_radius_bottom_right = 10

	var accent_sb := StyleBoxFlat.new()
	accent_sb.bg_color = Color(0.24, 0.55, 0.98, 1.0)
	accent_sb.corner_radius_top_left = 10
	accent_sb.corner_radius_top_right = 10
	accent_sb.corner_radius_bottom_left = 10
	accent_sb.corner_radius_bottom_right = 10

	var now_sec := int(Time.get_unix_time_from_system())

	for proj in projects:
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(180, 236)
		card.add_theme_stylebox_override("panel", card_sb)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 8)
		card.add_child(vbox)

		var thumb_frame := PanelContainer.new()
		thumb_frame.custom_minimum_size = Vector2(0, 130)
		thumb_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
		thumb_frame.add_theme_stylebox_override("panel", thumb_bg_sb)
		vbox.add_child(thumb_frame)

		var thumb_rect := TextureRect.new()
		thumb_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if proj["thumb"] != null:
			thumb_rect.texture = proj["thumb"]
		thumb_frame.add_child(thumb_rect)

		var name_lbl := Label.new()
		name_lbl.text = str(proj["name"])
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		vbox.add_child(name_lbl)

		var time_lbl := Label.new()
		time_lbl.text = _format_time_ago(now_sec, int(proj["updated_at"]))
		time_lbl.add_theme_font_size_override("font_size", 11)
		time_lbl.modulate = Color(0.62, 0.66, 0.74)
		vbox.add_child(time_lbl)

		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 6)
		vbox.add_child(btn_row)

		var p_id: String = proj["id"]
		var p_name: String = str(proj["name"])
		var open_b := Button.new()
		open_b.text = "Open"
		open_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open_b.custom_minimum_size = Vector2(0, 34)
		open_b.add_theme_stylebox_override("normal", accent_sb)
		open_b.pressed.connect(func(): _on_load_project(p_id))
		btn_row.add_child(open_b)

		var del_b := Button.new()
		del_b.text = "Del"
		del_b.custom_minimum_size = Vector2(50, 34)
		del_b.pressed.connect(func():
			_confirm_action(
				"Delete Project?",
				"Delete '%s' permanently? This cannot be undone." % p_name,
				"Delete",
				func():
					ProjectStorage.delete_project(p_id)
					_refresh_project_grid()
			)
		)
		btn_row.add_child(del_b)

		projects_grid.add_child(card)


static func _format_time_ago(now_sec: int, then_sec: int) -> String:
	if then_sec <= 0:
		return "Saved locally"
	var diff := maxi(now_sec - then_sec, 0)
	if diff < 60:
		return "Just now"
	if diff < 3600:
		return "%dm ago" % (diff / 60)
	if diff < 86400:
		return "%dh ago" % (diff / 3600)
	return "%dd ago" % (diff / 86400)


func _refresh_parts_inspector() -> void:
	for child in parts_list.get_children():
		child.queue_free()

	var parts := paint_canvas.get_parts()
	if parts.is_empty():
		var empty_lbl := Label.new()
		empty_lbl.text = "No parts"
		parts_list.add_child(empty_lbl)
		return

	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = Color(0.12, 0.135, 0.18, 0.92)
	card_sb.border_width_left = 1
	card_sb.border_width_top = 1
	card_sb.border_width_right = 1
	card_sb.border_width_bottom = 1
	card_sb.border_color = Color(1, 1, 1, 0.08)
	card_sb.corner_radius_top_left = 10
	card_sb.corner_radius_top_right = 10
	card_sb.corner_radius_bottom_left = 10
	card_sb.corner_radius_bottom_right = 10
	card_sb.content_margin_left = 8.0
	card_sb.content_margin_right = 8.0
	card_sb.content_margin_top = 6.0
	card_sb.content_margin_bottom = 6.0

	var card_sel_sb := card_sb.duplicate()
	card_sel_sb.bg_color = Color(0.16, 0.21, 0.30, 0.96)
	card_sel_sb.border_width_left = 2
	card_sel_sb.border_width_top = 2
	card_sel_sb.border_width_right = 2
	card_sel_sb.border_width_bottom = 2
	card_sel_sb.border_color = Color(0.24, 0.55, 0.98, 1.0)

	var vis_sb := StyleBoxFlat.new()
	vis_sb.bg_color = Color(0.18, 0.45, 0.32, 0.95)
	vis_sb.corner_radius_top_left = 8
	vis_sb.corner_radius_top_right = 8
	vis_sb.corner_radius_bottom_left = 8
	vis_sb.corner_radius_bottom_right = 8

	var hid_sb := vis_sb.duplicate()
	hid_sb.bg_color = Color(0.18, 0.19, 0.24, 0.85)

	for p in parts:
		var is_sel: bool = p.get("selected", false)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", card_sel_sb if is_sel else card_sb)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		card.add_child(row)

		var eye_btn := Button.new()
		eye_btn.custom_minimum_size = Vector2(52, 32)
		var is_vis: bool = p["visible"]
		eye_btn.text = "Show" if is_vis else "Hide"
		eye_btn.add_theme_stylebox_override("normal", vis_sb if is_vis else hid_sb)
		var t_idx: int = p["target_idx"]
		var p_idx: int = p["part_idx"]
		eye_btn.pressed.connect(func(): paint_canvas.set_part_visible(t_idx, p_idx, not is_vis))
		row.add_child(eye_btn)

		var info_col := VBoxContainer.new()
		info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_col.add_theme_constant_override("separation", 1)
		info_col.mouse_filter = Control.MOUSE_FILTER_STOP
		info_col.gui_input.connect(func(ev: InputEvent):
			if (ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (ev as InputEventMouseButton).pressed) or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed):
				paint_canvas.select_part(t_idx, p_idx)
		)
		row.add_child(info_col)

		var name_lbl := Label.new()
		name_lbl.text = p["name"]
		name_lbl.add_theme_font_size_override("font_size", 12)
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.modulate = Color.WHITE if is_vis else Color(0.55, 0.56, 0.62)
		info_col.add_child(name_lbl)

		var tri_lbl := Label.new()
		var tc: int = p["tri_count"]
		tri_lbl.text = ("%d tris" % tc) if tc < 1000 else ("%.1fk tris" % (float(tc) / 1000.0))
		tri_lbl.add_theme_font_size_override("font_size", 10)
		tri_lbl.modulate = Color(0.58, 0.62, 0.7)
		info_col.add_child(tri_lbl)

		var solo_btn := Button.new()
		solo_btn.custom_minimum_size = Vector2(44, 32)
		solo_btn.text = "Solo"
		solo_btn.add_theme_font_size_override("font_size", 11)
		solo_btn.pressed.connect(func(): paint_canvas.solo_part(t_idx, p_idx))
		row.add_child(solo_btn)

		parts_list.add_child(card)


func _on_history_changed() -> void:
	_update_history_buttons()
	if _current_model != null and not projects_home.visible and not _active_project_id.is_empty():
		_project_dirty = true
		status_label.text = "%s • Editing..." % _active_project_name
		_auto_save_timer.start()


func _on_auto_save_timeout() -> void:
	if _is_painting or _mouse_left_down:
		_auto_save_timer.start()
		return
	_perform_auto_save()


func _perform_auto_save() -> void:
	if _current_model == null or _active_project_id.is_empty():
		return
	var thumb := _capture_thumbnail()
	var res := ProjectStorage.save_project(_active_project_id, _active_project_name, _current_model, paint_canvas.get_base_images(), thumb, _active_tex_size)
	if res["ok"]:
		_project_dirty = false
		status_label.text = "%s • Saved" % _active_project_name
	else:
		status_label.text = "Auto-save error"


func _capture_thumbnail() -> Image:
	if get_viewport() == null or get_viewport().get_texture() == null:
		return null
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty():
		return null
	# Crop the center 3D model area so UI bars are excluded from the thumbnail
	var w := img.get_width()
	var h := img.get_height()
	var crop_x := int(w * 0.22)
	var crop_y := int(h * 0.16)
	var crop_w := maxi(int(w * 0.56), 64)
	var crop_h := maxi(int(h * 0.62), 64)
	var cropped := img.get_region(Rect2i(crop_x, crop_y, mini(crop_w, w - crop_x), mini(crop_h, h - crop_y)))
	cropped.resize(256, 192, Image.INTERPOLATE_BILINEAR)
	return cropped


func _notification(what: int) -> void:
	if what in [NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT]:
		if _project_dirty and _current_model != null and not _active_project_id.is_empty():
			_perform_auto_save()


func _on_load_project(project_id: String) -> void:
	var res := ProjectStorage.load_project(project_id)
	if not res["ok"]:
		return
	_active_project_id = res["id"]
	_active_project_name = res["name"]
	var saved_tex: int = int(res.get("tex_size", 0))
	if saved_tex > 0:
		_active_tex_size = saved_tex
	_project_dirty = false
	_show_editor_ui()
	_set_active_model(res["node"], "%s • Saved" % _active_project_name, saved_tex)
	var base_imgs: Array[Image] = res["base_images"]
	if not base_imgs.is_empty():
		paint_canvas.set_base_images(base_imgs)


func _create_new_sample_project(kind: String) -> void:
	_pending_sample_kind = kind
	_pending_import_path = ""
	_fade_in_control(resolution_modal, 0.14)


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
	mode_btn.set_pressed_no_signal(_tool_mode == ToolMode.ORBIT)
	if _tool_mode == ToolMode.ORBIT:
		paint_canvas.update_cursor(camera, Vector2.ZERO, false)
	if status_label and not _active_project_name.is_empty():
		status_label.text = "%s • %s" % [_active_project_name, "Orbit Mode" if _tool_mode == ToolMode.ORBIT else "Paint Mode"]


func _on_reset_view_pressed() -> void:
	orbit_camera.reset_view()


func _on_gizmo_view_selected(view_name: String) -> void:
	orbit_camera.snap_to_view(view_name)


func _on_import_pressed() -> void:
	file_dialog.popup_centered_ratio(0.8)


func _confirm_action(title_text: String, body_text: String, ok_label: String, action: Callable) -> void:
	_confirm_dialog.title = title_text
	_confirm_dialog.dialog_text = body_text
	_confirm_dialog.ok_button_text = ok_label
	_confirm_callback = action
	_confirm_dialog.popup_centered()


func _on_sample_pressed() -> void:
	_auto_save_timer.stop()
	if _project_dirty and _current_model != null:
		_perform_auto_save()
	_sample_idx = (_sample_idx + 1) % _sample_kinds.size()
	_load_sample_model(_sample_kinds[_sample_idx])


func _load_sample_model(kind: String) -> void:
	_active_project_id = ProjectStorage.generate_id(kind)
	_active_project_name = kind.capitalize()
	_project_dirty = true
	var model := ModelImporter.create_sample_model(kind)
	_set_active_model(model, _active_project_name, _active_tex_size)
	_auto_save_timer.start()


func _on_file_selected(path: String) -> void:
	_pending_import_path = path
	_pending_sample_kind = ""
	_fade_in_control(resolution_modal, 0.14)


func _on_resolution_chosen(tex_size: int) -> void:
	resolution_modal.visible = false
	_active_tex_size = tex_size
	if not _pending_import_path.is_empty():
		var path := _pending_import_path
		_pending_import_path = ""
		status_label.text = "Loading %s..." % path.get_file()
		var res := ModelImporter.import_model(path)
		if not res["ok"]:
			status_label.text = res["error"]
			return
		_active_project_id = ProjectStorage.generate_id(path.get_file().get_basename())
		_active_project_name = path.get_file().get_basename()
		_project_dirty = true
		_show_editor_ui()
		_set_active_model(res["node"], _active_project_name, _active_tex_size)
		_auto_save_timer.start()
	elif not _pending_sample_kind.is_empty():
		var kind := _pending_sample_kind
		_pending_sample_kind = ""
		_active_project_id = ProjectStorage.generate_id(kind)
		_active_project_name = kind.capitalize()
		_project_dirty = true
		_show_editor_ui()
		var model := ModelImporter.create_sample_model(kind)
		_set_active_model(model, _active_project_name, _active_tex_size)
		_auto_save_timer.start()


func _set_active_model(model: Node3D, display_name: String, tex_size: int = 0) -> void:
	if _current_model != null:
		_current_model.queue_free()
		_current_model = null

	_current_model = model
	model_container.add_child(_current_model)
	ModelImporter.prepare_and_normalize_model(_current_model)
	paint_canvas.setup_model(_current_model, tex_size)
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


func _on_long_press_timeout() -> void:
	if _touches.size() != 1 or projects_home.visible or _tool_mode != ToolMode.PAINT or _had_multi_touch:
		return
	var res := paint_canvas.pick_color_at_screen_pos(camera, _long_press_pos)
	if res["ok"]:
		_pending_tool_press = false
		if _is_painting:
			_is_painting = false
			paint_canvas.end_stroke()
			if paint_canvas.can_undo():
				paint_canvas.undo()
		_select_color(res["color"], -1)
		_set_active_tool(ActiveTool.BRUSH)
		status_label.text = "%s • Picked Color" % _active_project_name


func _unhandled_input(event: InputEvent) -> void:
	if projects_home.visible:
		return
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
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			if sym_popover.visible or color_popover.visible:
				sym_btn.button_pressed = false
				color_dot_btn.button_pressed = false
			_touches[touch.index] = touch.position
			_touch_start_pos[touch.index] = touch.position
			var now_ms := Time.get_ticks_msec()
			_gesture_max_fingers = maxi(_gesture_max_fingers, _touches.size())

			if _touches.size() == 1:
				_first_touch_ms = now_ms
				_gesture_start_ms = now_ms
				_gesture_max_move = 0.0
				_three_swipe_triggered = false
				_had_multi_touch = false

				if _tool_mode == ToolMode.PAINT:
					# Defer painting until drag or clean 1-finger release so 2-finger pan/zoom never draws a dot
					_pending_tool_press = true
					_pending_touch_pos = touch.position
					_is_painting = false
					_is_orbiting_touch = false
					if _active_tool == ActiveTool.BRUSH:
						_long_press_pos = touch.position
						_long_press_timer.start()
				else:
					_pending_tool_press = false
					_is_painting = false
					_is_orbiting_touch = true
			elif _touches.size() >= 2:
				_had_multi_touch = true
				_pending_tool_press = false
				_long_press_timer.stop()
				_is_painting = false
				paint_canvas.end_stroke()
				_is_orbiting_touch = false
				_gesture_start_ms = now_ms
				_gesture_max_move = 0.0

				if _touches.size() == 2:
					var pts := _touches.values()
					_prev_two_mid = ((pts[0] as Vector2) + (pts[1] as Vector2)) * 0.5
					_prev_two_dist = (pts[0] as Vector2).distance_to(pts[1] as Vector2)
		else:
			_touches.erase(touch.index)
			_long_press_timer.stop()
			if _touches.is_empty():
				if _pending_tool_press and not _had_multi_touch:
					_pending_tool_press = false
					_handle_tool_press(_pending_touch_pos)
				_is_painting = false
				_is_orbiting_touch = false
				paint_canvas.end_stroke()

				var elapsed := Time.get_ticks_msec() - _gesture_start_ms
				if _gesture_max_fingers == 1 and _gesture_max_move < 12.0 and elapsed < 320:
					if paint_canvas.has_selected_part() and paint_canvas.raycast_model(camera, touch.position).is_empty():
						paint_canvas.deselect_part()
				elif _gesture_max_fingers == 2 and _gesture_max_move < 14.0 and elapsed < 320:
					if paint_canvas.undo():
						status_label.text = "%s • Undo" % _active_project_name
				elif _gesture_max_fingers == 3 and _gesture_max_move < 16.0 and elapsed < 350:
					if paint_canvas.redo():
						status_label.text = "%s • Redo" % _active_project_name

				_touch_start_pos.clear()
				_gesture_max_fingers = 0
				_gesture_max_move = 0.0
				_three_swipe_triggered = false
				_had_multi_touch = false
		return

	if event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		_touches[drag.index] = drag.position
		if _touch_start_pos.has(drag.index):
			var dist_from_start: float = drag.position.distance_to(_touch_start_pos[drag.index])
			_gesture_max_move = maxf(_gesture_max_move, dist_from_start)
			if dist_from_start > 10.0:
				_long_press_timer.stop()

		if _touches.size() == 3 and not _three_swipe_triggered:
			# 3-finger swipe down toggles Hide/Show UI
			if _touch_start_pos.has(drag.index):
				var dy: float = drag.position.y - (_touch_start_pos[drag.index] as Vector2).y
				if dy > 70.0:
					_three_swipe_triggered = true
					_on_focus_toggled(not _is_ui_hidden)
		elif _touches.size() == 2:
			# 2-finger move = Pan, 2-finger pinch = Zoom
			var pts := _touches.values()
			var p0: Vector2 = pts[0]
			var p1: Vector2 = pts[1]
			var curr_mid := (p0 + p1) * 0.5
			var curr_dist := p0.distance_to(p1)

			var delta_mid := curr_mid - _prev_two_mid
			var mid_len := delta_mid.length()
			if mid_len > 0.5 and mid_len < 120.0:
				if mid_len > 40.0:
					delta_mid = delta_mid * (40.0 / mid_len)
				orbit_camera.pan_by(delta_mid, true)
			if _prev_two_dist > 15.0 and curr_dist > 15.0 and absf(curr_dist - _prev_two_dist) > 1.2:
				var smooth_ratio := clampf(lerpf(1.0, _prev_two_dist / curr_dist, 0.7), 0.90, 1.12)
				orbit_camera.zoom_by(smooth_ratio)

			_prev_two_mid = curr_mid
			_prev_two_dist = curr_dist
		elif _touches.size() == 1 and not _had_multi_touch:
			if _pending_tool_press and ((Time.get_ticks_msec() - _first_touch_ms) >= 130 or _gesture_max_move > 14.0):
				_pending_tool_press = false
				var hit := _handle_tool_press(_pending_touch_pos)
				_is_painting = hit and (_active_tool == ActiveTool.BRUSH or _active_tool == ActiveTool.ERASER)
				_is_orbiting_touch = not hit
			if _is_painting:
				paint_canvas.paint_at_screen_pos(camera, drag.position, true)
			elif _is_orbiting_touch and (Time.get_ticks_msec() - _first_touch_ms) >= 130:
				orbit_camera.orbit_by(drag.relative, true)
		return

	# Mouse input (Desktop) — ignore touch-emulated mouse events on Android
	if (event is InputEventMouseButton or event is InputEventMouseMotion) and event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_mouse_left_down = event.pressed
				if event.pressed:
					if sym_popover.visible or color_popover.visible:
						sym_btn.button_pressed = false
						color_dot_btn.button_pressed = false
					if paint_canvas.has_selected_part() and paint_canvas.raycast_model(camera, event.position).is_empty():
						paint_canvas.deselect_part()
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
		if _mouse_right_down:
			orbit_camera.pan_by(event.relative)
		elif _mouse_middle_down:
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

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

@onready var projects_home: ProjectsMenu = $UI/ProjectsHome

@onready var resolution_modal: PanelContainer = $UI/ResolutionModal
@onready var res_128_btn: Button = $UI/ResolutionModal/VBox/Res128Btn
@onready var res_256_btn: Button = $UI/ResolutionModal/VBox/Res256Btn
@onready var res_512_btn: Button = $UI/ResolutionModal/VBox/Res512Btn
@onready var res_1024_btn: Button = $UI/ResolutionModal/VBox/Res1024Btn
@onready var cancel_res_btn: Button = $UI/ResolutionModal/VBox/CancelResBtn

@onready var settings_modal: PanelContainer = $UI/SettingsModal
@onready var nearest_btn: Button = $UI/SettingsModal/VBox/FilterRow/NearestBtn
@onready var linear_btn: Button = $UI/SettingsModal/VBox/FilterRow/LinearBtn
@onready var close_settings_btn: Button = $UI/SettingsModal/VBox/CloseSettingsBtn

@onready var export_modal: PanelContainer = $UI/ExportModal
@onready var format_option: OptionButton = $UI/ExportModal/VBox/FormatOption
@onready var scale_option: OptionButton = $UI/ExportModal/VBox/ScaleOption
@onready var include_hidden_check: CheckButton = $UI/ExportModal/VBox/IncludeHiddenCheck
@onready var cancel_export_btn: Button = $UI/ExportModal/VBox/BtnRow/CancelExportBtn
@onready var quick_export_btn: Button = $UI/ExportModal/VBox/BtnRow/QuickExportBtn
@onready var confirm_export_btn: Button = $UI/ExportModal/VBox/BtnRow/ConfirmExportBtn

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
var _sample_kinds := ["sphere", "cube", "torus", "frame"]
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
var _web_import_server: WebImportServer
var _import_modal: PanelContainer
var _import_lan_label: Label
var _import_url_input: LineEdit
var _import_status_label: Label
var _http_request: HTTPRequest
var _http_target_path: String = ""
var _uv_modal: PanelContainer
var _uv_mesh_option: OptionButton
var _uv_mode_option: OptionButton
var _uv_info_label: Label
var _uv_tex_rect: TextureRect
var _loading_overlay: ColorRect
var _loading_title_label: Label
var _loading_step_label: Label
var _loading_progress: ProgressBar
var _loading_percent_label: Label
var _smooth_radius_slider: SmoothVerticalSlider
var _smooth_opacity_slider: SmoothVerticalSlider
var _slider_hud: PanelContainer
var _slider_hud_dot: Panel
var _slider_hud_label: Label
var _active_hud_slider: SmoothVerticalSlider = null
var _timelapse: TimelapseRecorder
var _tl_modal: PanelContainer
var _tl_tex_rect: TextureRect
var _tl_play_btn: Button
var _tl_scrubber: HSlider
var _tl_frame_label: Label
var _tl_speed_option: OptionButton
var _tl_turntable_check: CheckButton
var _tl_timer: Timer
var _tl_playing: bool = false
var _tl_index: int = 0
var _suppress_tl_capture: bool = false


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
	view_gizmo.orbit_dragged.connect(orbit_camera.orbit_by)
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
	more_popup.add_item("Settings...", 6)
	more_popup.add_item("View UV & Charts...", 7)
	more_popup.add_item("Time-Lapse Replay...", 8)
	more_popup.add_separator()
	more_popup.add_item("Clear All Paint", 4)
	more_popup.add_item("Hide UI (Full Screen)", 5)
	more_popup.id_pressed.connect(_on_more_menu_selected)

	nearest_btn.pressed.connect(func(): _set_pixel_filter_mode(true))
	linear_btn.pressed.connect(func(): _set_pixel_filter_mode(false))
	close_settings_btn.pressed.connect(func(): settings_modal.visible = false)

	format_option.add_item("GLB Binary (.glb - Embedded)", 0)
	format_option.add_item("glTF Scene (.gltf + .png)", 1)
	format_option.add_item("Painted Texture Only (.png)", 2)
	scale_option.add_item("0.5x", 0)
	scale_option.add_item("1.0x (Default)", 1)
	scale_option.add_item("2.0x", 2)
	scale_option.add_item("10.0x", 3)
	scale_option.select(1)
	cancel_export_btn.pressed.connect(func(): export_modal.visible = false)
	quick_export_btn.pressed.connect(_on_quick_export_pressed)
	confirm_export_btn.pressed.connect(_on_confirm_export_pressed)
	_style_mirror_axis_btn(quick_export_btn, Color(0.24, 0.55, 0.98))
	var exp_sb := quick_export_btn.get_theme_stylebox("pressed") as StyleBoxFlat
	if exp_sb:
		quick_export_btn.add_theme_stylebox_override("normal", exp_sb)
	paint_canvas.history_changed.connect(_on_history_changed)
	paint_canvas.stroke_progressed.connect(func():
		if _timelapse and not _suppress_tl_capture and not projects_home.visible:
			_timelapse.capture_stroke_progress(180)
	)
	paint_canvas.parts_changed.connect(_refresh_parts_inspector)
	get_viewport().size_changed.connect(_update_responsive_layout)

	_auto_save_timer = Timer.new()
	_auto_save_timer.wait_time = 4.0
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

	_web_import_server = WebImportServer.new()
	_http_request = HTTPRequest.new()
	_http_request.request_completed.connect(_on_http_import_completed)
	add_child(_http_request)
	_build_android_import_modal()
	_build_uv_modal()
	_build_loading_screen()
	_timelapse = TimelapseRecorder.new()
	add_child(_timelapse)
	_build_timelapse_modal()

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

	projects_home.open_project_requested.connect(_on_load_project)
	projects_home.new_sample_requested.connect(_create_new_sample_project)
	projects_home.import_requested.connect(_on_import_pressed)
	projects_home.delete_project_requested.connect(func(p_id: String, p_name: String):
		_confirm_action(
			"Delete Project?",
			"Delete '%s' permanently? This cannot be undone." % p_name,
			"Delete",
			func():
				ProjectStorage.delete_project(p_id)
				projects_home.refresh_projects()
		)
	)

	show_all_btn.pressed.connect(func(): paint_canvas.show_all_parts())
	close_parts_btn.pressed.connect(func(): parts_btn.button_pressed = false)

	_apply_procreate_theme()
	_update_responsive_layout()

	# Wire zoom buttons
	zoom_in_btn.pressed.connect(func(): orbit_camera.zoom_by(0.78))
	zoom_out_btn.pressed.connect(func(): orbit_camera.zoom_by(1.28))
	var focus_zoom_btn := Button.new()
	focus_zoom_btn.name = "FocusZoomBtn"
	focus_zoom_btn.text = "Fit"
	focus_zoom_btn.tooltip_text = "Focus selected part or reset view"
	focus_zoom_btn.custom_minimum_size = Vector2(46, 40)
	focus_zoom_btn.add_theme_font_size_override("font_size", 12)
	focus_zoom_btn.pressed.connect(_on_focus_zoom_pressed)
	zoom_controls.add_child(focus_zoom_btn)

	# Wire tools & symmetry
	brush_btn.pressed.connect(func(): _set_active_tool(ActiveTool.BRUSH))
	eraser_btn.pressed.connect(func(): _set_active_tool(ActiveTool.ERASER))
	fill_btn.pressed.connect(func(): _set_active_tool(ActiveTool.FILL))
	pick_btn.pressed.connect(func(): _set_active_tool(ActiveTool.PICK))
	mirror_x_btn.toggled.connect(func(on: bool): _on_mirror_toggled("x", on))
	mirror_y_btn.toggled.connect(func(on: bool): _on_mirror_toggled("y", on))
	mirror_z_btn.toggled.connect(func(on: bool): _on_mirror_toggled("z", on))

	# Wire brush controls
	_upgrade_brush_sliders()
	_build_slider_hud()
	hardness_slider.value_changed.connect(_on_hardness_changed)
	custom_color_btn.color_changed.connect(_on_custom_color_changed)

	# Configure FileDialogs (on Android, native SAF dialog with */* MIME avoids greyed-out 3D files and needs no storage permissions)
	var is_android := OS.has_feature("android") or OS.get_name() == "Android"
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.use_native_dialog = true
	if is_android:
		file_dialog.filters = PackedStringArray(["*.* ; All 3D Models ; */*"])
	else:
		file_dialog.filters = PackedStringArray([
			"*.glb, *.gltf, *.obj, *.fbx ; 3D Models",
			"*.glb ; GLB Binary",
			"*.gltf ; glTF Scene",
			"*.obj ; Wavefront OBJ",
			"*.fbx ; Autodesk FBX",
			"* ; All Files"
		])
	file_dialog.file_selected.connect(_on_file_selected)

	export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	export_dialog.access = FileDialog.ACCESS_FILESYSTEM
	export_dialog.use_native_dialog = true
	export_dialog.filters = PackedStringArray(["*.glb ; glTF Binary"])
	export_dialog.file_selected.connect(_on_export_file_selected)

	_build_color_swatches()
	_select_color(PALETTE_COLORS[0], 0)
	_on_radius_changed(_smooth_radius_slider.value if _smooth_radius_slider else radius_slider.value)
	_on_opacity_changed(_smooth_opacity_slider.value if _smooth_opacity_slider else opacity_slider.value)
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
	if _smooth_opacity_slider:
		_smooth_opacity_slider.accent_color = col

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


const MIN_BRUSH_RADIUS := 0.003
const MAX_BRUSH_RADIUS := 0.45

func _slider_norm_to_radius(norm: float) -> float:
	return lerpf(MIN_BRUSH_RADIUS, MAX_BRUSH_RADIUS, pow(clampf(norm, 0.0, 1.0), 2.2))


func _radius_to_slider_norm(r: float) -> float:
	var t := clampf((r - MIN_BRUSH_RADIUS) / (MAX_BRUSH_RADIUS - MIN_BRUSH_RADIUS), 0.0, 1.0)
	return pow(t, 1.0 / 2.2)


func _on_radius_changed(val: float) -> void:
	var actual_r := _slider_norm_to_radius(val)
	paint_canvas.set_brush_radius(actual_r)
	if _slider_hud and _slider_hud.visible and _active_hud_slider == _smooth_radius_slider:
		_update_slider_hud(true)
	if status_label and not _active_project_name.is_empty():
		status_label.text = "Brush Size: %.3f" % actual_r


func _on_opacity_changed(val: float) -> void:
	paint_canvas.set_brush_opacity(val)
	if _slider_hud and _slider_hud.visible and _active_hud_slider == _smooth_opacity_slider:
		_update_slider_hud(false)
	if status_label and not _active_project_name.is_empty():
		status_label.text = "Opacity: %d%%" % int(round(val * 100.0))


func _upgrade_brush_sliders() -> void:
	var vbox := radius_slider.get_parent()
	var r_idx := radius_slider.get_index()
	radius_slider.visible = false

	_smooth_radius_slider = SmoothVerticalSlider.new()
	_smooth_radius_slider.name = "SmoothRadiusSlider"
	_smooth_radius_slider.custom_minimum_size = Vector2(44, 136)
	_smooth_radius_slider.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_smooth_radius_slider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_smooth_radius_slider.accent_color = Color(0.24, 0.55, 0.98, 1.0)
	_smooth_radius_slider.is_opacity_mode = false
	_smooth_radius_slider.setup(0.0, 1.0, _radius_to_slider_norm(radius_slider.value))
	vbox.add_child(_smooth_radius_slider)
	vbox.move_child(_smooth_radius_slider, r_idx)

	var o_idx := opacity_slider.get_index()
	opacity_slider.visible = false

	_smooth_opacity_slider = SmoothVerticalSlider.new()
	_smooth_opacity_slider.name = "SmoothOpacitySlider"
	_smooth_opacity_slider.custom_minimum_size = Vector2(44, 136)
	_smooth_opacity_slider.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_smooth_opacity_slider.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_smooth_opacity_slider.accent_color = PALETTE_COLORS[0]
	_smooth_opacity_slider.is_opacity_mode = true
	_smooth_opacity_slider.setup(opacity_slider.min_value, opacity_slider.max_value, opacity_slider.value)
	vbox.add_child(_smooth_opacity_slider)
	vbox.move_child(_smooth_opacity_slider, o_idx)

	_smooth_radius_slider.value_changed.connect(_on_radius_changed)
	_smooth_opacity_slider.value_changed.connect(_on_opacity_changed)
	_smooth_radius_slider.drag_started.connect(func(): _show_slider_hud(_smooth_radius_slider, true))
	_smooth_radius_slider.drag_ended.connect(_hide_slider_hud)
	_smooth_opacity_slider.drag_started.connect(func(): _show_slider_hud(_smooth_opacity_slider, false))
	_smooth_opacity_slider.drag_ended.connect(_hide_slider_hud)


func _build_slider_hud() -> void:
	_slider_hud = PanelContainer.new()
	_slider_hud.name = "SliderHUD"
	_slider_hud.visible = false
	_slider_hud.z_index = 90
	_slider_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.115, 0.155, 0.96)
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(1, 1, 1, 0.16)
	sb.set_corner_radius_all(14)
	sb.content_margin_left = 12
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_slider_hud.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 10)
	_slider_hud.add_child(hbox)

	var dot_holder := CenterContainer.new()
	dot_holder.custom_minimum_size = Vector2(34, 34)
	hbox.add_child(dot_holder)

	_slider_hud_dot = Panel.new()
	_slider_hud_dot.custom_minimum_size = Vector2(18, 18)
	_slider_hud_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot_holder.add_child(_slider_hud_dot)

	_slider_hud_label = Label.new()
	_slider_hud_label.text = "Size 25%"
	_slider_hud_label.add_theme_font_size_override("font_size", 13)
	hbox.add_child(_slider_hud_label)

	$UI.add_child(_slider_hud)


func _show_slider_hud(slider: SmoothVerticalSlider, is_size: bool) -> void:
	_active_hud_slider = slider
	_update_slider_hud(is_size)
	var rect := slider.get_global_rect()
	_slider_hud.global_position = Vector2(rect.end.x + 14.0, rect.get_center().y - 24.0)
	_slider_hud.modulate.a = 1.0
	_slider_hud.visible = true


func _update_slider_hud(is_size: bool) -> void:
	if _active_hud_slider == null:
		return
	var norm := _smooth_radius_slider.get_normalized()
	var dot_sz := lerpf(6.0, 30.0, norm)
	_slider_hud_dot.custom_minimum_size = Vector2(dot_sz, dot_sz)

	var dot_sb := StyleBoxFlat.new()
	var col := paint_canvas.brush_color
	col.a = _smooth_opacity_slider.value
	dot_sb.bg_color = col
	dot_sb.set_corner_radius_all(int(ceil(dot_sz * 0.5)))
	dot_sb.border_width_left = 1
	dot_sb.border_width_top = 1
	dot_sb.border_width_right = 1
	dot_sb.border_width_bottom = 1
	dot_sb.border_color = Color(1, 1, 1, 0.35)
	_slider_hud_dot.add_theme_stylebox_override("panel", dot_sb)

	var fine_tag := " • Fine" if _active_hud_slider.is_precision_mode else ""
	if is_size:
		var pct := int(round(norm * 100.0))
		_slider_hud_label.text = ("Micro %d%%%s" if norm < 0.2 else "Size %d%%%s") % [pct, fine_tag]
	else:
		_slider_hud_label.text = "Opacity %d%%%s" % [int(round(_smooth_opacity_slider.value * 100.0)), fine_tag]


func _hide_slider_hud() -> void:
	_active_hud_slider = null
	if _slider_hud == null or not _slider_hud.visible:
		return
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_CUBIC)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(_slider_hud, "modulate:a", 0.0, 0.14)
	tw.tween_callback(func():
		if _active_hud_slider == null:
			_slider_hud.visible = false
	)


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
		6:
			_sync_settings_ui()
			_fade_in_control(settings_modal, 0.14)
		7:
			_open_uv_modal()
		8:
			_open_timelapse_modal()


func _sync_settings_ui() -> void:
	nearest_btn.set_pressed_no_signal(paint_canvas.use_nearest_filter)
	linear_btn.set_pressed_no_signal(not paint_canvas.use_nearest_filter)


func _set_pixel_filter_mode(use_nearest: bool) -> void:
	paint_canvas.set_texture_filter_mode(use_nearest)
	_sync_settings_ui()
	if not _active_project_id.is_empty():
		_project_dirty = true
		status_label.text = "%s • %s" % [_active_project_name, "Nearest (Sharp)" if use_nearest else "Linear (Smooth)"]
		_auto_save_timer.start()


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

	top_bar.offset_bottom = 66.0

	var gizmo_size := 102.0 if is_compact else 124.0
	view_gizmo.custom_minimum_size = Vector2(gizmo_size, gizmo_size)
	gizmo_panel.offset_left = -(gizmo_size + 14.0)
	gizmo_panel.offset_right = -10.0
	gizmo_panel.offset_top = 74.0
	gizmo_panel.offset_bottom = 74.0 + gizmo_size + 6.0

	zoom_controls.offset_left = -56.0
	zoom_controls.offset_right = -10.0
	zoom_controls.offset_top = gizmo_panel.offset_bottom + 10.0
	zoom_controls.offset_bottom = zoom_controls.offset_top + 136.0

	sym_popover.offset_top = 74.0
	sym_popover.offset_bottom = 126.0
	color_popover.offset_top = 74.0
	color_popover.offset_bottom = 248.0

	inspector_panel.offset_left = -minf(360.0, vp_size.x - 24.0)
	inspector_panel.offset_right = -10.0
	inspector_panel.offset_top = 74.0
	inspector_panel.offset_bottom = 74.0 + minf(520.0, vp_size.y * 0.65)

	projects_home.update_columns(vp_size.x)


func _apply_procreate_theme() -> void:
	var ui_root := $UI
	var normal_sb := StyleBoxFlat.new()
	normal_sb.bg_color = Color(0.15, 0.17, 0.22, 0.94)
	normal_sb.border_width_left = 1
	normal_sb.border_width_top = 1
	normal_sb.border_width_right = 1
	normal_sb.border_width_bottom = 1
	normal_sb.border_color = Color(1, 1, 1, 0.08)
	normal_sb.corner_radius_top_left = 12
	normal_sb.corner_radius_top_right = 12
	normal_sb.corner_radius_bottom_left = 12
	normal_sb.corner_radius_bottom_right = 12
	normal_sb.content_margin_left = 10.0
	normal_sb.content_margin_right = 10.0
	normal_sb.content_margin_top = 6.0
	normal_sb.content_margin_bottom = 6.0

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
	_organize_editor_panels()


func _organize_editor_panels() -> void:
	# TopBar: roomier buttons + clean visual dividers between Project, View, Draw, and Scene/Color groups
	var top_hbox := $UI/TopBar/HBox as HBoxContainer
	top_hbox.add_theme_constant_override("separation", 8)
	projects_btn.custom_minimum_size = Vector2(84, 46)
	projects_btn.add_theme_font_size_override("font_size", 14)
	for btn in [more_menu_btn, sym_btn, mode_btn, brush_btn, fill_btn, eraser_btn, parts_btn]:
		(btn as Control).custom_minimum_size = Vector2(46, 46)
	color_dot_btn.custom_minimum_size = Vector2(44, 44)

	var sep_draw := VSeparator.new()
	sep_draw.custom_minimum_size = Vector2(6, 28)
	sep_draw.modulate = Color(1, 1, 1, 0.22)
	top_hbox.add_child(sep_draw)
	top_hbox.move_child(sep_draw, parts_btn.get_index())

	var sep_left := VSeparator.new()
	sep_left.custom_minimum_size = Vector2(6, 28)
	sep_left.modulate = Color(1, 1, 1, 0.22)
	top_hbox.add_child(sep_left)
	top_hbox.move_child(sep_left, sym_btn.get_index())

	# BrushSidebar: wider, cleaner pill panel with larger touch targets
	brush_sidebar.offset_left = 12.0
	brush_sidebar.offset_right = 78.0
	brush_sidebar.offset_top = -240.0
	brush_sidebar.offset_bottom = 240.0
	var side_sb := StyleBoxFlat.new()
	side_sb.bg_color = Color(0.09, 0.10, 0.135, 0.92)
	side_sb.border_width_left = 1
	side_sb.border_width_top = 1
	side_sb.border_width_right = 1
	side_sb.border_width_bottom = 1
	side_sb.border_color = Color(1, 1, 1, 0.12)
	side_sb.set_corner_radius_all(18)
	side_sb.content_margin_left = 8.0
	side_sb.content_margin_right = 8.0
	side_sb.content_margin_top = 12.0
	side_sb.content_margin_bottom = 12.0
	brush_sidebar.add_theme_stylebox_override("panel", side_sb)

	var side_vbox := $UI/BrushSidebar/VBox as VBoxContainer
	side_vbox.add_theme_constant_override("separation", 10)
	for s_btn in [pick_btn, undo_btn, redo_btn]:
		(s_btn as Control).custom_minimum_size = Vector2(46, 44)

	# ZoomControls: larger buttons with clean separation
	zoom_controls.add_theme_constant_override("separation", 6)
	zoom_in_btn.custom_minimum_size = Vector2(46, 40)
	zoom_in_btn.add_theme_font_size_override("font_size", 18)
	zoom_out_btn.custom_minimum_size = Vector2(46, 40)
	zoom_out_btn.add_theme_font_size_override("font_size", 18)
	status_label.add_theme_font_size_override("font_size", 13)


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
	projects_home.refresh_projects()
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
		eye_btn.custom_minimum_size = Vector2(64, 38)
		var is_vis: bool = p["visible"]
		eye_btn.text = "Shown" if is_vis else "Hidden"
		eye_btn.add_theme_font_size_override("font_size", 12)
		eye_btn.add_theme_stylebox_override("normal", vis_sb if is_vis else hid_sb)
		var t_idx: int = p["target_idx"]
		var p_idx: int = p["part_idx"]
		eye_btn.pressed.connect(func(): paint_canvas.set_part_visible(t_idx, p_idx, not is_vis))
		row.add_child(eye_btn)

		var info_col := VBoxContainer.new()
		info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_col.add_theme_constant_override("separation", 2)
		info_col.mouse_filter = Control.MOUSE_FILTER_STOP
		info_col.gui_input.connect(func(ev: InputEvent):
			if (ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (ev as InputEventMouseButton).pressed) or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed):
				paint_canvas.select_part(t_idx, p_idx)
		)
		row.add_child(info_col)

		var name_lbl := Label.new()
		name_lbl.text = p["name"]
		name_lbl.add_theme_font_size_override("font_size", 14)
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name_lbl.modulate = Color.WHITE if is_vis else Color(0.55, 0.56, 0.62)
		info_col.add_child(name_lbl)

		var tri_lbl := Label.new()
		var tc: int = p["tri_count"]
		tri_lbl.text = ("%d tris" % tc) if tc < 1000 else ("%.1fk tris" % (float(tc) / 1000.0))
		tri_lbl.add_theme_font_size_override("font_size", 11)
		tri_lbl.modulate = Color(0.58, 0.62, 0.7)
		info_col.add_child(tri_lbl)

		var solo_btn := Button.new()
		solo_btn.custom_minimum_size = Vector2(52, 38)
		solo_btn.text = "Solo"
		solo_btn.add_theme_font_size_override("font_size", 12)
		solo_btn.pressed.connect(func(): paint_canvas.solo_part(t_idx, p_idx))
		row.add_child(solo_btn)

		var zoom_part_btn := Button.new()
		zoom_part_btn.custom_minimum_size = Vector2(54, 38)
		zoom_part_btn.text = "Zoom"
		zoom_part_btn.add_theme_font_size_override("font_size", 12)
		zoom_part_btn.pressed.connect(func(): _focus_camera_on_part(t_idx, p_idx))
		row.add_child(zoom_part_btn)

		parts_list.add_child(card)


func _on_history_changed() -> void:
	_update_history_buttons()
	if _current_model != null and not projects_home.visible and not _active_project_id.is_empty():
		_project_dirty = true
		status_label.text = "%s • Editing..." % _active_project_name
		_auto_save_timer.start()
		if _timelapse and not _suppress_tl_capture:
			_timelapse.capture_frame()


func _on_auto_save_timeout() -> void:
	if _is_painting or _mouse_left_down or _mouse_right_down or _mouse_middle_down or _is_orbiting_touch or orbit_camera.is_moving():
		_auto_save_timer.start()
		return
	_perform_auto_save()


func _perform_auto_save() -> void:
	if _current_model == null or _active_project_id.is_empty():
		return
	var thumb := _capture_thumbnail()
	var filter_str := "nearest" if paint_canvas.use_nearest_filter else "linear"
	var tl_frames: Array[PackedByteArray] = _timelapse.get_frames() if _timelapse else []
	var res := ProjectStorage.save_project(_active_project_id, _active_project_name, _current_model, paint_canvas.get_base_images(), thumb, _active_tex_size, filter_str, paint_canvas.get_painted_images(), tl_frames)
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
	_show_loading_screen("Opening Project", "Reading saved project data...", 15.0)
	await get_tree().process_frame

	var res := ProjectStorage.load_project(project_id)
	if not res["ok"]:
		_hide_loading_screen()
		return
	_active_project_id = res["id"]
	_active_project_name = res["name"]
	var saved_tex: int = int(res.get("tex_size", 0))
	if saved_tex > 0:
		_active_tex_size = saved_tex
	var saved_filter: String = str(res.get("filter_mode", "nearest"))
	paint_canvas.set_texture_filter_mode(saved_filter != "linear")
	_sync_settings_ui()
	_project_dirty = false

	_update_loading_screen("Building UV charts & 3D texel cache...", 60.0)
	await get_tree().process_frame

	var paint_imgs: Array[Image] = res.get("paint_images", [])
	_suppress_tl_capture = true
	_show_editor_ui()
	_set_active_model(res["node"], "%s • Saved" % _active_project_name, saved_tex, not paint_imgs.is_empty())
	var base_imgs: Array[Image] = res["base_images"]
	if not base_imgs.is_empty():
		paint_canvas.set_base_images(base_imgs)
	if not paint_imgs.is_empty():
		paint_canvas.set_painted_images(paint_imgs)
	_suppress_tl_capture = false

	if _timelapse:
		var saved_tl: Array[PackedByteArray] = res.get("timelapse_frames", [])
		if not saved_tl.is_empty():
			_timelapse.set_frames(saved_tl)
		else:
			_timelapse.clear_frames()
			_timelapse.capture_frame()

	_update_loading_screen("Opening editor...", 100.0)
	await get_tree().process_frame
	_hide_loading_screen()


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
	_fade_in_control(export_modal, 0.14)


func _on_quick_export_pressed() -> void:
	if _current_model == null:
		return
	export_modal.visible = false
	var fmt_id := format_option.get_selected_id()
	var base_name: String = (_active_project_name if not _active_project_name.is_empty() else "painted_model").validate_filename()
	if base_name.is_empty():
		base_name = "painted_model"
	var stamp: String = Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	var ext := ".gltf" if fmt_id == 1 else (".png" if fmt_id == 2 else ".glb")
	var export_dir := _get_quick_export_dir()
	var target_path := export_dir.path_join("%s_%s%s" % [base_name, stamp, ext])
	_export_to_path(target_path, true)


func _get_quick_export_dir() -> String:
	var downloads_dir := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if not downloads_dir.is_empty():
		var candidate := downloads_dir.path_join("brush3D")
		if DirAccess.make_dir_recursive_absolute(candidate) == OK:
			var probe_path := candidate.path_join(".write_test")
			var probe := FileAccess.open(probe_path, FileAccess.WRITE)
			if probe != null:
				probe.close()
				DirAccess.remove_absolute(probe_path)
				return candidate
	var fallback := "user://exports"
	DirAccess.make_dir_recursive_absolute(fallback)
	return fallback


func _show_export_notice(title_text: String, body_text: String) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = title_text
	dlg.dialog_text = body_text
	add_child(dlg)
	dlg.confirmed.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


func _on_confirm_export_pressed() -> void:
	export_modal.visible = false
	var fmt_id := format_option.get_selected_id()
	var base_name := _active_project_name if not _active_project_name.is_empty() else "painted_model"
	var filters := PackedStringArray(["*.glb ; GLB Binary ; model/gltf-binary,*/*"])
	var default_file := "%s.glb" % base_name
	match fmt_id:
		1:
			filters = PackedStringArray(["*.gltf ; glTF Scene"])
			default_file = "%s.gltf" % base_name
		2:
			filters = PackedStringArray(["*.png ; PNG Texture ; image/png"])
			default_file = "%s_tex.png" % base_name

	if (OS.has_feature("android") or OS.get_name() == "Android") and DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		DisplayServer.file_dialog_show(
			"Export Painted Model",
			"",
			default_file,
			false,
			DisplayServer.FILE_DIALOG_MODE_SAVE_FILE,
			filters,
			_on_native_export_dialog_result
		)
		return

	export_dialog.filters = filters
	export_dialog.current_file = default_file
	export_dialog.popup_centered_ratio(0.8)


func _on_native_export_dialog_result(status: bool, selected_paths: PackedStringArray, _selected_filter_index: int) -> void:
	if not status or selected_paths.is_empty():
		return
	call_deferred("_on_export_file_selected", selected_paths[0])


func _on_export_file_selected(path: String) -> void:
	_export_to_path(path, false)


func _export_to_path(path: String, show_popup: bool) -> void:
	if _current_model == null:
		return
	var is_content_uri: bool = path.begins_with("content://")
	if include_hidden_check.button_pressed:
		paint_canvas.show_all_parts()

	var fmt_id := format_option.get_selected_id()
	if fmt_id == 2:
		var imgs := paint_canvas.get_painted_images()
		if imgs.is_empty():
			status_label.text = "No textures to export"
			return
		if is_content_uri:
			var png_bytes: PackedByteArray = imgs[0].save_png_to_buffer()
			if png_bytes.is_empty():
				status_label.text = "PNG encode failed"
				return
			var f := FileAccess.open(path, FileAccess.WRITE)
			if f == null:
				status_label.text = "PNG save failed (%d)" % FileAccess.get_open_error()
				return
			f.store_buffer(png_bytes)
			f.close()
			status_label.text = "Exported PNG" if imgs.size() == 1 else ("Exported texture 1/%d (use Quick Save for all)" % imgs.size())
			return

		var base_path := path.get_basename()
		for i in range(imgs.size()):
			var out_png := (base_path + ".png") if imgs.size() == 1 else ("%s_%d.png" % [base_path, i])
			var png_bytes: PackedByteArray = imgs[i].save_png_to_buffer()
			if png_bytes.is_empty():
				status_label.text = "PNG encode failed"
				return
			var f := FileAccess.open(out_png, FileAccess.WRITE)
			if f == null:
				status_label.text = "PNG save failed (%d)" % FileAccess.get_open_error()
				return
			f.store_buffer(png_bytes)
			f.close()
		status_label.text = "Exported %d PNG(s)" % imgs.size()
		if show_popup:
			_show_export_notice("Export Complete", "Saved %d PNG(s) to:\n%s" % [imgs.size(), ProjectSettings.globalize_path(path.get_base_dir())])
		return

	if fmt_id == 1 and is_content_uri:
		status_label.text = "Use GLB or Quick Save for Android"
		_show_export_notice("Export Notice", "glTF (.gltf) writes separate files and cannot use Android's single-file picker.\n\nPlease use GLB (.glb) or tap Quick Save.")
		return

	var ext := ".gltf" if fmt_id == 1 else ".glb"
	var out_path := path if (is_content_uri or path.to_lower().ends_with(ext)) else (path + ext)
	status_label.text = "Exporting..." if is_content_uri else ("Exporting %s..." % out_path.get_file())

	var scale_factors := [0.5, 1.0, 2.0, 10.0]
	var s_idx := clampi(scale_option.selected, 0, scale_factors.size() - 1)
	var exp_scale: float = scale_factors[s_idx]

	var export_root := _current_model.duplicate()
	_strip_paint_colliders(export_root)
	export_root.scale = Vector3.ONE * exp_scale

	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_scene(export_root, state)
	export_root.queue_free()

	if err != OK:
		status_label.text = "Export failed (error %d)" % err
		if show_popup:
			_show_export_notice("Export Failed", "Could not build glTF scene (error %d)." % err)
		return

	if fmt_id == 1:
		var write_err := gltf.write_to_filesystem(state, out_path)
		if write_err != OK:
			status_label.text = "Save failed (error %d)" % write_err
			if show_popup:
				_show_export_notice("Export Failed", "Could not save file (error %d)." % write_err)
			return
	else:
		var glb_bytes: PackedByteArray = gltf.generate_buffer(state)
		if glb_bytes.is_empty():
			status_label.text = "GLB encode failed"
			if show_popup:
				_show_export_notice("Export Failed", "GLB buffer generation returned empty.")
			return
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f == null:
			var open_err := FileAccess.get_open_error()
			status_label.text = "Save failed (error %d)" % open_err
			if show_popup:
				_show_export_notice("Export Failed", "Could not open output file (error %d)." % open_err)
			return
		f.store_buffer(glb_bytes)
		f.close()

	status_label.text = "Exported!" if is_content_uri else ("Exported: %s" % out_path.get_file())
	if show_popup:
		_show_export_notice("Export Complete", "Saved to:\n%s" % ProjectSettings.globalize_path(out_path))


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


func _on_focus_zoom_pressed() -> void:
	if paint_canvas.has_selected_part():
		var aabb := paint_canvas.get_selected_part_bounds()
		if aabb.size.length_squared() > 1e-6:
			var extent := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
			orbit_camera.focus_on(aabb.get_center(), clampf(extent * 1.35, 0.12, 4.0))
			return
	orbit_camera.reset_view()


func _focus_camera_on_part(target_idx: int, part_idx: int) -> void:
	var aabb := paint_canvas.get_part_bounds(target_idx, part_idx)
	if aabb.size.length_squared() > 1e-6:
		var extent := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
		orbit_camera.focus_on(aabb.get_center(), clampf(extent * 1.35, 0.12, 4.0))


func _on_gizmo_view_selected(view_name: String) -> void:
	orbit_camera.snap_to_view(view_name)


func _on_import_pressed() -> void:
	if OS.has_feature("android") or OS.get_name() == "Android":
		_open_android_import_modal()
		return
	file_dialog.popup_centered_ratio(0.8)


func _process(_delta: float) -> void:
	if _web_import_server != null:
		var uploaded := _web_import_server.pop_uploaded_file()
		if not uploaded.is_empty():
			_web_import_server.stop_server()
			if _import_modal:
				_import_modal.visible = false
			_on_file_selected(uploaded)


func _exit_tree() -> void:
	if _web_import_server != null:
		_web_import_server.stop_server()


func _build_android_import_modal() -> void:
	_import_modal = PanelContainer.new()
	_import_modal.name = "AndroidImportModal"
	_import_modal.visible = false
	_import_modal.z_index = 100
	_import_modal.anchor_left = 0.5
	_import_modal.anchor_top = 0.5
	_import_modal.anchor_right = 0.5
	_import_modal.anchor_bottom = 0.5
	_import_modal.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_import_modal.grow_vertical = Control.GROW_DIRECTION_BOTH
	_import_modal.custom_minimum_size = Vector2(320, 0)
	_import_modal.offset_left = -160
	_import_modal.offset_top = -180
	_import_modal.offset_right = 160
	_import_modal.offset_bottom = 180

	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.10, 0.115, 0.155, 0.98)
	panel_sb.border_width_left = 1
	panel_sb.border_width_top = 1
	panel_sb.border_width_right = 1
	panel_sb.border_width_bottom = 1
	panel_sb.border_color = Color(1, 1, 1, 0.14)
	panel_sb.corner_radius_top_left = 14
	panel_sb.corner_radius_top_right = 14
	panel_sb.corner_radius_bottom_left = 14
	panel_sb.corner_radius_bottom_right = 14
	panel_sb.content_margin_left = 16
	panel_sb.content_margin_right = 16
	panel_sb.content_margin_top = 16
	panel_sb.content_margin_bottom = 16
	_import_modal.add_theme_stylebox_override("panel", panel_sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_import_modal.add_child(vbox)

	var title := Label.new()
	title.text = "Import 3D Model"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	vbox.add_child(title)

	var desc := Label.new()
	desc.text = "Pick a .glb, .gltf, .obj, or .fbx file via your browser:"
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc.add_theme_font_size_override("font_size", 12)
	desc.modulate = Color(0.75, 0.80, 0.88)
	vbox.add_child(desc)

	var browser_btn := Button.new()
	browser_btn.text = "Open Browser to Pick File"
	browser_btn.custom_minimum_size = Vector2(0, 42)
	_style_mirror_axis_btn(browser_btn, Color(0.24, 0.55, 0.98))
	var b_sb := browser_btn.get_theme_stylebox("pressed") as StyleBoxFlat
	if b_sb:
		browser_btn.add_theme_stylebox_override("normal", b_sb)
	browser_btn.pressed.connect(func():
		var url := "http://127.0.0.1:%d" % _web_import_server.get_port()
		OS.shell_open(url)
		_import_status_label.text = "Waiting for file from browser..."
	)
	vbox.add_child(browser_btn)

	_import_lan_label = Label.new()
	_import_lan_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_import_lan_label.add_theme_font_size_override("font_size", 11)
	_import_lan_label.modulate = Color(0.55, 0.72, 0.98)
	vbox.add_child(_import_lan_label)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var url_lbl := Label.new()
	url_lbl.text = "Or paste a direct model URL:"
	url_lbl.add_theme_font_size_override("font_size", 12)
	vbox.add_child(url_lbl)

	_import_url_input = LineEdit.new()
	_import_url_input.placeholder_text = "https://example.com/model.glb"
	_import_url_input.custom_minimum_size = Vector2(0, 36)
	vbox.add_child(_import_url_input)

	var dl_btn := Button.new()
	dl_btn.text = "Download & Import URL"
	dl_btn.custom_minimum_size = Vector2(0, 38)
	dl_btn.pressed.connect(_on_download_url_pressed)
	vbox.add_child(dl_btn)

	_import_status_label = Label.new()
	_import_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_import_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_import_status_label.add_theme_font_size_override("font_size", 11)
	_import_status_label.modulate = Color(0.75, 0.88, 0.75)
	vbox.add_child(_import_status_label)

	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.custom_minimum_size = Vector2(0, 36)
	cancel_btn.pressed.connect(func():
		_web_import_server.stop_server()
		_import_modal.visible = false
	)
	vbox.add_child(cancel_btn)

	$UI.add_child(_import_modal)


func _build_uv_modal() -> void:
	_uv_modal = PanelContainer.new()
	_uv_modal.name = "UVPreviewModal"
	_uv_modal.visible = false
	_uv_modal.z_index = 100
	_uv_modal.anchor_left = 0.5
	_uv_modal.anchor_top = 0.5
	_uv_modal.anchor_right = 0.5
	_uv_modal.anchor_bottom = 0.5
	_uv_modal.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_uv_modal.grow_vertical = Control.GROW_DIRECTION_BOTH
	_uv_modal.custom_minimum_size = Vector2(420, 480)
	_uv_modal.offset_left = -220
	_uv_modal.offset_top = -250
	_uv_modal.offset_right = 220
	_uv_modal.offset_bottom = 250

	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.10, 0.115, 0.155, 0.98)
	panel_sb.border_width_left = 1
	panel_sb.border_width_top = 1
	panel_sb.border_width_right = 1
	panel_sb.border_width_bottom = 1
	panel_sb.border_color = Color(1, 1, 1, 0.14)
	panel_sb.corner_radius_top_left = 14
	panel_sb.corner_radius_top_right = 14
	panel_sb.corner_radius_bottom_left = 14
	panel_sb.corner_radius_bottom_right = 14
	panel_sb.content_margin_left = 14
	panel_sb.content_margin_right = 14
	panel_sb.content_margin_top = 14
	panel_sb.content_margin_bottom = 14
	_uv_modal.add_theme_stylebox_override("panel", panel_sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_uv_modal.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)

	var title := Label.new()
	title.text = "UV & Charts Viewer"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 16)
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func(): _uv_modal.visible = false)
	header.add_child(close_btn)

	var controls_row := HBoxContainer.new()
	controls_row.add_theme_constant_override("separation", 8)
	vbox.add_child(controls_row)

	_uv_mesh_option = OptionButton.new()
	_uv_mesh_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_uv_mesh_option.item_selected.connect(func(_idx: int): _refresh_uv_preview())
	controls_row.add_child(_uv_mesh_option)

	_uv_mode_option = OptionButton.new()
	_uv_mode_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_uv_mode_option.add_item("Charts + Wireframe", 0)
	_uv_mode_option.add_item("Paint + Wireframe", 1)
	_uv_mode_option.add_item("Painted Texture", 2)
	_uv_mode_option.item_selected.connect(func(_idx: int): _refresh_uv_preview())
	controls_row.add_child(_uv_mode_option)

	_uv_info_label = Label.new()
	_uv_info_label.text = ""
	_uv_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_uv_info_label.add_theme_font_size_override("font_size", 12)
	_uv_info_label.modulate = Color(0.75, 0.80, 0.88)
	vbox.add_child(_uv_info_label)

	var tex_bg := ColorRect.new()
	tex_bg.color = Color(0.07, 0.08, 0.10, 1.0)
	tex_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tex_bg.custom_minimum_size = Vector2(360, 360)
	vbox.add_child(tex_bg)

	_uv_tex_rect = TextureRect.new()
	_uv_tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_uv_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_uv_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_uv_tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tex_bg.add_child(_uv_tex_rect)

	$UI.add_child(_uv_modal)


func _open_uv_modal() -> void:
	if _uv_modal == null:
		return
	_uv_mesh_option.clear()
	var names := paint_canvas.get_uv_target_names()
	for n in names:
		_uv_mesh_option.add_item(n)
	_uv_mesh_option.visible = names.size() > 1
	_refresh_uv_preview()
	_fade_in_control(_uv_modal, 0.14)


func _refresh_uv_preview() -> void:
	var target_idx := maxi(_uv_mesh_option.selected, 0)
	var mode := maxi(_uv_mode_option.selected, 0)
	var res := paint_canvas.generate_uv_preview_image(target_idx, mode)
	var img: Image = res["image"]
	if img != null:
		_uv_tex_rect.texture = ImageTexture.create_from_image(img)
	else:
		_uv_tex_rect.texture = null
	_uv_info_label.text = "Charts: %d  •  Tris: %d  •  %dx%d" % [
		res["chart_count"],
		res["tri_count"],
		res["tex_size"],
		res["tex_size"]
	]


func _build_loading_screen() -> void:
	_loading_overlay = ColorRect.new()
	_loading_overlay.name = "LoadingOverlay"
	_loading_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_overlay.color = Color(0.055, 0.065, 0.09, 0.96)
	_loading_overlay.z_index = 200
	_loading_overlay.visible = false
	_loading_overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(340, 0)
	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = Color(0.10, 0.115, 0.155, 0.98)
	card_sb.border_width_left = 1
	card_sb.border_width_top = 1
	card_sb.border_width_right = 1
	card_sb.border_width_bottom = 1
	card_sb.border_color = Color(1, 1, 1, 0.14)
	card_sb.corner_radius_top_left = 16
	card_sb.corner_radius_top_right = 16
	card_sb.corner_radius_bottom_left = 16
	card_sb.corner_radius_bottom_right = 16
	card_sb.content_margin_left = 24
	card_sb.content_margin_right = 24
	card_sb.content_margin_top = 22
	card_sb.content_margin_bottom = 22
	card.add_theme_stylebox_override("panel", card_sb)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	card.add_child(vbox)

	_loading_title_label = Label.new()
	_loading_title_label.text = "Preparing 3D Workspace"
	_loading_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_title_label.add_theme_font_size_override("font_size", 17)
	vbox.add_child(_loading_title_label)

	_loading_step_label = Label.new()
	_loading_step_label.text = "Loading..."
	_loading_step_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_step_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_loading_step_label.add_theme_font_size_override("font_size", 12)
	_loading_step_label.modulate = Color(0.75, 0.80, 0.88)
	vbox.add_child(_loading_step_label)

	_loading_progress = ProgressBar.new()
	_loading_progress.min_value = 0.0
	_loading_progress.max_value = 100.0
	_loading_progress.value = 0.0
	_loading_progress.show_percentage = false
	_loading_progress.custom_minimum_size = Vector2(0, 10)

	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.18, 0.20, 0.26, 1.0)
	bar_bg.corner_radius_top_left = 5
	bar_bg.corner_radius_top_right = 5
	bar_bg.corner_radius_bottom_left = 5
	bar_bg.corner_radius_bottom_right = 5
	_loading_progress.add_theme_stylebox_override("background", bar_bg)

	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = Color(0.24, 0.55, 0.98, 1.0)
	bar_fill.corner_radius_top_left = 5
	bar_fill.corner_radius_top_right = 5
	bar_fill.corner_radius_bottom_left = 5
	bar_fill.corner_radius_bottom_right = 5
	_loading_progress.add_theme_stylebox_override("fill", bar_fill)
	vbox.add_child(_loading_progress)

	_loading_percent_label = Label.new()
	_loading_percent_label.text = "0%"
	_loading_percent_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading_percent_label.add_theme_font_size_override("font_size", 11)
	_loading_percent_label.modulate = Color(0.60, 0.66, 0.76)
	vbox.add_child(_loading_percent_label)

	$UI.add_child(_loading_overlay)


func _build_timelapse_modal() -> void:
	_tl_timer = Timer.new()
	_tl_timer.wait_time = 1.0 / 24.0
	_tl_timer.timeout.connect(_on_tl_tick)
	add_child(_tl_timer)

	_tl_modal = PanelContainer.new()
	_tl_modal.name = "TimelapseModal"
	_tl_modal.visible = false
	_tl_modal.z_index = 105
	_tl_modal.anchor_left = 0.5
	_tl_modal.anchor_top = 0.5
	_tl_modal.anchor_right = 0.5
	_tl_modal.anchor_bottom = 0.5
	_tl_modal.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_tl_modal.grow_vertical = Control.GROW_DIRECTION_BOTH
	_tl_modal.custom_minimum_size = Vector2(420, 510)
	_tl_modal.offset_left = -220
	_tl_modal.offset_top = -265
	_tl_modal.offset_right = 220
	_tl_modal.offset_bottom = 265

	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = Color(0.10, 0.115, 0.155, 0.98)
	panel_sb.border_width_left = 1
	panel_sb.border_width_top = 1
	panel_sb.border_width_right = 1
	panel_sb.border_width_bottom = 1
	panel_sb.border_color = Color(1, 1, 1, 0.14)
	panel_sb.set_corner_radius_all(14)
	panel_sb.content_margin_left = 14
	panel_sb.content_margin_right = 14
	panel_sb.content_margin_top = 14
	panel_sb.content_margin_bottom = 14
	_tl_modal.add_theme_stylebox_override("panel", panel_sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_tl_modal.add_child(vbox)

	var header := HBoxContainer.new()
	vbox.add_child(header)

	var title := Label.new()
	title.text = "Time-Lapse Replay"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 16)
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func():
		_tl_playing = false
		_tl_timer.stop()
		_tl_modal.visible = false
	)
	header.add_child(close_btn)

	var tex_bg := ColorRect.new()
	tex_bg.color = Color(0.06, 0.07, 0.095, 1.0)
	tex_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tex_bg.custom_minimum_size = Vector2(360, 340)
	vbox.add_child(tex_bg)

	_tl_tex_rect = TextureRect.new()
	_tl_tex_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tl_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_tl_tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex_bg.add_child(_tl_tex_rect)

	_tl_scrubber = HSlider.new()
	_tl_scrubber.min_value = 0
	_tl_scrubber.max_value = 0
	_tl_scrubber.step = 1
	_tl_scrubber.value_changed.connect(func(v: float):
		_tl_index = int(v)
		_show_tl_frame(_tl_index)
	)
	vbox.add_child(_tl_scrubber)

	var ctrl_row := HBoxContainer.new()
	ctrl_row.add_theme_constant_override("separation", 8)
	vbox.add_child(ctrl_row)

	_tl_play_btn = Button.new()
	_tl_play_btn.text = "Play"
	_tl_play_btn.custom_minimum_size = Vector2(72, 34)
	_tl_play_btn.pressed.connect(_toggle_tl_play)
	ctrl_row.add_child(_tl_play_btn)

	_tl_frame_label = Label.new()
	_tl_frame_label.text = "0 / 0"
	_tl_frame_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tl_frame_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_row.add_child(_tl_frame_label)

	_tl_speed_option = OptionButton.new()
	_tl_speed_option.add_item("0.5x", 0)
	_tl_speed_option.add_item("1x", 1)
	_tl_speed_option.add_item("2x", 2)
	_tl_speed_option.selected = 1
	_tl_speed_option.item_selected.connect(func(idx: int):
		var fps := 12.0 if idx == 0 else (40.0 if idx == 2 else 24.0)
		_tl_timer.wait_time = 1.0 / fps
	)
	ctrl_row.add_child(_tl_speed_option)

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 8)
	vbox.add_child(bottom_row)

	_tl_turntable_check = CheckButton.new()
	_tl_turntable_check.text = "Turntable Spin"
	_tl_turntable_check.button_pressed = true
	_tl_turntable_check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tl_turntable_check.toggled.connect(func(on: bool):
		if _timelapse:
			_timelapse.turntable_enabled = on
	)
	bottom_row.add_child(_tl_turntable_check)

	var export_btn := Button.new()
	export_btn.text = "Export Frames"
	export_btn.pressed.connect(_export_timelapse_frames)
	bottom_row.add_child(export_btn)

	$UI.add_child(_tl_modal)


func _open_timelapse_modal() -> void:
	if _tl_modal == null or _timelapse == null:
		return
	var count := _timelapse.get_frame_count()
	_tl_scrubber.max_value = maxi(count - 1, 0)
	_tl_index = 0
	_tl_scrubber.set_value_no_signal(0)
	_show_tl_frame(0)
	_tl_playing = count > 1
	_tl_play_btn.text = "Pause" if _tl_playing else "Play"
	if _tl_playing:
		_tl_timer.start()
	else:
		_tl_timer.stop()
	_fade_in_control(_tl_modal, 0.14)


func _toggle_tl_play() -> void:
	if _timelapse == null or _timelapse.get_frame_count() <= 1:
		return
	_tl_playing = not _tl_playing
	_tl_play_btn.text = "Pause" if _tl_playing else "Play"
	if _tl_playing:
		_tl_timer.start()
	else:
		_tl_timer.stop()


func _on_tl_tick() -> void:
	if _timelapse == null or _timelapse.get_frame_count() == 0:
		return
	_tl_index = (_tl_index + 1) % _timelapse.get_frame_count()
	_tl_scrubber.set_value_no_signal(_tl_index)
	_show_tl_frame(_tl_index)


func _show_tl_frame(idx: int) -> void:
	if _timelapse == null:
		return
	var count := _timelapse.get_frame_count()
	if count == 0:
		_tl_tex_rect.texture = null
		_tl_frame_label.text = "No frames yet"
		return
	_tl_tex_rect.texture = _timelapse.get_frame_texture(idx)
	_tl_frame_label.text = "%d / %d" % [idx + 1, count]


func _export_timelapse_frames() -> void:
	if _timelapse == null or _timelapse.get_frame_count() == 0:
		_show_export_notice("Time-Lapse Empty", "Draw a few strokes first to record frames.")
		return
	var base_dir := OS.get_system_dir(OS.SYSTEM_DIR_PICTURES)
	if base_dir.is_empty():
		base_dir = "user://"
	var folder_name := "brush3d_timelapse_%s_%d" % [ProjectStorage.sanitize_id(_active_project_name), Time.get_unix_time_from_system()]
	var out_dir := base_dir.path_join(folder_name)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var frames := _timelapse.get_frames()
	for i in range(frames.size()):
		var f := FileAccess.open(out_dir.path_join("frame_%04d.jpg" % i), FileAccess.WRITE)
		if f:
			f.store_buffer(frames[i])
			f.close()
	_show_export_notice("Time-Lapse Exported", "Saved %d frames to:\n%s" % [frames.size(), out_dir])


func _show_loading_screen(title: String, step: String, pct: float) -> void:
	if _loading_overlay == null:
		return
	_loading_overlay.modulate.a = 1.0
	_loading_overlay.visible = true
	_loading_title_label.text = title
	_update_loading_screen(step, pct)


func _update_loading_screen(step: String, pct: float) -> void:
	if _loading_overlay == null:
		return
	_loading_step_label.text = step
	_loading_progress.value = clampf(pct, 0.0, 100.0)
	_loading_percent_label.text = "%d%%" % int(round(_loading_progress.value))


func _hide_loading_screen() -> void:
	if _loading_overlay == null or not _loading_overlay.visible:
		return
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_CUBIC)
	tw.set_ease(Tween.EASE_OUT)
	tw.tween_property(_loading_overlay, "modulate:a", 0.0, 0.18)
	tw.tween_callback(func(): _loading_overlay.visible = false)


func _open_android_import_modal() -> void:
	var port := _web_import_server.start_server(8765)
	if port > 0:
		_import_lan_label.text = "Or from PC on same Wi-Fi:\n%s" % _web_import_server.get_lan_url()
		_import_status_label.text = "Server ready on port %d" % port
	else:
		_import_lan_label.text = "Local web server unavailable"
		_import_status_label.text = "You can still paste a URL below."
	_fade_in_control(_import_modal, 0.14)


func _on_download_url_pressed() -> void:
	var url := _import_url_input.text.strip_edges()
	if url.is_empty() or not (url.begins_with("http://") or url.begins_with("https://")):
		_import_status_label.text = "Enter a valid http:// or https:// URL."
		return
	DirAccess.make_dir_recursive_absolute("user://imports")
	var fname := url.get_file().split("?")[0].validate_filename()
	if fname.is_empty():
		fname = "downloaded_%d.glb" % Time.get_unix_time_from_system()
	_http_target_path = "user://imports/%s" % fname
	_http_request.download_file = _http_target_path
	var err := _http_request.request(url)
	if err != OK:
		_import_status_label.text = "Request failed (error %d)" % err
	else:
		_import_status_label.text = "Downloading..."


func _on_http_import_completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		_import_status_label.text = "Download failed (code %d)" % response_code
		return
	_web_import_server.stop_server()
	_import_modal.visible = false
	_on_file_selected(_http_target_path)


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
	_show_loading_screen("Loading %s" % kind.capitalize(), "Generating sample mesh...", 30.0)
	await get_tree().process_frame
	_active_project_id = ProjectStorage.generate_id(kind)
	_active_project_name = kind.capitalize()
	_project_dirty = true
	_update_loading_screen("Building UV charts & 3D texel cache...", 70.0)
	await get_tree().process_frame
	var model := ModelImporter.create_sample_model(kind)
	_set_active_model(model, _active_project_name, _active_tex_size)
	if _timelapse:
		_timelapse.clear_frames()
		_timelapse.capture_frame()
	_auto_save_timer.start()
	_update_loading_screen("Opening editor...", 100.0)
	await get_tree().process_frame
	_hide_loading_screen()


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
		var decoded_name := path.uri_decode().get_file().get_basename()
		if decoded_name.is_empty() or decoded_name.contains(":"):
			decoded_name = "Model_%d" % Time.get_unix_time_from_system()
		_show_loading_screen("Loading %s" % decoded_name, "Importing 3D model...", 20.0)
		await get_tree().process_frame

		var res := ModelImporter.import_model(path)
		if not res["ok"]:
			_hide_loading_screen()
			status_label.text = res["error"]
			_show_export_notice("Import Failed", res["error"])
			return

		_active_project_id = ProjectStorage.generate_id(decoded_name)
		_active_project_name = decoded_name
		_project_dirty = true

		_update_loading_screen("Packing UV charts & building texel cache (%dx%d)..." % [_active_tex_size, _active_tex_size], 65.0)
		await get_tree().process_frame

		_show_editor_ui()
		_set_active_model(res["node"], _active_project_name, _active_tex_size)
		if _timelapse:
			_timelapse.clear_frames()
			_timelapse.capture_frame()
		_auto_save_timer.start()

		_update_loading_screen("Opening editor...", 100.0)
		await get_tree().process_frame
		_hide_loading_screen()
	elif not _pending_sample_kind.is_empty():
		var kind := _pending_sample_kind
		_pending_sample_kind = ""
		_show_loading_screen("Creating %s" % kind.capitalize(), "Generating 3D mesh...", 30.0)
		await get_tree().process_frame

		_active_project_id = ProjectStorage.generate_id(kind)
		_active_project_name = kind.capitalize()
		_project_dirty = true

		_update_loading_screen("Building UV charts & texel cache (%dx%d)..." % [_active_tex_size, _active_tex_size], 70.0)
		await get_tree().process_frame

		_show_editor_ui()
		var model := ModelImporter.create_sample_model(kind)
		_set_active_model(model, _active_project_name, _active_tex_size)
		if _timelapse:
			_timelapse.clear_frames()
			_timelapse.capture_frame()
		_auto_save_timer.start()

		_update_loading_screen("Opening editor...", 100.0)
		await get_tree().process_frame
		_hide_loading_screen()


func _set_active_model(model: Node3D, display_name: String, tex_size: int = 0, preserve_existing_uvs: bool = false) -> void:
	for child in model_container.get_children():
		model_container.remove_child(child)
		child.queue_free()
	_current_model = null

	_current_model = model
	model_container.add_child(_current_model)
	ModelImporter.prepare_and_normalize_model(_current_model)
	paint_canvas.setup_model(_current_model, tex_size, preserve_existing_uvs)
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

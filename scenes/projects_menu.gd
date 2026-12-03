class_name ProjectsMenu
extends PanelContainer

## Dedicated Projects Gallery / Home Menu scene.
## Emits signals for opening, creating, importing, and deleting projects.

signal open_project_requested(project_id: String)
signal new_sample_requested(kind: String)
signal import_requested
signal delete_project_requested(project_id: String, project_name: String)

@onready var count_label: Label = $Margin/VBox/Header/CountPill/CountLabel
@onready var home_import_btn: Button = $Margin/VBox/CreateCard/CreateScroll/CreateRow/HomeImportBtn
@onready var home_sphere_btn: Button = $Margin/VBox/CreateCard/CreateScroll/CreateRow/HomeSphereBtn
@onready var home_cube_btn: Button = $Margin/VBox/CreateCard/CreateScroll/CreateRow/HomeCubeBtn
@onready var home_torus_btn: Button = $Margin/VBox/CreateCard/CreateScroll/CreateRow/HomeTorusBtn
@onready var search_input: LineEdit = $Margin/VBox/SearchRow/SearchInput
@onready var projects_grid: GridContainer = $Margin/VBox/HomeScroll/ProjectsGrid
@onready var empty_state: PanelContainer = $Margin/VBox/HomeScroll/EmptyState

var _all_projects: Array[Dictionary] = []


func _ready() -> void:
	_apply_styles()
	home_import_btn.pressed.connect(func(): import_requested.emit())
	home_sphere_btn.pressed.connect(func(): new_sample_requested.emit("sphere"))
	home_cube_btn.pressed.connect(func(): new_sample_requested.emit("cube"))
	home_torus_btn.pressed.connect(func(): new_sample_requested.emit("torus"))

	var home_frame_btn := Button.new()
	home_frame_btn.name = "HomeFrameBtn"
	home_frame_btn.text = "Frame"
	home_frame_btn.custom_minimum_size = home_torus_btn.custom_minimum_size
	home_frame_btn.size_flags_vertical = home_torus_btn.size_flags_vertical
	home_frame_btn.pressed.connect(func(): new_sample_requested.emit("frame"))
	home_torus_btn.get_parent().add_child(home_frame_btn)

	search_input.text_changed.connect(func(_t: String): _render_grid())


func _apply_styles() -> void:
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color(0.055, 0.062, 0.085, 1.0)
	add_theme_stylebox_override("panel", bg_sb)

	var cta_sb := StyleBoxFlat.new()
	cta_sb.bg_color = Color(0.24, 0.55, 0.98, 1.0)
	cta_sb.corner_radius_top_left = 10
	cta_sb.corner_radius_top_right = 10
	cta_sb.corner_radius_bottom_left = 10
	cta_sb.corner_radius_bottom_right = 10
	cta_sb.content_margin_left = 12.0
	cta_sb.content_margin_right = 12.0

	var cta_hover := cta_sb.duplicate()
	cta_hover.bg_color = Color(0.34, 0.63, 1.0, 1.0)

	home_import_btn.add_theme_stylebox_override("normal", cta_sb)
	home_import_btn.add_theme_stylebox_override("hover", cta_hover)
	home_import_btn.add_theme_stylebox_override("pressed", cta_hover)


func update_columns(viewport_width: float) -> void:
	if projects_grid == null:
		return
	if viewport_width < 600.0:
		projects_grid.columns = 2
	elif viewport_width < 960.0:
		projects_grid.columns = 3
	else:
		projects_grid.columns = 4


func refresh_projects() -> void:
	_all_projects = ProjectStorage.list_projects()
	var n := _all_projects.size()
	count_label.text = "%d Project" % n if n == 1 else "%d Projects" % n
	_render_grid()


func _render_grid() -> void:
	for child in projects_grid.get_children():
		child.queue_free()

	var query := search_input.text.strip_edges().to_lower()
	var filtered: Array[Dictionary] = []
	for p in _all_projects:
		if query.is_empty() or str(p["name"]).to_lower().contains(query):
			filtered.append(p)

	if filtered.is_empty():
		empty_state.visible = true
		projects_grid.visible = false
		return

	empty_state.visible = false
	projects_grid.visible = true

	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = Color(0.105, 0.118, 0.155, 1.0)
	card_sb.border_width_left = 1
	card_sb.border_width_top = 1
	card_sb.border_width_right = 1
	card_sb.border_width_bottom = 1
	card_sb.border_color = Color(1, 1, 1, 0.10)
	card_sb.corner_radius_top_left = 14
	card_sb.corner_radius_top_right = 14
	card_sb.corner_radius_bottom_left = 14
	card_sb.corner_radius_bottom_right = 14
	card_sb.content_margin_left = 10.0
	card_sb.content_margin_right = 10.0
	card_sb.content_margin_top = 10.0
	card_sb.content_margin_bottom = 10.0

	var thumb_bg_sb := StyleBoxFlat.new()
	thumb_bg_sb.bg_color = Color(0.055, 0.065, 0.09, 1.0)
	thumb_bg_sb.corner_radius_top_left = 10
	thumb_bg_sb.corner_radius_top_right = 10
	thumb_bg_sb.corner_radius_bottom_left = 10
	thumb_bg_sb.corner_radius_bottom_right = 10

	var accent_sb := StyleBoxFlat.new()
	accent_sb.bg_color = Color(0.24, 0.55, 0.98, 1.0)
	accent_sb.corner_radius_top_left = 9
	accent_sb.corner_radius_top_right = 9
	accent_sb.corner_radius_bottom_left = 9
	accent_sb.corner_radius_bottom_right = 9

	var del_sb := StyleBoxFlat.new()
	del_sb.bg_color = Color(0.24, 0.14, 0.16, 0.95)
	del_sb.corner_radius_top_left = 9
	del_sb.corner_radius_top_right = 9
	del_sb.corner_radius_bottom_left = 9
	del_sb.corner_radius_bottom_right = 9

	var now_sec := int(Time.get_unix_time_from_system())

	for proj in filtered:
		var p_id: String = proj["id"]
		var p_name: String = str(proj["name"])

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(160, 234)
		card.add_theme_stylebox_override("panel", card_sb)

		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 8)
		card.add_child(vbox)

		var thumb_frame := PanelContainer.new()
		thumb_frame.custom_minimum_size = Vector2(0, 128)
		thumb_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
		thumb_frame.add_theme_stylebox_override("panel", thumb_bg_sb)
		thumb_frame.mouse_filter = Control.MOUSE_FILTER_STOP
		thumb_frame.gui_input.connect(func(ev: InputEvent):
			if (ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and (ev as InputEventMouseButton).pressed) or (ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed):
				open_project_requested.emit(p_id)
		)
		vbox.add_child(thumb_frame)

		var thumb_rect := TextureRect.new()
		thumb_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if proj["thumb"] != null:
			thumb_rect.texture = proj["thumb"]
		thumb_frame.add_child(thumb_rect)

		var name_lbl := Label.new()
		name_lbl.text = p_name
		name_lbl.add_theme_font_size_override("font_size", 14)
		name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		vbox.add_child(name_lbl)

		var meta_row := HBoxContainer.new()
		vbox.add_child(meta_row)

		var time_lbl := Label.new()
		time_lbl.text = _format_time_ago(now_sec, int(proj["updated_at"]))
		time_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		time_lbl.add_theme_font_size_override("font_size", 11)
		time_lbl.modulate = Color(0.62, 0.66, 0.74)
		meta_row.add_child(time_lbl)

		var tex_sz: int = int(proj.get("tex_size", 0))
		if tex_sz > 0:
			var res_lbl := Label.new()
			res_lbl.text = "%dpx" % tex_sz
			res_lbl.add_theme_font_size_override("font_size", 10)
			res_lbl.modulate = Color(0.45, 0.72, 1.0)
			meta_row.add_child(res_lbl)

		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 6)
		vbox.add_child(btn_row)

		var open_b := Button.new()
		open_b.text = "Open"
		open_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		open_b.custom_minimum_size = Vector2(0, 34)
		open_b.add_theme_stylebox_override("normal", accent_sb)
		open_b.pressed.connect(func(): open_project_requested.emit(p_id))
		btn_row.add_child(open_b)

		var del_b := Button.new()
		del_b.text = "Del"
		del_b.custom_minimum_size = Vector2(48, 34)
		del_b.add_theme_stylebox_override("normal", del_sb)
		del_b.pressed.connect(func(): delete_project_requested.emit(p_id, p_name))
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

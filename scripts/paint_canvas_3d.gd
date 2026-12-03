class_name PaintCanvas3D
extends Node3D

## Manages 3D raycast painting on any imported MeshInstance3D hierarchy.
## Uses a 3D spatial grid, normal culling, and batched texture updates for smooth mobile performance.

signal stroke_started
signal stroke_progressed
signal model_hovered(hitting: bool)
signal history_changed
signal parts_changed
signal part_selected(target_idx: int, part_idx: int)

const GRID_CELL_SIZE := 0.22
const DEFAULT_BASE_COLOR := Color(0.92, 0.92, 0.94, 1.0)
const FILL_COLOR_TOLERANCE := 0.22

var TEX_SIZE: int = 512 if (OS.has_feature("mobile") or OS.has_feature("android")) else 1024
var MAX_UNDO_STEPS: int = 10 if (OS.has_feature("mobile") or OS.has_feature("android")) else 15

@export var brush_radius: float = 0.12
@export var brush_color: Color = Color(0.92, 0.25, 0.25, 1.0)
@export var brush_hardness: float = 0.65
@export var brush_opacity: float = 1.0
@export var is_eraser: bool = false
@export var mirror_x: bool = false
@export var mirror_y: bool = false
@export var mirror_z: bool = false
@export var use_nearest_filter: bool = true

var _targets: Array[Dictionary] = []
var _colliders: Dictionary = {} # collider_id -> target_index
var _has_last_hit := false
var _last_hit_pos := Vector3.ZERO
var _last_hit_normal := Vector3.UP
var _prev_mid_pos := Vector3.ZERO
var _has_mid := false
var _smooth_screen_pos := Vector2.ZERO
var _cursor_mesh: MeshInstance3D
var _outline_mesh: MeshInstance3D
var _selected_target_idx: int = -1
var _selected_part_idx: int = -1
var _visit_stamp := 0
var _visited_tris := PackedInt32Array()

var _undo_stack: Array[Array] = []
var _redo_stack: Array[Array] = []
var _pending_before: Array[Image] = []
var _stroke_modified_targets: Dictionary = {} # target_idx -> true


func _ready() -> void:
	_create_cursor()
	_create_outline_mesh()


func _create_outline_mesh() -> void:
	_outline_mesh = MeshInstance3D.new()
	_outline_mesh.name = "PartOutlineMesh"
	_outline_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var outline_mat := StandardMaterial3D.new()
	outline_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline_mat.albedo_color = Color(0.24, 0.55, 0.98, 1.0)
	outline_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	outline_mat.grow = true
	outline_mat.grow_amount = 0.024

	var tint_mat := StandardMaterial3D.new()
	tint_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tint_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint_mat.albedo_color = Color(0.24, 0.58, 1.0, 0.36)
	tint_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tint_mat.grow = true
	tint_mat.grow_amount = 0.004
	tint_mat.no_depth_test = false
	outline_mat.next_pass = tint_mat

	_outline_mesh.material_override = outline_mat
	_outline_mesh.visible = false
	add_child(_outline_mesh)


func _create_cursor() -> void:
	_cursor_mesh = MeshInstance3D.new()
	_cursor_mesh.name = "BrushCursor3D"
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 24
	sphere.rings = 12
	_cursor_mesh.mesh = sphere

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(brush_color.r, brush_color.g, brush_color.b, 0.35)
	mat.no_depth_test = false
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_cursor_mesh.material_override = mat
	_cursor_mesh.visible = false
	add_child(_cursor_mesh)


func set_brush_color(c: Color) -> void:
	brush_color = c
	_update_cursor_color()


func set_brush_radius(r: float) -> void:
	brush_radius = clampf(r, 0.003, 0.6)
	if _cursor_mesh:
		_cursor_mesh.scale = Vector3.ONE * brush_radius


func set_brush_opacity(o: float) -> void:
	brush_opacity = clampf(o, 0.05, 1.0)


func set_brush_hardness(h: float) -> void:
	brush_hardness = clampf(h, 0.05, 0.98)


func set_eraser(enabled: bool) -> void:
	is_eraser = enabled
	_update_cursor_color()


func set_mirror(axis: String, enabled: bool) -> void:
	match axis:
		"x": mirror_x = enabled
		"y": mirror_y = enabled
		"z": mirror_z = enabled


func set_texture_filter_mode(nearest: bool) -> void:
	use_nearest_filter = nearest
	var mode := BaseMaterial3D.TEXTURE_FILTER_NEAREST if nearest else BaseMaterial3D.TEXTURE_FILTER_LINEAR
	for t in _targets:
		var mi: MeshInstance3D = t["mesh_instance"]
		if mi and mi.material_override is StandardMaterial3D:
			(mi.material_override as StandardMaterial3D).texture_filter = mode


func get_base_images() -> Array[Image]:
	var out: Array[Image] = []
	for t in _targets:
		out.append((t["base_image"] as Image).duplicate())
	return out


func get_painted_images() -> Array[Image]:
	var out: Array[Image] = []
	for t in _targets:
		out.append((t["image"] as Image).duplicate())
	return out


func set_base_images(imgs: Array[Image]) -> void:
	for i in range(mini(imgs.size(), _targets.size())):
		if imgs[i] != null:
			var src := imgs[i].duplicate()
			if src.is_compressed():
				src.decompress()
			if src.get_format() != Image.FORMAT_RGBA8:
				src.convert(Image.FORMAT_RGBA8)
			if src.get_width() != TEX_SIZE or src.get_height() != TEX_SIZE:
				src.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_NEAREST)
			(_targets[i]["base_image"] as Image).copy_from(src)


func set_painted_images(imgs: Array[Image]) -> void:
	for i in range(mini(imgs.size(), _targets.size())):
		if imgs[i] != null and not imgs[i].is_empty():
			var src := imgs[i].duplicate()
			if src.is_compressed():
				src.decompress()
			if src.get_format() != Image.FORMAT_RGBA8:
				src.convert(Image.FORMAT_RGBA8)
			if src.get_width() != TEX_SIZE or src.get_height() != TEX_SIZE:
				src.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_NEAREST)
			var dst_img: Image = _targets[i]["image"]
			dst_img.copy_from(src)
			(_targets[i]["texture"] as ImageTexture).update(dst_img)
			(_targets[i]["tri_mixed"] as PackedByteArray).fill(1)


func _update_cursor_color() -> void:
	if _cursor_mesh and _cursor_mesh.material_override is StandardMaterial3D:
		var mat := _cursor_mesh.material_override as StandardMaterial3D
		var c := Color(0.95, 0.95, 0.98) if is_eraser else brush_color
		mat.albedo_color = Color(c.r, c.g, c.b, 0.35)


func can_undo() -> bool:
	return not _undo_stack.is_empty()


func can_redo() -> bool:
	return not _redo_stack.is_empty()


func undo() -> bool:
	if _undo_stack.is_empty():
		return false
	var step: Array = _undo_stack.pop_back()
	var redo_entry: Array = []
	for item in step:
		var idx: int = item["idx"]
		var prev_img: Image = item["image"]
		if idx >= 0 and idx < _targets.size():
			var curr_img: Image = _targets[idx]["image"]
			redo_entry.append({"idx": idx, "image": curr_img.duplicate()})
			curr_img.copy_from(prev_img)
			(_targets[idx]["texture"] as ImageTexture).update(curr_img)
			(_targets[idx]["tri_mixed"] as PackedByteArray).fill(1)
	_redo_stack.append(redo_entry)
	history_changed.emit()
	return true


func redo() -> bool:
	if _redo_stack.is_empty():
		return false
	var step: Array = _redo_stack.pop_back()
	var undo_entry: Array = []
	for item in step:
		var idx: int = item["idx"]
		var next_img: Image = item["image"]
		if idx >= 0 and idx < _targets.size():
			var curr_img: Image = _targets[idx]["image"]
			undo_entry.append({"idx": idx, "image": curr_img.duplicate()})
			curr_img.copy_from(next_img)
			(_targets[idx]["texture"] as ImageTexture).update(curr_img)
			(_targets[idx]["tri_mixed"] as PackedByteArray).fill(1)
	_undo_stack.append(undo_entry)
	history_changed.emit()
	return true


func clear_paint() -> void:
	var undo_entry: Array = []
	for idx in range(_targets.size()):
		var target := _targets[idx]
		var base_img: Image = target["base_image"]
		var img: Image = target["image"]
		undo_entry.append({"idx": idx, "image": img.duplicate()})
		img.copy_from(base_img)
		var tex: ImageTexture = target["texture"]
		tex.update(img)
		if target["has_base_tex"]:
			(target["tri_mixed"] as PackedByteArray).fill(1)
		else:
			(target["tri_mixed"] as PackedByteArray).fill(0)
			var cols: PackedColorArray = target["tri_solid_color"]
			cols.fill(DEFAULT_BASE_COLOR)
	if not undo_entry.is_empty():
		_push_undo_entry(undo_entry)


func _push_undo_entry(entry: Array) -> void:
	_undo_stack.append(entry)
	if _undo_stack.size() > MAX_UNDO_STEPS:
		_undo_stack.pop_front()
	_redo_stack.clear()
	history_changed.emit()


func setup_model(model_root: Node3D, custom_tex_size: int = 0, preserve_existing_uvs: bool = false) -> void:
	if custom_tex_size > 0:
		TEX_SIZE = clampi(custom_tex_size, 128, 2048)
	else:
		TEX_SIZE = 512 if (OS.has_feature("mobile") or OS.has_feature("android")) else 1024

	_targets.clear()
	_colliders.clear()
	_undo_stack.clear()
	_redo_stack.clear()
	_pending_before.clear()
	_stroke_modified_targets.clear()
	_has_last_hit = false
	_selected_target_idx = -1
	_selected_part_idx = -1
	if _outline_mesh:
		_outline_mesh.visible = false
	if _cursor_mesh:
		_cursor_mesh.visible = false
	history_changed.emit()

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(model_root, meshes)

	var max_tris := 0

	for mi in meshes:
		if mi.mesh == null:
			continue

		var existing_tex := _extract_existing_albedo_texture(mi)
		var old_mesh := mi.mesh
		var rebuilt_atlas := false
		if not preserve_existing_uvs:
			rebuilt_atlas = (existing_tex == null) or ModelImporter._mesh_needs_atlas_uvs(old_mesh, TEX_SIZE)
			# Force non-overlapping atlas UVs when untextured or when existing UVs overlap/are invalid
			mi.mesh = ModelImporter.ensure_uvs_on_mesh(old_mesh, existing_tex == null, TEX_SIZE)

		# Create collision for raycasting
		var body := StaticBody3D.new()
		body.name = "PaintCollider"
		var col_shape := CollisionShape3D.new()
		var trimesh := mi.mesh.create_trimesh_shape()
		if trimesh == null:
			continue
		trimesh.backface_collision = true
		col_shape.shape = trimesh
		body.add_child(col_shape)
		mi.add_child(body)

		# Prepare paintable image & texture
		var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_RGBA8)
		if existing_tex != null:
			var src_img := existing_tex.get_image()
			if src_img != null and not src_img.is_empty():
				src_img = src_img.duplicate()
				if src_img.is_compressed():
					src_img.decompress()
				src_img.convert(Image.FORMAT_RGBA8)
				if rebuilt_atlas:
					img = ModelImporter.bake_texture_to_atlas(old_mesh, mi.mesh, src_img, TEX_SIZE)
				else:
					src_img.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_NEAREST)
					img.copy_from(src_img)
			else:
				img.fill(DEFAULT_BASE_COLOR)
		else:
			img.fill(DEFAULT_BASE_COLOR)

		var base_img := img.duplicate()
		var tex := ImageTexture.create_from_image(img)

		var mat := StandardMaterial3D.new()
		mat.albedo_texture = tex
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if use_nearest_filter else BaseMaterial3D.TEXTURE_FILTER_LINEAR
		mat.roughness = 0.72
		mat.metallic = 0.05
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mi.material_override = mat

		# Build world-space triangle cache + spatial grid
		var tris := _build_triangle_cache(mi)
		max_tris = maxi(max_tris, tris.size())
		var grid: Dictionary = {}
		var model_aabb := AABB()

		if not tris.is_empty():
			model_aabb = tris[0]["aabb"]
			for ti in range(tris.size()):
				var tri_aabb: AABB = tris[ti]["aabb"]
				model_aabb = model_aabb.merge(tri_aabb)
				var min_cell := _pos_to_cell(tri_aabb.position)
				var max_cell := _pos_to_cell(tri_aabb.end)
				for gx in range(min_cell.x, max_cell.x + 1):
					for gy in range(min_cell.y, max_cell.y + 1):
						for gz in range(min_cell.z, max_cell.z + 1):
							var key := Vector3i(gx, gy, gz)
							if not grid.has(key):
								grid[key] = []
							(grid[key] as Array).append(ti)

		var tri_visible := PackedByteArray()
		tri_visible.resize(tris.size())
		tri_visible.fill(1)

		var tri_mixed := PackedByteArray()
		tri_mixed.resize(tris.size())
		tri_mixed.fill(1 if existing_tex != null else 0)

		var tri_solid_color := PackedColorArray()
		tri_solid_color.resize(tris.size())
		tri_solid_color.fill(DEFAULT_BASE_COLOR)

		var proj_cache := _build_proj_cache(tris, TEX_SIZE)

		var target_idx := _targets.size()
		var target_dict := {
			"mesh_instance": mi,
			"full_mesh": mi.mesh,
			"col_shape": col_shape,
			"image": img,
			"base_image": base_img,
			"has_base_tex": existing_tex != null,
			"texture": tex,
			"triangles": tris,
			"tri_visible": tri_visible,
			"tri_mixed": tri_mixed,
			"tri_solid_color": tri_solid_color,
			"owner_tri": proj_cache["owner_tri"],
			"texel_pos": proj_cache["texel_pos"],
			"tri_texels": proj_cache["tri_texels"],
			"bleed_map": proj_cache["bleed_map"],
			"grid": grid,
			"aabb": model_aabb,
			"dirty": false
		}
		_targets.append(target_dict)
		_colliders[body.get_instance_id()] = target_idx
		_ensure_islands_built(target_dict, mi.name)

	_visited_tris.resize(max_tris)
	_visited_tris.fill(0)
	parts_changed.emit()


static func _pos_to_cell(p: Vector3) -> Vector3i:
	return Vector3i(
		int(floor(p.x / GRID_CELL_SIZE)),
		int(floor(p.y / GRID_CELL_SIZE)),
		int(floor(p.z / GRID_CELL_SIZE))
	)


func _extract_existing_albedo_texture(mi: MeshInstance3D) -> Texture2D:
	if mi.material_override is StandardMaterial3D:
		return (mi.material_override as StandardMaterial3D).albedo_texture
	if mi.mesh != null and mi.mesh.get_surface_count() > 0:
		var mat := mi.mesh.surface_get_material(0)
		if mat is StandardMaterial3D:
			return (mat as StandardMaterial3D).albedo_texture
	return null


func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		_collect_meshes(child, out)


func _build_triangle_cache(mi: MeshInstance3D) -> Array[Dictionary]:
	var tris: Array[Dictionary] = []
	var mesh := mi.mesh
	var world_xform := mi.global_transform

	for surf_idx in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surf_idx)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices = arrays[Mesh.ARRAY_INDEX]

		if verts.is_empty() or uvs.is_empty():
			continue

		if indices != null and indices.size() > 0:
			for i in range(0, indices.size() - 2, 3):
				var i0: int = indices[i]
				var i1: int = indices[i + 1]
				var i2: int = indices[i + 2]
				_add_tri(tris, world_xform * verts[i0], world_xform * verts[i1], world_xform * verts[i2], uvs[i0], uvs[i1], uvs[i2])
		else:
			for i in range(0, verts.size() - 2, 3):
				_add_tri(tris, world_xform * verts[i], world_xform * verts[i + 1], world_xform * verts[i + 2], uvs[i], uvs[i + 1], uvs[i + 2])

	return tris


func _add_tri(tris: Array[Dictionary], v0: Vector3, v1: Vector3, v2: Vector3, uv0: Vector2, uv1: Vector2, uv2: Vector2) -> void:
	var aabb := AABB(v0, Vector3.ZERO).expand(v1).expand(v2)
	# Godot front faces are clockwise, so (v2 - v0) x (v1 - v0) points outward
	var n := (v2 - v0).cross(v1 - v0).normalized()
	if n.length_squared() < 1e-6:
		n = Vector3.UP
	tris.append({
		"v0": v0, "v1": v1, "v2": v2,
		"uv0": uv0, "uv1": uv1, "uv2": uv2,
		"normal": n,
		"aabb": aabb
	})


func raycast_model(camera: Camera3D, screen_pos: Vector2) -> Dictionary:
	if camera == null or get_world_3d() == null:
		return {}
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 100.0)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return {}
	var col = result.get("collider")
	if col == null or not _colliders.has(col.get_instance_id()):
		return {}
	return result


func update_cursor(camera: Camera3D, screen_pos: Vector2, show_cursor: bool) -> bool:
	if not show_cursor:
		if _cursor_mesh:
			_cursor_mesh.visible = false
		return false

	var hit := raycast_model(camera, screen_pos)
	if hit.is_empty():
		if _cursor_mesh:
			_cursor_mesh.visible = false
		model_hovered.emit(false)
		return false

	if _cursor_mesh:
		_cursor_mesh.global_position = hit["position"]
		_cursor_mesh.scale = Vector3.ONE * brush_radius
		_cursor_mesh.visible = true
	model_hovered.emit(true)
	return true


func end_stroke() -> void:
	_has_last_hit = false
	_has_mid = false
	if not _stroke_modified_targets.is_empty():
		var undo_entry: Array = []
		for idx_val in _stroke_modified_targets.keys():
			var idx: int = idx_val
			if idx < _pending_before.size() and _pending_before[idx] != null:
				undo_entry.append({"idx": idx, "image": _pending_before[idx]})
		if not undo_entry.is_empty():
			_push_undo_entry(undo_entry)
	_stroke_modified_targets.clear()
	_pending_before.clear()


func _ensure_before_snapshot(target_idx: int) -> void:
	if _pending_before.size() != _targets.size():
		_pending_before.resize(_targets.size())
	if _pending_before[target_idx] == null:
		var img: Image = _targets[target_idx]["image"]
		_pending_before[target_idx] = img.duplicate()
	_stroke_modified_targets[target_idx] = true


func paint_at_screen_pos(camera: Camera3D, screen_pos: Vector2, is_continuation: bool) -> bool:
	var sample_pos := screen_pos
	if is_continuation and _has_last_hit:
		_smooth_screen_pos = _smooth_screen_pos.lerp(screen_pos, 0.68)
		sample_pos = _smooth_screen_pos
	else:
		_smooth_screen_pos = screen_pos

	var hit := raycast_model(camera, sample_pos)
	if hit.is_empty():
		_has_last_hit = false
		_has_mid = false
		if _cursor_mesh:
			_cursor_mesh.visible = false
		return false

	var hit_pos: Vector3 = hit["position"]
	var hit_normal: Vector3 = hit["normal"]
	var view_dir := (hit_pos - camera.global_position).normalized()
	if _cursor_mesh:
		_cursor_mesh.global_position = hit_pos
		_cursor_mesh.scale = Vector3.ONE * brush_radius
		_cursor_mesh.visible = true

	for target in _targets:
		target["dirty"] = false

	if not is_continuation or not _has_last_hit:
		stroke_started.emit()
		_dab_symmetrical(hit_pos, view_dir, hit_normal)
		_prev_mid_pos = hit_pos
		_has_mid = true
	else:
		var jump_dist := hit_pos.distance_to(_last_hit_pos)
		if jump_dist > maxf(brush_radius * 6.0, 0.35):
			_dab_symmetrical(hit_pos, view_dir, hit_normal)
			_prev_mid_pos = hit_pos
			_has_mid = true
		else:
			var mid := (_last_hit_pos + hit_pos) * 0.5
			var start_p := _prev_mid_pos if _has_mid else _last_hit_pos
			var curve_len := start_p.distance_to(_last_hit_pos) + _last_hit_pos.distance_to(mid)
			var step := maxf(brush_radius * 0.32, 0.0015)
			if curve_len > step:
				var max_steps := 20 if (OS.has_feature("mobile") or OS.has_feature("android")) else 32
				var steps := mini(int(ceil(curve_len / step)), max_steps)
				for s in range(1, steps + 1):
					var t := float(s) / float(steps)
					var omt := 1.0 - t
					# Quadratic Bezier: B(t) = (1-t)^2 * start + 2(1-t)t * ctrl + t^2 * end
					var p_curve := start_p * (omt * omt) + _last_hit_pos * (2.0 * omt * t) + mid * (t * t)
					var n_curve := _last_hit_normal.lerp(hit_normal, t).normalized()
					var v_curve := (p_curve - camera.global_position).normalized()
					_dab_symmetrical(p_curve, v_curve, n_curve)
			else:
				var v_mid := (mid - camera.global_position).normalized()
				_dab_symmetrical(mid, v_mid, hit_normal)
			_prev_mid_pos = mid
			_has_mid = true

	# Batch GPU texture upload once per frame
	var any_dirty := false
	for target in _targets:
		if target["dirty"]:
			var tex: ImageTexture = target["texture"]
			tex.update(target["image"])
			target["dirty"] = false
			any_dirty = true

	if any_dirty and is_continuation:
		stroke_progressed.emit()

	_last_hit_pos = hit_pos
	_last_hit_normal = hit_normal
	_has_last_hit = true
	return true


func _dab_sphere(center: Vector3, view_dir: Vector3, hit_normal: Vector3) -> void:
	var r := brush_radius
	var r_sq := r * r
	var n_ref := hit_normal.normalized() if hit_normal.length_squared() > 1e-6 else Vector3.UP
	var v_ref := -view_dir.normalized() if view_dir.length_squared() > 1e-6 else n_ref
	var sphere_aabb := AABB(center - Vector3.ONE * r, Vector3.ONE * (r * 2.0))
	var min_cell := _pos_to_cell(sphere_aabb.position)
	var max_cell := _pos_to_cell(sphere_aabb.end)

	for target_idx in range(_targets.size()):
		var target := _targets[target_idx]
		var model_aabb: AABB = target["aabb"]
		if not model_aabb.intersects(sphere_aabb):
			continue

		var img: Image = target["image"]
		var base_img: Image = target["base_image"]
		var tris: Array[Dictionary] = target["triangles"]
		var grid: Dictionary = target["grid"]
		var texel_pos: PackedVector3Array = target["texel_pos"]
		var tri_texels: Array = target["tri_texels"]
		var bleed_map: Dictionary = target["bleed_map"]
		var modified := false

		_visit_stamp += 1
		var stamp := _visit_stamp

		var any_painted := false
		var best_fallback_idx := -1
		var best_fallback_dist_sq := INF

		for gx in range(min_cell.x, max_cell.x + 1):
			for gy in range(min_cell.y, max_cell.y + 1):
				for gz in range(min_cell.z, max_cell.z + 1):
					var key := Vector3i(gx, gy, gz)
					if not grid.has(key):
						continue
					var cell_tris: Array = grid[key]
					for ti in cell_tris:
						if _visited_tris[ti] == stamp:
							continue
						_visited_tris[ti] = stamp

						var tri_vis: PackedByteArray = target["tri_visible"]
						if tri_vis[ti] == 0:
							continue

						var tri := tris[ti]
						var tri_aabb: AABB = tri["aabb"]
						if not tri_aabb.intersects(sphere_aabb):
							continue

						var tri_n: Vector3 = tri["normal"]
						if tri_n.dot(v_ref) <= -0.05 or tri_n.dot(n_ref) <= -0.25:
							continue

						# Snapshot before first pixel edit on this target in this stroke
						if not _stroke_modified_targets.has(target_idx):
							_ensure_before_snapshot(target_idx)

						if _paint_triangle_texels(img, base_img, texel_pos, tri_texels[ti], bleed_map, center, r, r_sq):
							(target["tri_mixed"] as PackedByteArray)[ti] = 1
							modified = true
							any_painted = true
						elif r <= 0.014 and not any_painted:
							for tex_idx in (tri_texels[ti] as PackedInt32Array):
								var d_sq := texel_pos[tex_idx].distance_squared_to(center)
								if d_sq < best_fallback_dist_sq:
									best_fallback_dist_sq = d_sq
									best_fallback_idx = tex_idx

		# Only if zero texels were hit across the whole target, paint the single closest texel under the micro-tip
		if not any_painted and r <= 0.014 and best_fallback_idx >= 0 and best_fallback_dist_sq <= 0.000049:
			var px := best_fallback_idx % TEX_SIZE
			var py := best_fallback_idx / TEX_SIZE
			var target_rgb := Color(brush_color.r, brush_color.g, brush_color.b, 1.0)
			var brush_a := brush_color.a * brush_opacity
			var final_col: Color
			if brush_a >= 0.99 and not is_eraser:
				final_col = target_rgb
			else:
				var existing := img.get_pixel(px, py)
				var dst_col := base_img.get_pixel(px, py) if is_eraser else target_rgb
				final_col = existing.lerp(dst_col, brush_a)
			img.set_pixel(px, py, final_col)
			modified = true

		if modified:
			target["dirty"] = true


func _paint_triangle_texels(img: Image, base_img: Image, texel_pos: PackedVector3Array, owned_texels: PackedInt32Array, bleed_map: Dictionary, center: Vector3, r: float, r_sq: float) -> bool:
	if owned_texels.is_empty():
		return false

	var changed := false
	var inv_r := 1.0 / r
	var inv_soft := 1.0 / maxf(1.0 - brush_hardness, 0.05)
	var target_rgb := Color(brush_color.r, brush_color.g, brush_color.b, 1.0)
	var brush_a := brush_color.a * brush_opacity
	var erase_mode := is_eraser

	for tex_idx in owned_texels:
		var p3d := texel_pos[tex_idx]
		var dist_sq := p3d.distance_squared_to(center)
		if dist_sq > r_sq:
			continue

		var px := tex_idx % TEX_SIZE
		var py := tex_idx / TEX_SIZE
		var dist := sqrt(dist_sq)
		var t := clampf(1.0 - (dist * inv_r), 0.0, 1.0)
		var alpha := clampf(t * inv_soft, 0.0, 1.0)
		alpha = alpha * alpha * (3.0 - 2.0 * alpha) * brush_a

		var final_col: Color
		if alpha >= 0.99 and not erase_mode:
			final_col = target_rgb
		else:
			var existing := img.get_pixel(px, py)
			var dst_col := base_img.get_pixel(px, py) if erase_mode else target_rgb
			final_col = existing.lerp(dst_col, alpha)

		img.set_pixel(px, py, final_col)
		if (r > 0.015 or alpha >= 0.35) and bleed_map.has(tex_idx):
			for g_idx in (bleed_map[tex_idx] as PackedInt32Array):
				img.set_pixel(g_idx % TEX_SIZE, g_idx / TEX_SIZE, final_col)
		changed = true

	return changed


func _get_symmetrical_points(pos: Vector3) -> Array[Vector3]:
	var pts: Array[Vector3] = [pos]
	if mirror_x:
		var next: Array[Vector3] = []
		for p in pts:
			next.append(p)
			next.append(Vector3(-p.x, p.y, p.z))
		pts = next
	if mirror_y:
		var next: Array[Vector3] = []
		for p in pts:
			next.append(p)
			next.append(Vector3(p.x, -p.y, p.z))
		pts = next
	if mirror_z:
		var next: Array[Vector3] = []
		for p in pts:
			next.append(p)
			next.append(Vector3(p.x, p.y, -p.z))
		pts = next
	return pts


func _get_symmetrical_dabs(pos: Vector3, view_dir: Vector3, normal: Vector3) -> Array[Dictionary]:
	var dabs: Array[Dictionary] = [{"pos": pos, "view_dir": view_dir, "normal": normal}]
	if mirror_x:
		var next: Array[Dictionary] = []
		for d in dabs:
			var p: Vector3 = d["pos"]
			var v: Vector3 = d["view_dir"]
			var n: Vector3 = d["normal"]
			next.append(d)
			next.append({"pos": Vector3(-p.x, p.y, p.z), "view_dir": Vector3(-v.x, v.y, v.z), "normal": Vector3(-n.x, n.y, n.z)})
		dabs = next
	if mirror_y:
		var next: Array[Dictionary] = []
		for d in dabs:
			var p: Vector3 = d["pos"]
			var v: Vector3 = d["view_dir"]
			var n: Vector3 = d["normal"]
			next.append(d)
			next.append({"pos": Vector3(p.x, -p.y, p.z), "view_dir": Vector3(v.x, -v.y, v.z), "normal": Vector3(n.x, -n.y, n.z)})
		dabs = next
	if mirror_z:
		var next: Array[Dictionary] = []
		for d in dabs:
			var p: Vector3 = d["pos"]
			var v: Vector3 = d["view_dir"]
			var n: Vector3 = d["normal"]
			next.append(d)
			next.append({"pos": Vector3(p.x, p.y, -p.z), "view_dir": Vector3(v.x, v.y, -v.z), "normal": Vector3(n.x, n.y, -n.z)})
		dabs = next
	return dabs


func _dab_symmetrical(center: Vector3, view_dir: Vector3, hit_normal: Vector3) -> void:
	for d in _get_symmetrical_dabs(center, view_dir, hit_normal):
		_dab_sphere(d["pos"], d["view_dir"], d["normal"])


func pick_color_at_screen_pos(camera: Camera3D, screen_pos: Vector2) -> Dictionary:
	var hit := raycast_model(camera, screen_pos)
	if hit.is_empty():
		return {"ok": false, "color": Color.WHITE}

	var col = hit.get("collider")
	var target_idx: int = _colliders.get(col.get_instance_id(), -1)
	if target_idx < 0 or target_idx >= _targets.size():
		return {"ok": false, "color": Color.WHITE}

	var hit_pos: Vector3 = hit["position"]
	var target := _targets[target_idx]
	var hit_tri_idx := _find_closest_triangle(target, hit_pos)
	if hit_tri_idx < 0:
		return {"ok": false, "color": Color.WHITE}

	var tri: Dictionary = (target["triangles"] as Array)[hit_tri_idx]
	var bary := _barycentric_3d(hit_pos, tri["v0"], tri["v1"], tri["v2"])
	var uv: Vector2 = tri["uv0"] * bary.x + tri["uv1"] * bary.y + tri["uv2"] * bary.z
	var px := clampi(int(uv.x * float(TEX_SIZE)), 0, TEX_SIZE - 1)
	var py := clampi(int(uv.y * float(TEX_SIZE)), 0, TEX_SIZE - 1)
	var picked: Color = (target["image"] as Image).get_pixel(px, py)
	return {"ok": true, "color": picked}


func fill_at_screen_pos(camera: Camera3D, screen_pos: Vector2) -> bool:
	var hit := raycast_model(camera, screen_pos)
	if hit.is_empty():
		return false

	var hit_pos: Vector3 = hit["position"]
	var points := _get_symmetrical_points(hit_pos)
	var undo_entry: Array = []
	var filled_any := false
	var target_rgb := Color(brush_color.r, brush_color.g, brush_color.b, 1.0)
	var fill_alpha := brush_color.a * brush_opacity

	for p in points:
		var best_target_idx := -1
		var best_tri_idx := -1
		var best_dist_sq := INF

		for ti in range(_targets.size()):
			var target := _targets[ti]
			var aabb: AABB = target["aabb"]
			if not aabb.grow(0.15).has_point(p):
				continue
			var tri_idx := _find_closest_triangle(target, p)
			if tri_idx >= 0:
				var tri: Dictionary = (target["triangles"] as Array)[tri_idx]
				var bary := _barycentric_3d(p, tri["v0"], tri["v1"], tri["v2"])
				var clamped := Vector3(maxf(bary.x, 0.0), maxf(bary.y, 0.0), maxf(bary.z, 0.0))
				var s := clamped.x + clamped.y + clamped.z
				if s > 1e-6:
					clamped /= s
				var closest := (tri["v0"] as Vector3) * clamped.x + (tri["v1"] as Vector3) * clamped.y + (tri["v2"] as Vector3) * clamped.z
				var d_sq := closest.distance_squared_to(p)
				if d_sq < best_dist_sq:
					best_dist_sq = d_sq
					best_target_idx = ti
					best_tri_idx = tri_idx

		if best_target_idx < 0 or best_tri_idx < 0 or best_dist_sq > 0.25:
			continue

		var target := _targets[best_target_idx]
		var img: Image = target["image"]

		# Snapshot once per target before modifying
		var already_snapped := false
		for item in undo_entry:
			if item["idx"] == best_target_idx:
				already_snapped = true
				break
		if not already_snapped:
			undo_entry.append({"idx": best_target_idx, "image": img.duplicate()})

		if _flood_fill_surface(target, best_tri_idx, p, target_rgb, fill_alpha):
			(target["texture"] as ImageTexture).update(img)
			filled_any = true

	if filled_any and not undo_entry.is_empty():
		_push_undo_entry(undo_entry)
	return filled_any


func _ensure_edge_neighbors(target: Dictionary) -> void:
	if target.has("edge_neighbors"):
		return
	var tris: Array[Dictionary] = target["triangles"]
	var edge_map: Dictionary = {}
	var edge_neighbors: Array[PackedInt32Array] = []
	edge_neighbors.resize(tris.size())

	for i in range(tris.size()):
		edge_neighbors[i] = PackedInt32Array([-1, -1, -1])
		var tri := tris[i]
		var qs: Array[Vector3i] = []
		for k in ["v0", "v1", "v2"]:
			var v: Vector3 = tri[k]
			qs.append(Vector3i(int(round(v.x * 1000.0)), int(round(v.y * 1000.0)), int(round(v.z * 1000.0))))

		for e in range(3):
			var qa := qs[e]
			var qb := qs[(e + 1) % 3]
			var key := _edge_key(qa, qb)
			if not edge_map.has(key):
				edge_map[key] = []
			(edge_map[key] as Array).append(Vector2i(i, e))

	for entries in edge_map.values():
		var arr: Array = entries
		if arr.size() == 2:
			var a: Vector2i = arr[0]
			var b: Vector2i = arr[1]
			edge_neighbors[a.x][a.y] = b.x
			edge_neighbors[b.x][b.y] = a.x
		elif arr.size() > 2:
			for idx_a in range(arr.size()):
				var a: Vector2i = arr[idx_a]
				var b: Vector2i = arr[(idx_a + 1) % arr.size()]
				edge_neighbors[a.x][a.y] = b.x

	target["edge_neighbors"] = edge_neighbors


static func _edge_key(a: Vector3i, b: Vector3i) -> String:
	var first := a
	var second := b
	if b.x < a.x or (b.x == a.x and (b.y < a.y or (b.y == a.y and b.z < a.z))):
		first = b
		second = a
	return "%d,%d,%d|%d,%d,%d" % [first.x, first.y, first.z, second.x, second.y, second.z]


static func _color_matches(a: Color, b: Color, tol_sq: float) -> bool:
	var dr := a.r - b.r
	var dg := a.g - b.g
	var db := a.b - b.b
	return (dr * dr + dg * dg + db * db) <= tol_sq


func _flood_fill_surface(target: Dictionary, start_tri: int, start_pos: Vector3, target_rgb: Color, fill_alpha: float) -> bool:
	_ensure_edge_neighbors(target)
	var tris: Array[Dictionary] = target["triangles"]
	var tri_vis: PackedByteArray = target["tri_visible"]
	var tri_mixed: PackedByteArray = target["tri_mixed"]
	var tri_solid: PackedColorArray = target["tri_solid_color"]
	var edge_neighbors: Array[PackedInt32Array] = target["edge_neighbors"]
	var img: Image = target["image"]

	var s_tri := tris[start_tri]
	var s_bary := _barycentric_3d(start_pos, s_tri["v0"], s_tri["v1"], s_tri["v2"])
	var s_uv: Vector2 = s_tri["uv0"] * s_bary.x + s_tri["uv1"] * s_bary.y + s_tri["uv2"] * s_bary.z
	var start_px := clampi(int(s_uv.x * float(TEX_SIZE)), 0, TEX_SIZE - 1)
	var start_py := clampi(int(s_uv.y * float(TEX_SIZE)), 0, TEX_SIZE - 1)

	var seed_color := img.get_pixel(start_px, start_py)
	if fill_alpha >= 0.99 and _color_matches(seed_color, target_rgb, 0.001):
		return false

	var tol_sq := FILL_COLOR_TOLERANCE * FILL_COLOR_TOLERANCE
	var tri_count := tris.size()
	var tri_visited := PackedByteArray()
	tri_visited.resize(tri_count)
	tri_visited.fill(0)

	var visited := PackedByteArray()
	visited.resize(TEX_SIZE * TEX_SIZE)
	visited.fill(0)

	var tri_uv_cache: Array = []
	tri_uv_cache.resize(tri_count)

	var tri_queue: Array[int] = []
	var uniform_tris: Array[int] = []
	var queue_tri: Array[int] = []
	var queue_px: Array[int] = []
	var queue_py: Array[int] = []
	var filled_pixels: Array[Vector2i] = []

	if tri_mixed[start_tri] == 0:
		if _color_matches(tri_solid[start_tri], seed_color, tol_sq):
			tri_visited[start_tri] = 1
			tri_queue.append(start_tri)
	else:
		visited[start_py * TEX_SIZE + start_px] = 1
		queue_tri.append(start_tri)
		queue_px.append(start_px)
		queue_py.append(start_py)

	var inv_tex := 1.0 / float(TEX_SIZE)
	var tri_head := 0
	var px_head := 0

	while tri_head < tri_queue.size() or px_head < queue_tri.size():
		# 1. Fast triangle-level flood for uniform triangles
		while tri_head < tri_queue.size():
			var uti: int = tri_queue[tri_head]
			tri_head += 1
			if tri_vis[uti] == 0:
				continue
			uniform_tris.append(uti)

			var utri := tris[uti]
			var u_nbs := edge_neighbors[uti]
			var u_verts: Array[Vector3] = [utri["v0"], utri["v1"], utri["v2"]]

			for e in range(3):
				var nb_ti: int = u_nbs[e]
				if nb_ti < 0 or tri_vis[nb_ti] == 0:
					continue
				if tri_mixed[nb_ti] == 0:
					if tri_visited[nb_ti] == 0 and _color_matches(tri_solid[nb_ti], seed_color, tol_sq):
						tri_visited[nb_ti] = 1
						tri_queue.append(nb_ti)
				else:
					var mid := (u_verts[e] + u_verts[(e + 1) % 3]) * 0.5
					var nb_tri := tris[nb_ti]
					var nb_bary := _barycentric_3d(mid, nb_tri["v0"], nb_tri["v1"], nb_tri["v2"])
					var cb := Vector3(maxf(nb_bary.x, 0.0), maxf(nb_bary.y, 0.0), maxf(nb_bary.z, 0.0))
					var bsum := maxf(cb.x + cb.y + cb.z, 1e-6)
					cb = (cb / bsum).lerp(Vector3(0.333333, 0.333333, 0.333333), 0.05)
					var nb_uv: Vector2 = nb_tri["uv0"] * cb.x + nb_tri["uv1"] * cb.y + nb_tri["uv2"] * cb.z
					var nb_px := clampi(int(nb_uv.x * float(TEX_SIZE)), 0, TEX_SIZE - 1)
					var nb_py := clampi(int(nb_uv.y * float(TEX_SIZE)), 0, TEX_SIZE - 1)
					var nb_idx := nb_py * TEX_SIZE + nb_px
					if visited[nb_idx] == 0:
						visited[nb_idx] = 1
						queue_tri.append(nb_ti)
						queue_px.append(nb_px)
						queue_py.append(nb_py)

		# 2. Pixel-level flood for mixed (painted) triangles
		while px_head < queue_tri.size():
			var ti: int = queue_tri[px_head]
			var px: int = queue_px[px_head]
			var py: int = queue_py[px_head]
			px_head += 1

			if tri_vis[ti] == 0:
				continue

			var existing := img.get_pixel(px, py)
			if not _color_matches(existing, seed_color, tol_sq):
				continue

			filled_pixels.append(Vector2i(px, py))

			var cache = tri_uv_cache[ti]
			if cache == null:
				var t_dict := tris[ti]
				var uv0_c: Vector2 = t_dict["uv0"]
				var uv1_c: Vector2 = t_dict["uv1"]
				var uv2_c: Vector2 = t_dict["uv2"]
				var d0_c := uv1_c - uv0_c
				var d1_c := uv2_c - uv0_c
				var denom := d0_c.x * d1_c.y - d1_c.x * d0_c.y
				cache = {
					"uv0": uv0_c, "d0": d0_c, "d1": d1_c,
					"inv_denom": (1.0 / denom) if absf(denom) >= 1e-9 else 0.0,
					"v0": t_dict["v0"], "v1": t_dict["v1"], "v2": t_dict["v2"]
				}
				tri_uv_cache[ti] = cache

			var inv_denom: float = cache["inv_denom"]
			if inv_denom == 0.0:
				continue

			var uv0: Vector2 = cache["uv0"]
			var d0: Vector2 = cache["d0"]
			var d1: Vector2 = cache["d1"]

			for dir in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var npx: int = px + dir.x
				var npy: int = py + dir.y
				if npx < 0 or npx >= TEX_SIZE or npy < 0 or npy >= TEX_SIZE:
					continue
				var n_idx := npy * TEX_SIZE + npx
				if visited[n_idx] != 0:
					continue
				var d2 := Vector2((float(npx) + 0.5) * inv_tex, (float(npy) + 0.5) * inv_tex) - uv0
				var nw1 := (d2.x * d1.y - d1.x * d2.y) * inv_denom
				var nw2 := (d0.x * d2.y - d2.x * d0.y) * inv_denom
				var nw0 := 1.0 - nw1 - nw2
				if nw0 >= -0.02 and nw1 >= -0.02 and nw2 >= -0.02:
					visited[n_idx] = 1
					queue_tri.append(ti)
					queue_px.append(npx)
					queue_py.append(npy)

			var cd2 := Vector2((float(px) + 0.5) * inv_tex, (float(py) + 0.5) * inv_tex) - uv0
			var cw1 := (cd2.x * d1.y - d1.x * cd2.y) * inv_denom
			var cw2 := (d0.x * cd2.y - cd2.x * d0.y) * inv_denom
			var cw0 := 1.0 - cw1 - cw2
			var hop_tol := 0.14

			var nbs := edge_neighbors[ti]
			var near_edges := [cw2 <= hop_tol, cw0 <= hop_tol, cw1 <= hop_tol]
			var p3d := Vector3.ZERO
			var computed_p3d := false

			for e in range(3):
				if not near_edges[e]:
					continue
				var nb_ti: int = nbs[e]
				if nb_ti < 0 or tri_vis[nb_ti] == 0:
					continue
				if tri_mixed[nb_ti] == 0:
					if tri_visited[nb_ti] == 0 and _color_matches(tri_solid[nb_ti], seed_color, tol_sq):
						tri_visited[nb_ti] = 1
						tri_queue.append(nb_ti)
					continue

				if not computed_p3d:
					var w0 := maxf(cw0, 0.0)
					var w1 := maxf(cw1, 0.0)
					var w2 := maxf(cw2, 0.0)
					var wsum := maxf(w0 + w1 + w2, 1e-6)
					p3d = ((cache["v0"] as Vector3) * w0 + (cache["v1"] as Vector3) * w1 + (cache["v2"] as Vector3) * w2) / wsum
					computed_p3d = true

				var nb_tri := tris[nb_ti]
				var nb_bary := _barycentric_3d(p3d, nb_tri["v0"], nb_tri["v1"], nb_tri["v2"])
				var clamped_bary := Vector3(maxf(nb_bary.x, 0.0), maxf(nb_bary.y, 0.0), maxf(nb_bary.z, 0.0))
				var bsum := maxf(clamped_bary.x + clamped_bary.y + clamped_bary.z, 1e-6)
				clamped_bary = (clamped_bary / bsum).lerp(Vector3(0.333333, 0.333333, 0.333333), 0.05)

				var nb_uv: Vector2 = nb_tri["uv0"] * clamped_bary.x + nb_tri["uv1"] * clamped_bary.y + nb_tri["uv2"] * clamped_bary.z
				var nb_px := clampi(int(nb_uv.x * float(TEX_SIZE)), 0, TEX_SIZE - 1)
				var nb_py := clampi(int(nb_uv.y * float(TEX_SIZE)), 0, TEX_SIZE - 1)
				var nb_idx := nb_py * TEX_SIZE + nb_px
				if visited[nb_idx] == 0:
					visited[nb_idx] = 1
					queue_tri.append(nb_ti)
					queue_px.append(nb_px)
					queue_py.append(nb_py)

	if uniform_tris.is_empty() and filled_pixels.is_empty():
		return false

	var tri_texels: Array = target["tri_texels"]
	var bleed_map: Dictionary = target["bleed_map"]

	# Fill uniform triangles directly via precomputed texel cache + seam bleed
	for uti in uniform_tris:
		_fill_triangle_texels(img, tri_texels[uti], bleed_map, target_rgb, fill_alpha)
		if fill_alpha >= 0.99:
			tri_solid[uti] = target_rgb
		else:
			tri_mixed[uti] = 1

	# Paint mixed-triangle pixels + linked seam bleed pixels
	for pt in filled_pixels:
		var existing := img.get_pixel(pt.x, pt.y)
		var new_col := target_rgb if fill_alpha >= 0.99 else existing.lerp(target_rgb, fill_alpha)
		img.set_pixel(pt.x, pt.y, new_col)
		var pt_idx := pt.y * TEX_SIZE + pt.x
		if bleed_map.has(pt_idx):
			for g_idx in (bleed_map[pt_idx] as PackedInt32Array):
				img.set_pixel(g_idx % TEX_SIZE, g_idx / TEX_SIZE, new_col)

	return true


func _find_closest_triangle(target: Dictionary, pos: Vector3) -> int:
	var grid: Dictionary = target["grid"]
	var tris: Array[Dictionary] = target["triangles"]
	var cell := _pos_to_cell(pos)
	var best_idx := -1
	var best_dist_sq := INF

	for gx in range(cell.x - 1, cell.x + 2):
		for gy in range(cell.y - 1, cell.y + 2):
			for gz in range(cell.z - 1, cell.z + 2):
				var key := Vector3i(gx, gy, gz)
				if not grid.has(key):
					continue
				for ti in (grid[key] as Array):
					var tri_vis: PackedByteArray = target["tri_visible"]
					if tri_vis[ti] == 0:
						continue
					var tri := tris[ti]
					var bary := _barycentric_3d(pos, tri["v0"], tri["v1"], tri["v2"])
					var clamped := Vector3(maxf(bary.x, 0.0), maxf(bary.y, 0.0), maxf(bary.z, 0.0))
					var s := clamped.x + clamped.y + clamped.z
					if s > 1e-6:
						clamped /= s
					var closest := (tri["v0"] as Vector3) * clamped.x + (tri["v1"] as Vector3) * clamped.y + (tri["v2"] as Vector3) * clamped.z
					var d_sq := closest.distance_squared_to(pos)
					if d_sq < best_dist_sq:
						best_dist_sq = d_sq
						best_idx = ti
	return best_idx


func _barycentric_3d(p: Vector3, a: Vector3, b: Vector3, c: Vector3) -> Vector3:
	var v0 := b - a
	var v1 := c - a
	var v2 := p - a
	var d00 := v0.dot(v0)
	var d01 := v0.dot(v1)
	var d11 := v1.dot(v1)
	var d20 := v2.dot(v0)
	var d21 := v2.dot(v1)
	var denom := d00 * d11 - d01 * d01
	if absf(denom) < 1e-9:
		return Vector3(1.0, 0.0, 0.0)
	var v := (d11 * d20 - d01 * d21) / denom
	var w := (d00 * d21 - d01 * d20) / denom
	var u := 1.0 - v - w
	return Vector3(u, v, w)


func _ensure_islands_built(target: Dictionary, mesh_name: String) -> void:
	if target.has("islands"):
		return
	var tris: Array[Dictionary] = target["triangles"]
	if tris.is_empty():
		target["tri_to_island"] = PackedInt32Array()
		target["islands"] = []
		target["parts"] = []
		return

	var vert_to_tris: Dictionary = {}
	for i in range(tris.size()):
		var tri := tris[i]
		for v_key_name in ["v0", "v1", "v2"]:
			var v: Vector3 = tri[v_key_name]
			var q := Vector3i(int(round(v.x * 1000.0)), int(round(v.y * 1000.0)), int(round(v.z * 1000.0)))
			if not vert_to_tris.has(q):
				vert_to_tris[q] = []
			(vert_to_tris[q] as Array).append(i)

	var tri_to_island := PackedInt32Array()
	tri_to_island.resize(tris.size())
	tri_to_island.fill(-1)
	var islands: Array[PackedInt32Array] = []

	for i in range(tris.size()):
		if tri_to_island[i] >= 0:
			continue
		var island_id := islands.size()
		var queue: Array[int] = [i]
		tri_to_island[i] = island_id
		var members := PackedInt32Array()
		var head := 0
		while head < queue.size():
			var curr := queue[head]
			head += 1
			members.append(curr)
			var c_tri := tris[curr]
			for v_key_name in ["v0", "v1", "v2"]:
				var v: Vector3 = c_tri[v_key_name]
				var q := Vector3i(int(round(v.x * 1000.0)), int(round(v.y * 1000.0)), int(round(v.z * 1000.0)))
				for nb in (vert_to_tris.get(q, []) as Array):
					if tri_to_island[nb] < 0:
						tri_to_island[nb] = island_id
						queue.append(nb)
		islands.append(members)

	var parts: Array[Dictionary] = []
	for p_idx in range(islands.size()):
		var p_name := mesh_name if islands.size() == 1 else "%s #%d" % [mesh_name, p_idx + 1]
		parts.append({
			"name": p_name,
			"visible": true,
			"tris": islands[p_idx]
		})

	target["tri_to_island"] = tri_to_island
	target["islands"] = islands
	target["parts"] = parts


func _get_connected_island(target: Dictionary, start_tri: int) -> PackedInt32Array:
	var tris: Array[Dictionary] = target["triangles"]
	if tris.is_empty():
		return PackedInt32Array()
	_ensure_islands_built(target, (target["mesh_instance"] as MeshInstance3D).name)
	var map: PackedInt32Array = target["tri_to_island"]
	var island_idx: int = map[start_tri]
	var all_islands: Array = target["islands"]
	return all_islands[island_idx]


func get_parts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for ti in range(_targets.size()):
		var target := _targets[ti]
		var parts: Array = target.get("parts", [])
		for pi in range(parts.size()):
			var p: Dictionary = parts[pi]
			out.append({
				"target_idx": ti,
				"part_idx": pi,
				"name": p["name"],
				"visible": p["visible"],
				"selected": (ti == _selected_target_idx and pi == _selected_part_idx),
				"tri_count": (p["tris"] as PackedInt32Array).size()
			})
	return out


func has_selected_part() -> bool:
	return _selected_target_idx >= 0 and _selected_part_idx >= 0


func get_part_bounds(target_idx: int, part_idx: int) -> AABB:
	if target_idx < 0 or target_idx >= _targets.size():
		return AABB()
	var target := _targets[target_idx]
	var parts: Array = target.get("parts", [])
	if part_idx < 0 or part_idx >= parts.size():
		return AABB()
	var tris: Array[Dictionary] = target["triangles"]
	var part_tris: PackedInt32Array = parts[part_idx]["tris"]
	if part_tris.is_empty():
		return AABB()
	var bounds: AABB = tris[part_tris[0]]["aabb"]
	for i in range(1, part_tris.size()):
		bounds = bounds.merge(tris[part_tris[i]]["aabb"])
	return bounds


func get_selected_part_bounds() -> AABB:
	return get_part_bounds(_selected_target_idx, _selected_part_idx)


func deselect_part() -> void:
	if _selected_target_idx == -1 and _selected_part_idx == -1:
		return
	_selected_target_idx = -1
	_selected_part_idx = -1
	if _outline_mesh:
		_outline_mesh.visible = false
	part_selected.emit(-1, -1)
	parts_changed.emit()


func select_part(target_idx: int, part_idx: int) -> void:
	if target_idx == _selected_target_idx and part_idx == _selected_part_idx:
		deselect_part()
		return
	if target_idx < 0 or target_idx >= _targets.size():
		deselect_part()
		return
	var target := _targets[target_idx]
	var parts: Array = target.get("parts", [])
	if part_idx < 0 or part_idx >= parts.size():
		deselect_part()
		return

	var part: Dictionary = parts[part_idx]
	if not part["visible"]:
		deselect_part()
		return

	_selected_target_idx = target_idx
	_selected_part_idx = part_idx

	# Build world-space outline mesh from the selected part's triangles
	var tris: Array[Dictionary] = target["triangles"]
	var part_tris: PackedInt32Array = part["tris"]
	var out_verts := PackedVector3Array()
	var out_normals := PackedVector3Array()
	out_verts.resize(part_tris.size() * 3)
	out_normals.resize(part_tris.size() * 3)

	for i in range(part_tris.size()):
		var tri := tris[part_tris[i]]
		var base := i * 3
		out_verts[base] = tri["v0"]
		out_verts[base + 1] = tri["v1"]
		out_verts[base + 2] = tri["v2"]
		var n: Vector3 = tri["normal"]
		out_normals[base] = n
		out_normals[base + 1] = n
		out_normals[base + 2] = n

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out_verts
	arrays[Mesh.ARRAY_NORMAL] = out_normals

	var outline_arr_mesh := ArrayMesh.new()
	outline_arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if _outline_mesh:
		_outline_mesh.mesh = outline_arr_mesh
		_outline_mesh.visible = true

	part_selected.emit(target_idx, part_idx)
	parts_changed.emit()


func set_part_visible(target_idx: int, part_idx: int, is_vis: bool) -> void:
	if target_idx < 0 or target_idx >= _targets.size():
		return
	var target := _targets[target_idx]
	var parts: Array = target.get("parts", [])
	if part_idx < 0 or part_idx >= parts.size():
		return

	var part: Dictionary = parts[part_idx]
	if part["visible"] == is_vis:
		return
	part["visible"] = is_vis

	var tri_vis: PackedByteArray = target["tri_visible"]
	var val := 1 if is_vis else 0
	for ti in (part["tris"] as PackedInt32Array):
		tri_vis[ti] = val

	if not is_vis and target_idx == _selected_target_idx and part_idx == _selected_part_idx:
		_selected_target_idx = -1
		_selected_part_idx = -1
		if _outline_mesh:
			_outline_mesh.visible = false

	_apply_target_visibility(target)
	parts_changed.emit()


func show_all_parts() -> void:
	for target in _targets:
		var parts: Array = target.get("parts", [])
		var changed := false
		for p in parts:
			if not p["visible"]:
				p["visible"] = true
				changed = true
		if changed:
			(target["tri_visible"] as PackedByteArray).fill(1)
			_apply_target_visibility(target)
	parts_changed.emit()


func solo_part(target_idx: int, part_idx: int) -> void:
	for ti in range(_targets.size()):
		var target := _targets[ti]
		var parts: Array = target.get("parts", [])
		var tri_vis: PackedByteArray = target["tri_visible"]
		tri_vis.fill(0)
		for pi in range(parts.size()):
			var p: Dictionary = parts[pi]
			var is_target := (ti == target_idx and pi == part_idx)
			p["visible"] = is_target
			if is_target:
				for tri_i in (p["tris"] as PackedInt32Array):
					tri_vis[tri_i] = 1
		_apply_target_visibility(target)
	if _selected_target_idx >= 0 and (_selected_target_idx != target_idx or _selected_part_idx != part_idx):
		_selected_target_idx = -1
		_selected_part_idx = -1
		if _outline_mesh:
			_outline_mesh.visible = false
	parts_changed.emit()


func _rebuild_target_collider(target: Dictionary, mesh_for_col: Mesh) -> void:
	var mi: MeshInstance3D = target["mesh_instance"]
	var old_col_shape: CollisionShape3D = target["col_shape"]
	if old_col_shape != null:
		var old_body := old_col_shape.get_parent()
		if old_body != null:
			_colliders.erase(old_body.get_instance_id())
			mi.remove_child(old_body)
			old_body.queue_free()

	var body := StaticBody3D.new()
	body.name = "PaintCollider"
	var col_shape := CollisionShape3D.new()
	var trimesh := mesh_for_col.create_trimesh_shape() if mesh_for_col != null else null
	if trimesh != null:
		trimesh.backface_collision = true
		col_shape.shape = trimesh
	else:
		col_shape.disabled = true
	body.add_child(col_shape)
	mi.add_child(body)

	var target_idx := _targets.find(target)
	if target_idx >= 0:
		_colliders[body.get_instance_id()] = target_idx
	target["col_shape"] = col_shape


func _apply_target_visibility(target: Dictionary) -> void:
	var mi: MeshInstance3D = target["mesh_instance"]
	var col_shape: CollisionShape3D = target["col_shape"]
	var full_mesh: Mesh = target["full_mesh"]
	var parts: Array = target.get("parts", [])

	var vis_count := 0
	for p in parts:
		if p["visible"]:
			vis_count += 1

	if vis_count == 0:
		mi.visible = false
		if col_shape:
			col_shape.disabled = true
		return

	mi.visible = true
	if vis_count == parts.size():
		mi.mesh = full_mesh
		_rebuild_target_collider(target, full_mesh)
		return

	# Build partial ArrayMesh containing only visible islands
	var tris: Array[Dictionary] = target["triangles"]
	var tri_vis: PackedByteArray = target["tri_visible"]
	var inv_xform := mi.global_transform.affine_inverse()

	var out_verts := PackedVector3Array()
	var out_normals := PackedVector3Array()
	var out_uvs := PackedVector2Array()

	for ti in range(tris.size()):
		if tri_vis[ti] == 0:
			continue
		var tri := tris[ti]
		out_verts.append(inv_xform * (tri["v0"] as Vector3))
		out_verts.append(inv_xform * (tri["v1"] as Vector3))
		out_verts.append(inv_xform * (tri["v2"] as Vector3))
		var local_n := (inv_xform.basis * (tri["normal"] as Vector3)).normalized()
		out_normals.append(local_n)
		out_normals.append(local_n)
		out_normals.append(local_n)
		out_uvs.append(tri["uv0"])
		out_uvs.append(tri["uv1"])
		out_uvs.append(tri["uv2"])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out_verts
	arrays[Mesh.ARRAY_NORMAL] = out_normals
	arrays[Mesh.ARRAY_TEX_UV] = out_uvs

	var vis_mesh := ArrayMesh.new()
	vis_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mi.mesh = vis_mesh
	_rebuild_target_collider(target, vis_mesh)


static func _build_proj_cache(tris: Array[Dictionary], tex_size: int) -> Dictionary:
	var total_px := tex_size * tex_size
	var owner := PackedInt32Array()
	owner.resize(total_px)
	owner.fill(-1)

	var texel_pos := PackedVector3Array()
	texel_pos.resize(total_px)

	var tri_texel_lists: Array = []
	tri_texel_lists.resize(tris.size())
	for ti in range(tris.size()):
		tri_texel_lists[ti] = []

	var inv_tex := 1.0 / float(tex_size)

	# Pass 1: Strict interior texel ownership + 3D world-space position cache
	for ti in range(tris.size()):
		var tri := tris[ti]
		var uv0: Vector2 = tri["uv0"]
		var uv1: Vector2 = tri["uv1"]
		var uv2: Vector2 = tri["uv2"]

		var d0 := uv1 - uv0
		var d1 := uv2 - uv0
		var denom := d0.x * d1.y - d1.x * d0.y
		if absf(denom) < 1e-9:
			continue
		var inv_denom := 1.0 / denom

		var v0: Vector3 = tri["v0"]
		var v1: Vector3 = tri["v1"]
		var v2: Vector3 = tri["v2"]

		var min_u := minf(uv0.x, minf(uv1.x, uv2.x))
		var max_u := maxf(uv0.x, maxf(uv1.x, uv2.x))
		var min_v := minf(uv0.y, minf(uv1.y, uv2.y))
		var max_v := maxf(uv0.y, maxf(uv1.y, uv2.y))

		var px_min := clampi(int(floor(min_u * float(tex_size))), 0, tex_size - 1)
		var px_max := clampi(int(ceil(max_u * float(tex_size))), 0, tex_size - 1)
		var py_min := clampi(int(floor(min_v * float(tex_size))), 0, tex_size - 1)
		var py_max := clampi(int(ceil(max_v * float(tex_size))), 0, tex_size - 1)

		var t_list: Array = tri_texel_lists[ti]
		for py in range(py_min, py_max + 1):
			var v_coord := (float(py) + 0.5) * inv_tex
			var row_off := py * tex_size
			for px in range(px_min, px_max + 1):
				var u_coord := (float(px) + 0.5) * inv_tex
				var d2 := Vector2(u_coord, v_coord) - uv0
				var w1 := (d2.x * d1.y - d1.x * d2.y) * inv_denom
				var w2 := (d0.x * d2.y - d2.x * d0.y) * inv_denom
				var w0 := 1.0 - w1 - w2
				if w0 >= 0.0 and w1 >= 0.0 and w2 >= 0.0:
					var idx := row_off + px
					owner[idx] = ti
					texel_pos[idx] = v0 * w0 + v1 * w1 + v2 * w2
					t_list.append(idx)

	# Pass 2: Conservative coverage for sub-pixel/sliver triangles
	for ti in range(tris.size()):
		var t_list: Array = tri_texel_lists[ti]
		if not t_list.is_empty():
			continue
		var tri := tris[ti]
		var c_uv: Vector2 = ((tri["uv0"] as Vector2) + (tri["uv1"] as Vector2) + (tri["uv2"] as Vector2)) / 3.0
		var cx := clampi(int(floor(c_uv.x * float(tex_size))), 0, tex_size - 1)
		var cy := clampi(int(floor(c_uv.y * float(tex_size))), 0, tex_size - 1)
		var c_pos: Vector3 = ((tri["v0"] as Vector3) + (tri["v1"] as Vector3) + (tri["v2"] as Vector3)) / 3.0

		var chosen := -1
		var offsets: Array[int] = [0, -1, 1]
		for oy in offsets:
			for ox in offsets:
				var nx: int = cx + ox
				var ny: int = cy + oy
				if nx >= 0 and nx < tex_size and ny >= 0 and ny < tex_size:
					var n_idx := ny * tex_size + nx
					if owner[n_idx] == -1:
						chosen = n_idx
						break
			if chosen >= 0:
				break

		if chosen >= 0:
			owner[chosen] = ti
			texel_pos[chosen] = c_pos
			t_list.append(chosen)
		else:
			var fallback_idx := cy * tex_size + cx
			t_list.append(fallback_idx)

	var tri_texels: Array[PackedInt32Array] = []
	tri_texels.resize(tris.size())
	for ti in range(tris.size()):
		tri_texels[ti] = PackedInt32Array(tri_texel_lists[ti])

	# Pass 3: Blender-style UV seam bleed map (nearest owned texel within 2px for each unowned gutter texel)
	var bleed_lists: Dictionary = {}
	for py in range(tex_size):
		var row_off := py * tex_size
		for px in range(tex_size):
			var idx := row_off + px
			if owner[idx] != -1:
				continue
			var best_src := -1
			var best_d_sq := 99
			for dy in range(-2, 3):
				var sy := py + dy
				if sy < 0 or sy >= tex_size:
					continue
				var s_row := sy * tex_size
				for dx in range(-2, 3):
					var d_sq := dx * dx + dy * dy
					if d_sq == 0 or d_sq > 5 or d_sq >= best_d_sq:
						continue
					var sx := px + dx
					if sx < 0 or sx >= tex_size:
						continue
					var s_idx := s_row + sx
					if owner[s_idx] != -1:
						best_d_sq = d_sq
						best_src = s_idx
			if best_src >= 0:
				if not bleed_lists.has(best_src):
					bleed_lists[best_src] = []
				(bleed_lists[best_src] as Array).append(idx)

	var bleed_map: Dictionary = {}
	for src_idx in bleed_lists.keys():
		bleed_map[src_idx] = PackedInt32Array(bleed_lists[src_idx])

	return {
		"owner_tri": owner,
		"texel_pos": texel_pos,
		"tri_texels": tri_texels,
		"bleed_map": bleed_map
	}


func _fill_triangle_texels(img: Image, owned_texels: PackedInt32Array, bleed_map: Dictionary, target_rgb: Color, alpha: float) -> void:
	for tex_idx in owned_texels:
		var px := tex_idx % TEX_SIZE
		var py := tex_idx / TEX_SIZE
		var final_col: Color
		if alpha >= 0.99:
			final_col = target_rgb
		else:
			final_col = img.get_pixel(px, py).lerp(target_rgb, alpha)
		img.set_pixel(px, py, final_col)
		if bleed_map.has(tex_idx):
			for g_idx in (bleed_map[tex_idx] as PackedInt32Array):
				img.set_pixel(g_idx % TEX_SIZE, g_idx / TEX_SIZE, final_col)


func get_uv_target_names() -> Array[String]:
	var names: Array[String] = []
	for i in range(_targets.size()):
		var mi: MeshInstance3D = _targets[i]["mesh_instance"]
		names.append(mi.name if mi != null else "Mesh %d" % (i + 1))
	return names


func generate_uv_preview_image(target_idx: int = 0, mode: int = 0) -> Dictionary:
	if target_idx < 0 or target_idx >= _targets.size():
		return {"image": null, "tri_count": 0, "chart_count": 0, "tex_size": TEX_SIZE}

	var target := _targets[target_idx]
	var tris: Array[Dictionary] = target["triangles"]
	var src_img: Image = target["image"]
	var preview_size := mini(TEX_SIZE, 1024)
	var out_img: Image

	if mode == 1 or mode == 2:
		out_img = src_img.duplicate()
		if out_img.get_width() != preview_size:
			out_img.resize(preview_size, preview_size, Image.INTERPOLATE_NEAREST)
	else:
		out_img = Image.create(preview_size, preview_size, false, Image.FORMAT_RGBA8)
		out_img.fill(Color(0.11, 0.12, 0.15, 1.0))

	# Detect UV charts by shared quantized UV edges
	var tri_count := tris.size()
	var tri_to_chart := PackedInt32Array()
	tri_to_chart.resize(tri_count)
	tri_to_chart.fill(-1)
	var chart_count := 0

	if tri_count > 0:
		var uv_edge_map: Dictionary = {}
		var uv_neighbors: Array = []
		uv_neighbors.resize(tri_count)
		for ti in range(tri_count):
			uv_neighbors[ti] = []
			var tri := tris[ti]
			var uv0: Vector2 = tri["uv0"]
			var uv1: Vector2 = tri["uv1"]
			var uv2: Vector2 = tri["uv2"]
			var q0 := Vector2i(int(round(uv0.x * 4096.0)), int(round(uv0.y * 4096.0)))
			var q1 := Vector2i(int(round(uv1.x * 4096.0)), int(round(uv1.y * 4096.0)))
			var q2 := Vector2i(int(round(uv2.x * 4096.0)), int(round(uv2.y * 4096.0)))
			var k0 := _uv_edge_key(q0, q1)
			var k1 := _uv_edge_key(q1, q2)
			var k2 := _uv_edge_key(q2, q0)
			for k in [k0, k1, k2]:
				if not uv_edge_map.has(k):
					uv_edge_map[k] = []
				(uv_edge_map[k] as Array).append(ti)

		for arr_val in uv_edge_map.values():
			var arr: Array = arr_val
			if arr.size() == 2:
				var a: int = arr[0]
				var b: int = arr[1]
				(uv_neighbors[a] as Array).append(b)
				(uv_neighbors[b] as Array).append(a)
			elif arr.size() > 2:
				for ia in range(arr.size()):
					var a: int = arr[ia]
					for ib in range(ia + 1, arr.size()):
						var b: int = arr[ib]
						(uv_neighbors[a] as Array).append(b)
						(uv_neighbors[b] as Array).append(a)

		for seed_ti in range(tri_count):
			if tri_to_chart[seed_ti] >= 0:
				continue
			tri_to_chart[seed_ti] = chart_count
			var queue: Array[int] = [seed_ti]
			var head := 0
			while head < queue.size():
				var curr: int = queue[head]
				head += 1
				for nb_val in (uv_neighbors[curr] as Array):
					var nb: int = nb_val
					if tri_to_chart[nb] < 0:
						tri_to_chart[nb] = chart_count
						queue.append(nb)
			chart_count += 1

	if mode == 0 and tri_count > 0:
		# Fill each chart's owned texels with a distinct HSV color
		var owner_tri: PackedInt32Array = target["owner_tri"]
		var scale_f := float(preview_size) / float(TEX_SIZE)
		if preview_size == TEX_SIZE:
			for idx in range(owner_tri.size()):
				var ti: int = owner_tri[idx]
				if ti >= 0:
					var cid: int = tri_to_chart[ti]
					var hue := fmod(float(cid) * 0.61803398875, 1.0)
					var col := Color.from_hsv(hue, 0.62, 0.86, 1.0)
					out_img.set_pixel(idx % TEX_SIZE, idx / TEX_SIZE, col)
		else:
			for py in range(preview_size):
				var sy := mini(int(float(py) / scale_f), TEX_SIZE - 1)
				for px in range(preview_size):
					var sx := mini(int(float(px) / scale_f), TEX_SIZE - 1)
					var ti: int = owner_tri[sy * TEX_SIZE + sx]
					if ti >= 0:
						var cid: int = tri_to_chart[ti]
						var hue := fmod(float(cid) * 0.61803398875, 1.0)
						out_img.set_pixel(px, py, Color.from_hsv(hue, 0.62, 0.86, 1.0))

	if mode == 0 or mode == 1:
		var wire_col := Color(0.98, 0.99, 1.0, 0.85) if mode == 0 else Color(0.25, 0.95, 1.0, 0.9)
		var f_sz := float(preview_size - 1)
		for tri in tris:
			var uv0: Vector2 = tri["uv0"]
			var uv1: Vector2 = tri["uv1"]
			var uv2: Vector2 = tri["uv2"]
			var x0 := clampi(int(round(uv0.x * f_sz)), 0, preview_size - 1)
			var y0 := clampi(int(round(uv0.y * f_sz)), 0, preview_size - 1)
			var x1 := clampi(int(round(uv1.x * f_sz)), 0, preview_size - 1)
			var y1 := clampi(int(round(uv1.y * f_sz)), 0, preview_size - 1)
			var x2 := clampi(int(round(uv2.x * f_sz)), 0, preview_size - 1)
			var y2 := clampi(int(round(uv2.y * f_sz)), 0, preview_size - 1)
			_draw_line_on_image(out_img, x0, y0, x1, y1, wire_col)
			_draw_line_on_image(out_img, x1, y1, x2, y2, wire_col)
			_draw_line_on_image(out_img, x2, y2, x0, y0, wire_col)

	return {
		"image": out_img,
		"tri_count": tri_count,
		"chart_count": chart_count,
		"tex_size": TEX_SIZE
	}


static func _uv_edge_key(a: Vector2i, b: Vector2i) -> String:
	var first := a
	var second := b
	if b.x < a.x or (b.x == a.x and b.y < a.y):
		first = b
		second = a
	return "%d,%d|%d,%d" % [first.x, first.y, second.x, second.y]


static func _draw_line_on_image(img: Image, x0: int, y0: int, x1: int, y1: int, col: Color) -> void:
	var dx := absi(x1 - x0)
	var dy := -absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx + dy
	var cx := x0
	var cy := y0
	while true:
		var prev := img.get_pixel(cx, cy)
		img.set_pixel(cx, cy, prev.lerp(col, col.a))
		if cx == x1 and cy == y1:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			cx += sx
		if e2 <= dx:
			err += dx
			cy += sy

class_name PaintCanvas3D
extends Node3D

## Manages 3D raycast painting on any imported MeshInstance3D hierarchy.
## Uses a 3D spatial grid, normal culling, and batched texture updates for smooth mobile performance.

signal stroke_started
signal model_hovered(hitting: bool)
signal history_changed
signal parts_changed

const TEX_SIZE := 1024
const GRID_CELL_SIZE := 0.22
const MAX_UNDO_STEPS := 15
const DEFAULT_BASE_COLOR := Color(0.92, 0.92, 0.94, 1.0)

@export var brush_radius: float = 0.12
@export var brush_color: Color = Color(0.92, 0.25, 0.25, 1.0)
@export var brush_hardness: float = 0.65
@export var brush_opacity: float = 1.0
@export var is_eraser: bool = false
@export var mirror_x: bool = false
@export var mirror_y: bool = false
@export var mirror_z: bool = false

var _targets: Array[Dictionary] = []
var _colliders: Dictionary = {} # collider_id -> target_index
var _has_last_hit := false
var _last_hit_pos := Vector3.ZERO
var _last_hit_normal := Vector3.UP
var _cursor_mesh: MeshInstance3D
var _visit_stamp := 0
var _visited_tris := PackedInt32Array()

var _undo_stack: Array[Array] = []
var _redo_stack: Array[Array] = []
var _pending_before: Array[Image] = []
var _stroke_modified_targets: Dictionary = {} # target_idx -> true


func _ready() -> void:
	_create_cursor()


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
	brush_radius = clampf(r, 0.02, 0.6)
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


func get_base_images() -> Array[Image]:
	var out: Array[Image] = []
	for t in _targets:
		out.append((t["base_image"] as Image).duplicate())
	return out


func set_base_images(imgs: Array[Image]) -> void:
	for i in range(mini(imgs.size(), _targets.size())):
		if imgs[i] != null:
			(_targets[i]["base_image"] as Image).copy_from(imgs[i])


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
	if not undo_entry.is_empty():
		_push_undo_entry(undo_entry)


func _push_undo_entry(entry: Array) -> void:
	_undo_stack.append(entry)
	if _undo_stack.size() > MAX_UNDO_STEPS:
		_undo_stack.pop_front()
	_redo_stack.clear()
	history_changed.emit()


func setup_model(model_root: Node3D) -> void:
	_targets.clear()
	_colliders.clear()
	_undo_stack.clear()
	_redo_stack.clear()
	_pending_before.clear()
	_stroke_modified_targets.clear()
	_has_last_hit = false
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
		# Force non-overlapping atlas UVs when untextured so extruded/overlapping UVs never bleed
		mi.mesh = ModelImporter.ensure_uvs_on_mesh(mi.mesh, existing_tex == null)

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
				src_img.resize(TEX_SIZE, TEX_SIZE, Image.INTERPOLATE_BILINEAR)
				img.copy_from(src_img)
			else:
				img.fill(DEFAULT_BASE_COLOR)
		else:
			img.fill(DEFAULT_BASE_COLOR)

		var base_img := img.duplicate()
		var tex := ImageTexture.create_from_image(img)

		var mat := StandardMaterial3D.new()
		mat.albedo_texture = tex
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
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

		var target_idx := _targets.size()
		var target_dict := {
			"mesh_instance": mi,
			"full_mesh": mi.mesh,
			"col_shape": col_shape,
			"image": img,
			"base_image": base_img,
			"texture": tex,
			"triangles": tris,
			"tri_visible": tri_visible,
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
	var hit := raycast_model(camera, screen_pos)
	if hit.is_empty():
		_has_last_hit = false
		if _cursor_mesh:
			_cursor_mesh.visible = false
		return false

	var hit_pos: Vector3 = hit["position"]
	var hit_normal: Vector3 = hit["normal"]
	if _cursor_mesh:
		_cursor_mesh.global_position = hit_pos
		_cursor_mesh.scale = Vector3.ONE * brush_radius
		_cursor_mesh.visible = true

	for target in _targets:
		target["dirty"] = false

	if not is_continuation or not _has_last_hit:
		stroke_started.emit()
		_dab_symmetrical(hit_pos, hit_normal)
	else:
		var dist := _last_hit_pos.distance_to(hit_pos)
		var step := maxf(brush_radius * 0.45, 0.02)
		if dist > step:
			var steps := mini(int(ceil(dist / step)), 8)
			for s in range(1, steps + 1):
				var t := float(s) / float(steps)
				_dab_symmetrical(_last_hit_pos.lerp(hit_pos, t), _last_hit_normal.lerp(hit_normal, t).normalized())
		else:
			_dab_symmetrical(hit_pos, hit_normal)

	# Batch GPU texture upload once per frame
	for target in _targets:
		if target["dirty"]:
			var tex: ImageTexture = target["texture"]
			tex.update(target["image"])
			target["dirty"] = false

	_last_hit_pos = hit_pos
	_last_hit_normal = hit_normal
	_has_last_hit = true
	return true


func _dab_sphere(center: Vector3, hit_normal: Vector3) -> void:
	var r := brush_radius
	var r_sq := r * r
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
		var modified := false

		_visit_stamp += 1
		var stamp := _visit_stamp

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

						# Snapshot before first pixel edit on this target in this stroke
						if not _stroke_modified_targets.has(target_idx):
							_ensure_before_snapshot(target_idx)

						if _paint_triangle(img, base_img, tri, center, r, r_sq):
							modified = true

		if modified:
			target["dirty"] = true


func _paint_triangle(img: Image, base_img: Image, tri: Dictionary, center: Vector3, r: float, r_sq: float) -> bool:
	var uv0: Vector2 = tri["uv0"]
	var uv1: Vector2 = tri["uv1"]
	var uv2: Vector2 = tri["uv2"]

	var min_u := minf(uv0.x, minf(uv1.x, uv2.x))
	var max_u := maxf(uv0.x, maxf(uv1.x, uv2.x))
	var min_v := minf(uv0.y, minf(uv1.y, uv2.y))
	var max_v := maxf(uv0.y, maxf(uv1.y, uv2.y))

	var px_min := clampi(int(floor(min_u * TEX_SIZE)) - 2, 0, TEX_SIZE - 1)
	var px_max := clampi(int(ceil(max_u * TEX_SIZE)) + 2, 0, TEX_SIZE - 1)
	var py_min := clampi(int(floor(min_v * TEX_SIZE)) - 2, 0, TEX_SIZE - 1)
	var py_max := clampi(int(ceil(max_v * TEX_SIZE)) + 2, 0, TEX_SIZE - 1)

	var v0: Vector3 = tri["v0"]
	var v1: Vector3 = tri["v1"]
	var v2: Vector3 = tri["v2"]

	var d0 := uv1 - uv0
	var d1 := uv2 - uv0
	var denom := d0.x * d1.y - d1.x * d0.y
	if absf(denom) < 1e-9:
		return false
	var inv_denom := 1.0 / denom

	var uv_span := maxf(max_u - min_u, max_v - min_v)
	var edge_margin := clampf(1.35 / maxf(uv_span * float(TEX_SIZE), 1.0), 0.04, 0.28)

	var changed := false
	var inv_tex := 1.0 / float(TEX_SIZE)
	var inv_r := 1.0 / r
	var inv_soft := 1.0 / maxf(1.0 - brush_hardness, 0.05)
	var target_rgb := Color(brush_color.r, brush_color.g, brush_color.b, 1.0)
	var brush_a := brush_color.a * brush_opacity
	var erase_mode := is_eraser

	for py in range(py_min, py_max + 1):
		var v_coord := (float(py) + 0.5) * inv_tex
		for px in range(px_min, px_max + 1):
			var u_coord := (float(px) + 0.5) * inv_tex
			var d2 := Vector2(u_coord, v_coord) - uv0

			var w1 := (d2.x * d1.y - d1.x * d2.y) * inv_denom
			var w2 := (d0.x * d2.y - d2.x * d0.y) * inv_denom
			var w0 := 1.0 - w1 - w2

			if w0 < -edge_margin or w1 < -edge_margin or w2 < -edge_margin:
				continue

			# Clamp gutter weights onto the triangle edge so border texels match the edge color
			var cw0 := maxf(w0, 0.0)
			var cw1 := maxf(w1, 0.0)
			var cw2 := maxf(w2, 0.0)
			var csum := cw0 + cw1 + cw2
			var p3d := (v0 * cw0 + v1 * cw1 + v2 * cw2) / maxf(csum, 1e-6)
			var dist_sq := p3d.distance_squared_to(center)
			if dist_sq > r_sq:
				continue

			var dist := sqrt(dist_sq)
			var t := clampf(1.0 - (dist * inv_r), 0.0, 1.0)
			var alpha := clampf(t * inv_soft, 0.0, 1.0)
			alpha = alpha * alpha * (3.0 - 2.0 * alpha) * brush_a

			var existing := img.get_pixel(px, py)
			var dst_col := base_img.get_pixel(px, py) if erase_mode else target_rgb
			var blended := existing.lerp(dst_col, alpha)
			img.set_pixel(px, py, blended)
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


func _dab_symmetrical(center: Vector3, hit_normal: Vector3) -> void:
	for p in _get_symmetrical_points(center):
		_dab_sphere(p, hit_normal)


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
		# Find closest target & triangle for this point (direct hit or mirrored)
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
				var center: Vector3 = ((tri["v0"] as Vector3) + (tri["v1"] as Vector3) + (tri["v2"] as Vector3)) / 3.0
				var d_sq := center.distance_squared_to(p)
				if d_sq < best_dist_sq:
					best_dist_sq = d_sq
					best_target_idx = ti
					best_tri_idx = tri_idx

		if best_target_idx < 0 or best_tri_idx < 0 or best_dist_sq > 0.25:
			continue

		var target := _targets[best_target_idx]
		var island := _get_connected_island(target, best_tri_idx)
		if island.is_empty():
			continue

		var img: Image = target["image"]
		# Snapshot once per target before modifying
		var already_snapped := false
		for item in undo_entry:
			if item["idx"] == best_target_idx:
				already_snapped = true
				break
		if not already_snapped:
			undo_entry.append({"idx": best_target_idx, "image": img.duplicate()})

		var tris: Array[Dictionary] = target["triangles"]
		for tri_i in island:
			_fill_triangle(img, tris[tri_i], target_rgb, fill_alpha)
		(target["texture"] as ImageTexture).update(img)
		filled_any = true

	if filled_any and not undo_entry.is_empty():
		_push_undo_entry(undo_entry)
	return filled_any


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
				"tri_count": (p["tris"] as PackedInt32Array).size()
			})
	return out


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
		col_shape.disabled = true
		return

	mi.visible = true
	if vis_count == parts.size():
		mi.mesh = full_mesh
		var trimesh := full_mesh.create_trimesh_shape()
		if trimesh != null:
			trimesh.backface_collision = true
			col_shape.shape = trimesh
		col_shape.disabled = false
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

	var trimesh := vis_mesh.create_trimesh_shape()
	if trimesh != null:
		trimesh.backface_collision = true
		col_shape.shape = trimesh
		col_shape.disabled = false
	else:
		col_shape.disabled = true


func _fill_triangle(img: Image, tri: Dictionary, target_rgb: Color, alpha: float) -> void:
	var uv0: Vector2 = tri["uv0"]
	var uv1: Vector2 = tri["uv1"]
	var uv2: Vector2 = tri["uv2"]

	var min_u := minf(uv0.x, minf(uv1.x, uv2.x))
	var max_u := maxf(uv0.x, maxf(uv1.x, uv2.x))
	var min_v := minf(uv0.y, minf(uv1.y, uv2.y))
	var max_v := maxf(uv0.y, maxf(uv1.y, uv2.y))

	var px_min := clampi(int(floor(min_u * TEX_SIZE)) - 2, 0, TEX_SIZE - 1)
	var px_max := clampi(int(ceil(max_u * TEX_SIZE)) + 2, 0, TEX_SIZE - 1)
	var py_min := clampi(int(floor(min_v * TEX_SIZE)) - 2, 0, TEX_SIZE - 1)
	var py_max := clampi(int(ceil(max_v * TEX_SIZE)) + 2, 0, TEX_SIZE - 1)

	var d0 := uv1 - uv0
	var d1 := uv2 - uv0
	var denom := d0.x * d1.y - d1.x * d0.y
	if absf(denom) < 1e-9:
		return
	var inv_denom := 1.0 / denom
	var uv_span := maxf(max_u - min_u, max_v - min_v)
	var edge_margin := clampf(1.35 / maxf(uv_span * float(TEX_SIZE), 1.0), 0.04, 0.28)
	var inv_tex := 1.0 / float(TEX_SIZE)

	for py in range(py_min, py_max + 1):
		var v_coord := (float(py) + 0.5) * inv_tex
		for px in range(px_min, px_max + 1):
			var u_coord := (float(px) + 0.5) * inv_tex
			var d2 := Vector2(u_coord, v_coord) - uv0
			var w1 := (d2.x * d1.y - d1.x * d2.y) * inv_denom
			var w2 := (d0.x * d2.y - d2.x * d0.y) * inv_denom
			var w0 := 1.0 - w1 - w2
			if w0 < -edge_margin or w1 < -edge_margin or w2 < -edge_margin:
				continue
			if alpha >= 0.99:
				img.set_pixel(px, py, target_rgb)
			else:
				var existing := img.get_pixel(px, py)
				img.set_pixel(px, py, existing.lerp(target_rgb, alpha))

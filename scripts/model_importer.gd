class_name ModelImporter
extends RefCounted

## Imports .gltf, .glb, .obj, and .fbx files at runtime, normalizes their size/center,
## and prepares each MeshInstance3D for 3D texture painting and raycast collision.

const TARGET_MODEL_SIZE := 2.0
const PAINT_TEX_SIZE := 512
const DEFAULT_BASE_COLOR := Color(0.92, 0.92, 0.94, 1.0)


static func import_model(path: String) -> Dictionary:
	var local_path := path
	var temp_path := ""
	var ext := path.uri_decode().get_extension().to_lower()

	if path.begins_with("content://"):
		var f := FileAccess.open(path, FileAccess.READ)
		if f == null:
			return {"ok": false, "error": "Cannot read selected file (error %d)." % FileAccess.get_open_error(), "node": null}
		var bytes := f.get_buffer(f.get_length())
		f.close()
		if bytes.is_empty():
			return {"ok": false, "error": "Selected file is empty.", "node": null}

		if ext not in ["glb", "gltf", "obj", "fbx"]:
			ext = _detect_format_from_bytes(bytes)
		if ext.is_empty():
			return {"ok": false, "error": "Could not detect 3D format. Use .glb, .gltf, .obj, or .fbx.", "node": null}

		DirAccess.make_dir_recursive_absolute("user://imports")
		temp_path = "user://imports/_temp_import.%s" % ext
		var out_f := FileAccess.open(temp_path, FileAccess.WRITE)
		if out_f == null:
			return {"ok": false, "error": "Failed to stage file locally (error %d)." % FileAccess.get_open_error(), "node": null}
		out_f.store_buffer(bytes)
		out_f.close()
		local_path = temp_path

	var root: Node3D = null
	var err_msg := ""

	match ext:
		"gltf", "glb":
			var gltf := GLTFDocument.new()
			var state := GLTFState.new()
			var err := gltf.append_from_file(local_path, state)
			if err != OK:
				err_msg = "Failed to load glTF/GLB (error %d)." % err
			else:
				root = gltf.generate_scene(state)
		"fbx":
			if ClassDB.class_exists("FBXDocument") and ClassDB.class_exists("FBXState"):
				var fbx = ClassDB.instantiate("FBXDocument")
				var state = ClassDB.instantiate("FBXState")
				var err: int = fbx.append_from_file(local_path, state)
				if err != OK:
					err_msg = "Failed to load FBX (error %d)." % err
				else:
					root = fbx.generate_scene(state)
			else:
				err_msg = "FBX runtime importer is not available in this Godot build."
		"obj":
			var mesh := ObjLoader.load_from_file(local_path)
			if mesh == null:
				err_msg = "Failed to parse OBJ file."
			else:
				root = Node3D.new()
				root.name = path.uri_decode().get_file().get_basename()
				if root.name.is_empty():
					root.name = "ImportedOBJ"
				var mi := MeshInstance3D.new()
				mi.name = "ObjMesh"
				mi.mesh = mesh
				root.add_child(mi)
		_:
			err_msg = "Unsupported format '.%s'. Use .glb, .gltf, .obj, or .fbx." % ext

	if not temp_path.is_empty() and FileAccess.file_exists(temp_path):
		DirAccess.remove_absolute(temp_path)

	if root == null:
		return {"ok": false, "error": err_msg, "node": null}

	return {"ok": true, "error": "", "node": root}


static func _detect_format_from_bytes(bytes: PackedByteArray) -> String:
	if bytes.size() >= 4 and bytes[0] == 0x67 and bytes[1] == 0x6C and bytes[2] == 0x54 and bytes[3] == 0x46:
		return "glb"
	var head := bytes.slice(0, mini(bytes.size(), 512)).get_string_from_utf8()
	if head.begins_with("Kaydara FBX Binary"):
		return "fbx"
	var trimmed := head.strip_edges()
	if trimmed.begins_with("{") and (trimmed.contains("\"asset\"") or trimmed.contains("\"scenes\"") or trimmed.contains("\"nodes\"")):
		return "gltf"
	for line in head.split("\n"):
		var l := line.strip_edges()
		if l.begins_with("v ") or l.begins_with("vn ") or l.begins_with("vt ") or l.begins_with("f ") or l.begins_with("mtllib ") or l.begins_with("o "):
			return "obj"
	return ""


static func prepare_and_normalize_model(root: Node3D) -> void:
	_bake_skinned_meshes(root)
	_normalize_model(root)


static func _bake_skinned_meshes(root: Node3D) -> void:
	var meshes := _collect_meshes(root)
	for mi in meshes:
		if mi.mesh == null or mi.skin == null:
			continue
		var skel := mi.get_node_or_null(mi.skeleton) as Skeleton3D
		if skel == null:
			continue

		var skin := mi.skin
		var bind_count := skin.get_bind_count()
		if bind_count == 0:
			continue

		var skel_to_mi := mi.global_transform.affine_inverse() * skel.global_transform
		var bind_mats: Array[Transform3D] = []
		bind_mats.resize(bind_count)
		for b in range(bind_count):
			var bone_idx := skin.get_bind_bone(b)
			if bone_idx < 0:
				bone_idx = skel.find_bone(skin.get_bind_name(b))
			if bone_idx >= 0 and bone_idx < skel.get_bone_count():
				bind_mats[b] = skel_to_mi * skel.get_bone_global_pose(bone_idx) * skin.get_bind_pose(b)
			else:
				bind_mats[b] = skel_to_mi

		var baked_mesh := ArrayMesh.new()
		for surf_idx in range(mi.mesh.get_surface_count()):
			var arrays := mi.mesh.surface_get_arrays(surf_idx)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			if verts.is_empty():
				continue
			var bones = arrays[Mesh.ARRAY_BONES]
			var weights = arrays[Mesh.ARRAY_WEIGHTS]
			if bones == null or weights == null or bones.is_empty() or weights.is_empty():
				var mat_keep := mi.mesh.surface_get_material(surf_idx)
				baked_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				if mat_keep != null:
					baked_mesh.surface_set_material(surf_idx, mat_keep)
				continue

			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
			var stride: int = bones.size() / verts.size()
			var new_verts := PackedVector3Array()
			new_verts.resize(verts.size())
			var new_normals := PackedVector3Array()
			if not normals.is_empty():
				new_normals.resize(normals.size())

			for vi in range(verts.size()):
				var v := verts[vi]
				var n := normals[vi] if vi < normals.size() else Vector3.UP
				var out_v := Vector3.ZERO
				var out_n := Vector3.ZERO
				var total_w := 0.0
				var base := vi * stride
				for k in range(stride):
					var w: float = weights[base + k]
					if w <= 0.0001:
						continue
					var b_idx: int = bones[base + k]
					if b_idx >= 0 and b_idx < bind_count:
						var m := bind_mats[b_idx]
						out_v += (m * v) * w
						out_n += (m.basis * n) * w
						total_w += w
				if total_w > 0.0001:
					new_verts[vi] = out_v / total_w
					if not new_normals.is_empty():
						new_normals[vi] = out_n.normalized()
				else:
					new_verts[vi] = skel_to_mi * v
					if not new_normals.is_empty():
						new_normals[vi] = (skel_to_mi.basis * n).normalized()

			arrays[Mesh.ARRAY_VERTEX] = new_verts
			if not new_normals.is_empty():
				arrays[Mesh.ARRAY_NORMAL] = new_normals
			arrays[Mesh.ARRAY_BONES] = null
			arrays[Mesh.ARRAY_WEIGHTS] = null

			var mat := mi.mesh.surface_get_material(surf_idx)
			baked_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			if mat != null:
				baked_mesh.surface_set_material(surf_idx, mat)

		mi.mesh = baked_mesh
		mi.skin = null
		mi.skeleton = NodePath()


static func create_sample_model(kind: String = "sphere") -> Node3D:
	var root := Node3D.new()
	root.name = "Sample_%s" % kind

	var mi := MeshInstance3D.new()
	mi.name = "SampleMesh"

	var prim: PrimitiveMesh
	match kind:
		"cube":
			var box := BoxMesh.new()
			box.size = Vector3(1.5, 1.5, 1.5)
			box.subdivide_width = 4
			box.subdivide_height = 4
			box.subdivide_depth = 4
			prim = box
		"torus":
			var torus := TorusMesh.new()
			torus.inner_radius = 0.45
			torus.outer_radius = 1.0
			torus.rings = 48
			torus.ring_segments = 24
			prim = torus
		_:
			var sphere := SphereMesh.new()
			sphere.radius = 1.0
			sphere.height = 2.0
			sphere.radial_segments = 48
			sphere.rings = 24
			prim = sphere

	# Convert PrimitiveMesh to ArrayMesh so triangle/UV data is directly accessible
	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, prim.get_mesh_arrays())
	mi.mesh = arr_mesh
	root.add_child(mi)

	_normalize_model(root)
	return root


static func _normalize_model(root: Node3D) -> void:
	var meshes := _collect_meshes(root)
	if meshes.is_empty():
		return

	# Compute combined world-space AABB relative to root
	var combined_aabb := AABB()
	var first := true
	for mi in meshes:
		if mi.mesh == null:
			continue
		var local_aabb := mi.mesh.get_aabb()
		var xform := _get_relative_transform(root, mi)
		var world_aabb := xform * local_aabb
		if first:
			combined_aabb = world_aabb
			first = false
		else:
			combined_aabb = combined_aabb.merge(world_aabb)

	if first:
		return

	var center := combined_aabb.get_center()
	var max_dim := maxf(maxf(combined_aabb.size.x, combined_aabb.size.y), maxf(combined_aabb.size.z, 0.0001))
	var scale_factor := TARGET_MODEL_SIZE / max_dim

	# Wrap existing children in a pivot so root stays at origin with identity transform
	var pivot := Node3D.new()
	pivot.name = "ModelPivot"
	var children := root.get_children()
	for child in children:
		root.remove_child(child)
		pivot.add_child(child)
	root.add_child(pivot)

	pivot.scale = Vector3.ONE * scale_factor
	pivot.position = -center * scale_factor


static func _collect_meshes(node: Node) -> Array[MeshInstance3D]:
	var result: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		result.append(node)
	for child in node.get_children():
		result.append_array(_collect_meshes(child))
	return result


static func _get_relative_transform(ancestor: Node3D, target: Node3D) -> Transform3D:
	var chain: Array[Node3D] = []
	var curr: Node = target
	while curr != null and curr != ancestor:
		if curr is Node3D:
			chain.append(curr)
		curr = curr.get_parent()

	var xform := Transform3D.IDENTITY
	for i in range(chain.size() - 1, -1, -1):
		xform = xform * chain[i].transform
	return xform


static func ensure_uvs_on_mesh(mesh: Mesh, force_atlas: bool = false, tex_size: int = 512) -> ArrayMesh:
	if mesh == null:
		return null

	var needs_atlas := force_atlas or _mesh_needs_atlas_uvs(mesh)
	if not needs_atlas:
		var kept_mesh := ArrayMesh.new()
		for surf_idx in range(mesh.get_surface_count()):
			var arrays := mesh.surface_get_arrays(surf_idx)
			var mat := mesh.surface_get_material(surf_idx)
			kept_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			if mat != null:
				kept_mesh.surface_set_material(surf_idx, mat)
		return kept_mesh

	return _build_non_overlapping_atlas_mesh(mesh, tex_size)


static func _mesh_needs_atlas_uvs(mesh: Mesh) -> bool:
	for surf_idx in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surf_idx)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs = arrays[Mesh.ARRAY_TEX_UV]
		if verts.is_empty():
			continue
		if uvs == null or (uvs as PackedVector2Array).is_empty():
			return true

		var uv_arr: PackedVector2Array = uvs
		var indices = arrays[Mesh.ARRAY_INDEX]
		var tri_count: int = (indices.size() / 3) if (indices != null and indices.size() > 0) else (verts.size() / 3)

		for t in range(tri_count):
			var i0: int = indices[t * 3] if (indices != null and indices.size() > 0) else (t * 3)
			var i1: int = indices[t * 3 + 1] if (indices != null and indices.size() > 0) else (t * 3 + 1)
			var i2: int = indices[t * 3 + 2] if (indices != null and indices.size() > 0) else (t * 3 + 2)
			var uv0 := uv_arr[i0]
			var uv1 := uv_arr[i1]
			var uv2 := uv_arr[i2]

			# Check out-of-bounds UVs
			for u in [uv0, uv1, uv2]:
				if u.x < -0.02 or u.x > 1.02 or u.y < -0.02 or u.y > 1.02:
					return true

			# Check degenerate/zero-area UVs (common on extruded surfaces!)
			var d0 := uv1 - uv0
			var d1 := uv2 - uv0
			if absf(d0.x * d1.y - d1.x * d0.y) < 1e-7:
				return true

	return false


static func _build_non_overlapping_atlas_mesh(mesh: Mesh, tex_size: int = 512) -> ArrayMesh:
	var new_mesh := ArrayMesh.new()
	for surf_idx in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surf_idx)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var indices = arrays[Mesh.ARRAY_INDEX]

		if verts.is_empty():
			continue

		var out_verts := PackedVector3Array()
		var out_normals := PackedVector3Array()
		var out_uvs := PackedVector2Array()

		var tri_count: int = (indices.size() / 3) if (indices != null and indices.size() > 0) else (verts.size() / 3)
		if tri_count <= 0:
			continue

		out_verts.resize(tri_count * 3)
		out_normals.resize(tri_count * 3)
		out_uvs.resize(tri_count * 3)

		var tri_p0: Array[Vector2] = []
		var tri_p1: Array[Vector2] = []
		var tri_p2: Array[Vector2] = []
		var tri_sizes: Array[Vector2] = []
		tri_p0.resize(tri_count)
		tri_p1.resize(tri_count)
		tri_p2.resize(tri_count)
		tri_sizes.resize(tri_count)

		var total_area := 0.0
		var order: Array[int] = []
		order.resize(tri_count)

		for t in range(tri_count):
			order[t] = t
			var i0: int = indices[t * 3] if (indices != null and indices.size() > 0) else (t * 3)
			var i1: int = indices[t * 3 + 1] if (indices != null and indices.size() > 0) else (t * 3 + 1)
			var i2: int = indices[t * 3 + 2] if (indices != null and indices.size() > 0) else (t * 3 + 2)

			var v0 := verts[i0]
			var v1 := verts[i1]
			var v2 := verts[i2]
			var face_n := (v2 - v0).cross(v1 - v0).normalized()
			if face_n.length_squared() < 1e-6:
				face_n = Vector3.UP

			var base := t * 3
			out_verts[base] = v0
			out_verts[base + 1] = v1
			out_verts[base + 2] = v2
			out_normals[base] = normals[i0] if i0 < normals.size() else face_n
			out_normals[base + 1] = normals[i1] if i1 < normals.size() else face_n
			out_normals[base + 2] = normals[i2] if i2 < normals.size() else face_n

			# Axis-aligned orthogonal projection so adjacent faces share the same square pixel grid
			var an := face_n.abs()
			var p0: Vector2
			var p1: Vector2
			var p2: Vector2
			if an.x >= an.y and an.x >= an.z:
				p0 = Vector2(v0.z, v0.y)
				p1 = Vector2(v1.z, v1.y)
				p2 = Vector2(v2.z, v2.y)
			elif an.y >= an.x and an.y >= an.z:
				p0 = Vector2(v0.x, v0.z)
				p1 = Vector2(v1.x, v1.z)
				p2 = Vector2(v2.x, v2.z)
			else:
				p0 = Vector2(v0.x, v0.y)
				p1 = Vector2(v1.x, v1.y)
				p2 = Vector2(v2.x, v2.y)

			var min_p := Vector2(minf(p0.x, minf(p1.x, p2.x)), minf(p0.y, minf(p1.y, p2.y)))
			var max_p := Vector2(maxf(p0.x, maxf(p1.x, p2.x)), maxf(p0.y, maxf(p1.y, p2.y)))
			var sz := (max_p - min_p).max(Vector2(0.002, 0.002))

			tri_p0[t] = p0 - min_p
			tri_p1[t] = p1 - min_p
			tri_p2[t] = p2 - min_p
			tri_sizes[t] = sz
			total_area += sz.x * sz.y

		# Sort tallest triangles first for tight shelf packing
		order.sort_custom(func(a: int, b: int) -> bool:
			return tri_sizes[a].y > tri_sizes[b].y
		)

		var pad := maxf(0.0028, 2.2 / float(maxi(tex_size, 128)))
		var uv_scale := sqrt(0.62 / maxf(total_area, 1e-6))
		var packed := false
		for _attempt in range(6):
			var cur_x := pad
			var cur_y := pad
			var shelf_h := 0.0
			var overflow := false

			for t in order:
				var sz: Vector2 = tri_sizes[t] * uv_scale
				var w := sz.x
				var h := sz.y
				if w > 1.0 - pad * 2.0:
					overflow = true
					break
				if cur_x + w + pad > 1.0:
					cur_x = pad
					cur_y += shelf_h + pad
					shelf_h = 0.0
				if cur_y + h + pad > 1.0:
					overflow = true
					break

				var base := t * 3
				var origin := Vector2(cur_x, cur_y)
				out_uvs[base] = origin + tri_p0[t] * uv_scale
				out_uvs[base + 1] = origin + tri_p1[t] * uv_scale
				out_uvs[base + 2] = origin + tri_p2[t] * uv_scale

				cur_x += w + pad
				shelf_h = maxf(shelf_h, h)

			if not overflow:
				packed = true
				break
			uv_scale *= 0.84

		# Fallback uniform grid if an extreme mesh still overflowed
		if not packed:
			var grid_side := maxi(1, ceili(sqrt(float(tri_count))))
			var cell_size := 1.0 / float(grid_side)
			var c_pad := clampf(cell_size * 0.08, 0.0015, cell_size * 0.14)
			var usable := maxf(cell_size - c_pad * 2.0, 0.0001)
			for t in range(tri_count):
				var cx := t % grid_side
				var cy := t / grid_side
				var origin := Vector2(float(cx) * cell_size + c_pad, float(cy) * cell_size + c_pad)
				var sz: Vector2 = tri_sizes[t]
				var s := usable / maxf(sz.x, sz.y)
				var base := t * 3
				out_uvs[base] = origin + tri_p0[t] * s
				out_uvs[base + 1] = origin + tri_p1[t] * s
				out_uvs[base + 2] = origin + tri_p2[t] * s

		var new_arrays := []
		new_arrays.resize(Mesh.ARRAY_MAX)
		new_arrays[Mesh.ARRAY_VERTEX] = out_verts
		new_arrays[Mesh.ARRAY_NORMAL] = out_normals
		new_arrays[Mesh.ARRAY_TEX_UV] = out_uvs

		var mat := mesh.surface_get_material(surf_idx)
		new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, new_arrays)
		if mat != null:
			new_mesh.surface_set_material(surf_idx, mat)

	return new_mesh

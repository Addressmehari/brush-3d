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
	if kind == "frame":
		var frame_root: Node3D = null
		if ResourceLoader.exists("res://assets/models/frame.glb"):
			var packed := ResourceLoader.load("res://assets/models/frame.glb")
			if packed is PackedScene:
				var inst := (packed as PackedScene).instantiate()
				if inst is Node3D:
					frame_root = inst as Node3D
		if frame_root == null:
			var imp := import_model("res://assets/models/frame.glb")
			if imp["ok"] and imp["node"] is Node3D:
				frame_root = imp["node"] as Node3D
		if frame_root != null:
			frame_root.name = "Sample_frame"
			frame_root.scene_file_path = ""
			return frame_root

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
	if root.get_node_or_null("ModelPivot") != null:
		return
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

	var needs_atlas := force_atlas or _mesh_needs_atlas_uvs(mesh, tex_size)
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


static func _mesh_needs_atlas_uvs(mesh: Mesh, tex_size: int = 512) -> bool:
	var occ_res := clampi(tex_size, 256, 1024)
	var occ := PackedInt32Array()
	occ.resize(occ_res * occ_res)
	occ.fill(-1)
	var global_tri := 0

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
			var denom := d0.x * d1.y - d1.x * d0.y
			if absf(denom) < 1e-7:
				return true

			# Check extreme UV stretching (causes long needle streaks along cylinders/bevels)
			var e0 := verts[i0].distance_to(verts[i1])
			var e1 := verts[i1].distance_to(verts[i2])
			var e2 := verts[i2].distance_to(verts[i0])
			if e0 > 1e-4 and e1 > 1e-4 and e2 > 1e-4:
				var r0 := uv0.distance_to(uv1) / e0
				var r1 := uv1.distance_to(uv2) / e1
				var r2 := uv2.distance_to(uv0) / e2
				var r_max := maxf(r0, maxf(r1, r2))
				var r_min := minf(r0, minf(r1, r2))
				if r_min <= 1e-6 or (r_max / r_min) > 8.0:
					return true

			# Check overlapping UVs on an occupancy grid
			var inv_denom := 1.0 / denom
			var min_u := clampf(minf(uv0.x, minf(uv1.x, uv2.x)), 0.0, 1.0)
			var max_u := clampf(maxf(uv0.x, maxf(uv1.x, uv2.x)), 0.0, 1.0)
			var min_v := clampf(minf(uv0.y, minf(uv1.y, uv2.y)), 0.0, 1.0)
			var max_v := clampf(maxf(uv0.y, maxf(uv1.y, uv2.y)), 0.0, 1.0)

			var gx_min := clampi(int(floor(min_u * float(occ_res))), 0, occ_res - 1)
			var gx_max := clampi(int(floor(max_u * float(occ_res))), 0, occ_res - 1)
			var gy_min := clampi(int(floor(min_v * float(occ_res))), 0, occ_res - 1)
			var gy_max := clampi(int(floor(max_v * float(occ_res))), 0, occ_res - 1)

			var c_uv := (uv0 + uv1 + uv2) / 3.0
			var cx := clampi(int(floor(c_uv.x * float(occ_res))), 0, occ_res - 1)
			var cy := clampi(int(floor(c_uv.y * float(occ_res))), 0, occ_res - 1)
			var c_idx := cy * occ_res + cx
			if occ[c_idx] != -1 and occ[c_idx] != global_tri:
				return true

			for gy in range(gy_min, gy_max + 1):
				var v_coord := (float(gy) + 0.5) / float(occ_res)
				var row_off := gy * occ_res
				for gx in range(gx_min, gx_max + 1):
					var u_coord := (float(gx) + 0.5) / float(occ_res)
					var d2 := Vector2(u_coord, v_coord) - uv0
					var w1 := (d2.x * d1.y - d1.x * d2.y) * inv_denom
					var w2 := (d0.x * d2.y - d2.x * d0.y) * inv_denom
					var w0 := 1.0 - w1 - w2
					if w0 > 0.02 and w1 > 0.02 and w2 > 0.02:
						var cell_idx := row_off + gx
						if occ[cell_idx] != -1 and occ[cell_idx] != global_tri:
							return true
						occ[cell_idx] = global_tri

			if occ[c_idx] == -1:
				occ[c_idx] = global_tri
			global_tri += 1

	return false


static func _edge_key_3i(a: Vector3i, b: Vector3i) -> String:
	var first := a
	var second := b
	if b.x < a.x or (b.x == a.x and (b.y < a.y or (b.y == a.y and b.z < a.z))):
		first = b
		second = a
	return "%d,%d,%d|%d,%d,%d" % [first.x, first.y, first.z, second.x, second.y, second.z]


static func _build_non_overlapping_atlas_mesh(mesh: Mesh, tex_size: int = 512) -> ArrayMesh:
	var new_mesh := ArrayMesh.new()
	var surf_records: Array[Dictionary] = []
	var all_v0: PackedVector3Array = PackedVector3Array()
	var all_v1: PackedVector3Array = PackedVector3Array()
	var all_v2: PackedVector3Array = PackedVector3Array()
	var all_fn: PackedVector3Array = PackedVector3Array()
	var all_area: PackedFloat32Array = PackedFloat32Array()

	for surf_idx in range(mesh.get_surface_count()):
		var arrays := mesh.surface_get_arrays(surf_idx)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
		var indices = arrays[Mesh.ARRAY_INDEX]

		if verts.is_empty():
			continue

		var tri_count: int = (indices.size() / 3) if (indices != null and indices.size() > 0) else (verts.size() / 3)
		if tri_count <= 0:
			continue

		var out_verts := PackedVector3Array()
		var out_normals := PackedVector3Array()
		out_verts.resize(tri_count * 3)
		out_normals.resize(tri_count * 3)

		var start_tri := all_v0.size()
		for t in range(tri_count):
			var i0: int = indices[t * 3] if (indices != null and indices.size() > 0) else (t * 3)
			var i1: int = indices[t * 3 + 1] if (indices != null and indices.size() > 0) else (t * 3 + 1)
			var i2: int = indices[t * 3 + 2] if (indices != null and indices.size() > 0) else (t * 3 + 2)

			var v0 := verts[i0]
			var v1 := verts[i1]
			var v2 := verts[i2]
			var cross_v := (v2 - v0).cross(v1 - v0)
			var area := cross_v.length() * 0.5
			var face_n := cross_v.normalized() if area > 1e-6 else Vector3.UP

			var base := t * 3
			out_verts[base] = v0
			out_verts[base + 1] = v1
			out_verts[base + 2] = v2
			out_normals[base] = normals[i0] if i0 < normals.size() else face_n
			out_normals[base + 1] = normals[i1] if i1 < normals.size() else face_n
			out_normals[base + 2] = normals[i2] if i2 < normals.size() else face_n

			all_v0.append(v0)
			all_v1.append(v1)
			all_v2.append(v2)
			all_fn.append(face_n)
			all_area.append(area)

		surf_records.append({
			"surf_idx": surf_idx,
			"mat": mesh.surface_get_material(surf_idx),
			"verts": out_verts,
			"normals": out_normals,
			"start_tri": start_tri,
			"tri_count": tri_count,
		})

	var total_tris := all_v0.size()
	if total_tris == 0:
		return new_mesh

	# Build shared-edge adjacency across triangles so connected faces stay in one UV chart
	var edge_map: Dictionary = {}
	var neighbors: Array = []
	neighbors.resize(total_tris)
	for t in range(total_tris):
		neighbors[t] = []
		var q0 := Vector3i(int(round(all_v0[t].x * 1000.0)), int(round(all_v0[t].y * 1000.0)), int(round(all_v0[t].z * 1000.0)))
		var q1 := Vector3i(int(round(all_v1[t].x * 1000.0)), int(round(all_v1[t].y * 1000.0)), int(round(all_v1[t].z * 1000.0)))
		var q2 := Vector3i(int(round(all_v2[t].x * 1000.0)), int(round(all_v2[t].y * 1000.0)), int(round(all_v2[t].z * 1000.0)))
		var k0 := _edge_key_3i(q0, q1)
		var k1 := _edge_key_3i(q1, q2)
		var k2 := _edge_key_3i(q2, q0)
		for k in [k0, k1, k2]:
			if not edge_map.has(k):
				edge_map[k] = []
			(edge_map[k] as Array).append(t)

	for tris_on_edge in edge_map.values():
		var arr: Array = tris_on_edge
		if arr.size() == 2:
			var a: int = arr[0]
			var b: int = arr[1]
			(neighbors[a] as Array).append(b)
			(neighbors[b] as Array).append(a)
		elif arr.size() > 2:
			for ia in range(arr.size()):
				var a: int = arr[ia]
				for ib in range(ia + 1, arr.size()):
					var b: int = arr[ib]
					(neighbors[a] as Array).append(b)
					(neighbors[b] as Array).append(a)

	# Group connected faces within ~63 deg of seed normal into continuous UV charts
	var tri_assigned := PackedByteArray()
	tri_assigned.resize(total_tris)
	tri_assigned.fill(0)

	var charts: Array[Dictionary] = []
	var total_chart_area := 0.0

	for seed_ti in range(total_tris):
		if tri_assigned[seed_ti] != 0:
			continue
		tri_assigned[seed_ti] = 1
		var seed_n := all_fn[seed_ti]
		var queue: Array[int] = [seed_ti]
		var chart_tris: Array[int] = []
		var avg_n := Vector3.ZERO
		var head := 0

		while head < queue.size():
			var curr: int = queue[head]
			head += 1
			chart_tris.append(curr)
			avg_n += all_fn[curr] * maxf(all_area[curr], 1e-5)

			for nb_val in (neighbors[curr] as Array):
				var nb: int = nb_val
				if tri_assigned[nb] != 0:
					continue
				if all_fn[nb].dot(seed_n) >= 0.45:
					tri_assigned[nb] = 1
					queue.append(nb)

		var chart_n := avg_n.normalized() if avg_n.length_squared() > 1e-8 else seed_n
		var up_ref := Vector3.UP if absf(chart_n.y) < 0.9 else Vector3.RIGHT
		var tangent := up_ref.cross(chart_n).normalized()
		var bitangent := chart_n.cross(tangent).normalized()

		var local_p0: Array[Vector2] = []
		var local_p1: Array[Vector2] = []
		var local_p2: Array[Vector2] = []
		local_p0.resize(chart_tris.size())
		local_p1.resize(chart_tris.size())
		local_p2.resize(chart_tris.size())

		var min_p := Vector2(INF, INF)
		var max_p := Vector2(-INF, -INF)

		for i in range(chart_tris.size()):
			var ti: int = chart_tris[i]
			var v0 := all_v0[ti]
			var v1 := all_v1[ti]
			var v2 := all_v2[ti]
			var p0 := Vector2(v0.dot(tangent), v0.dot(bitangent))
			var p1 := Vector2(v1.dot(tangent), v1.dot(bitangent))
			var p2 := Vector2(v2.dot(tangent), v2.dot(bitangent))
			local_p0[i] = p0
			local_p1[i] = p1
			local_p2[i] = p2
			min_p = min_p.min(p0).min(p1).min(p2)
			max_p = max_p.max(p0).max(p1).max(p2)

		var sz := (max_p - min_p).max(Vector2(0.002, 0.002))
		var rotate_90 := sz.y > sz.x
		for i in range(chart_tris.size()):
			var q0 := local_p0[i] - min_p
			var q1 := local_p1[i] - min_p
			var q2 := local_p2[i] - min_p
			if rotate_90:
				local_p0[i] = Vector2(q0.y, q0.x)
				local_p1[i] = Vector2(q1.y, q1.x)
				local_p2[i] = Vector2(q2.y, q2.x)
			else:
				local_p0[i] = q0
				local_p1[i] = q1
				local_p2[i] = q2
		if rotate_90:
			sz = Vector2(sz.y, sz.x)

		total_chart_area += sz.x * sz.y
		charts.append({
			"tris": chart_tris,
			"p0": local_p0,
			"p1": local_p1,
			"p2": local_p2,
			"size": sz
		})

	var all_uvs := PackedVector2Array()
	all_uvs.resize(total_tris * 3)

	var chart_count := charts.size()
	var order: Array[int] = []
	order.resize(chart_count)
	for c in range(chart_count):
		order[c] = c

	# Sort tallest charts first for tight shelf packing
	order.sort_custom(func(a: int, b: int) -> bool:
		return (charts[a]["size"] as Vector2).y > (charts[b]["size"] as Vector2).y
	)

	var pad := maxf(0.004, 3.5 / float(maxi(tex_size, 128)))
	var max_w := 0.001
	var max_h := 0.001
	for ch in charts:
		var csz: Vector2 = ch["size"]
		max_w = maxf(max_w, csz.x)
		max_h = maxf(max_h, csz.y)
	var usable_span := maxf(1.0 - pad * 2.0, 0.1)
	var uv_scale := minf(sqrt(0.72 / maxf(total_chart_area, 1e-6)), minf(usable_span / max_w, usable_span / max_h))
	var packed := false
	for attempt in range(36):
		var cur_pad := pad if attempt < 18 else maxf(0.003, 3.0 / float(maxi(tex_size, 128)))
		var cur_x := cur_pad
		var cur_y := cur_pad
		var shelf_h := 0.0
		var overflow := false

		for ci in order:
			var ch: Dictionary = charts[ci]
			var sz: Vector2 = (ch["size"] as Vector2) * uv_scale
			var w := sz.x
			var h := sz.y
			if w > 1.0 - cur_pad * 2.0:
				overflow = true
				break
			if cur_x + w + cur_pad > 1.0:
				cur_x = cur_pad
				cur_y += shelf_h + cur_pad
				shelf_h = 0.0
			if cur_y + h + cur_pad > 1.0:
				overflow = true
				break

			var origin := Vector2(cur_x, cur_y)
			var c_tris: Array[int] = ch["tris"]
			var lp0: Array[Vector2] = ch["p0"]
			var lp1: Array[Vector2] = ch["p1"]
			var lp2: Array[Vector2] = ch["p2"]
			for i in range(c_tris.size()):
				var base := c_tris[i] * 3
				all_uvs[base] = origin + lp0[i] * uv_scale
				all_uvs[base + 1] = origin + lp1[i] * uv_scale
				all_uvs[base + 2] = origin + lp2[i] * uv_scale

			cur_x += w + cur_pad
			shelf_h = maxf(shelf_h, h)

		if not overflow:
			packed = true
			break
		uv_scale *= 0.85

	# Fallback uniform grid if an extreme mesh still overflowed
	if not packed:
		var grid_side := maxi(1, ceili(sqrt(float(chart_count))))
		var cell_size := 1.0 / float(grid_side)
		var min_pad := minf(cell_size * 0.25, 3.0 / float(maxi(tex_size, 128)))
		var c_pad := clampf(cell_size * 0.12, min_pad, cell_size * 0.25)
		var usable := maxf(cell_size - c_pad * 2.0, 0.0001)
		for ci in range(chart_count):
			var cx := ci % grid_side
			var cy := ci / grid_side
			var origin := Vector2(float(cx) * cell_size + c_pad, float(cy) * cell_size + c_pad)
			var ch: Dictionary = charts[ci]
			var sz: Vector2 = ch["size"]
			var s := usable / maxf(sz.x, sz.y)
			var c_tris: Array[int] = ch["tris"]
			var lp0: Array[Vector2] = ch["p0"]
			var lp1: Array[Vector2] = ch["p1"]
			var lp2: Array[Vector2] = ch["p2"]
			for i in range(c_tris.size()):
				var base := c_tris[i] * 3
				all_uvs[base] = origin + lp0[i] * s
				all_uvs[base + 1] = origin + lp1[i] * s
				all_uvs[base + 2] = origin + lp2[i] * s

	for rec in surf_records:
		var start_tri: int = rec["start_tri"]
		var tri_count: int = rec["tri_count"]
		var surf_uvs := PackedVector2Array()
		surf_uvs.resize(tri_count * 3)
		var base_src := start_tri * 3
		for i in range(tri_count * 3):
			surf_uvs[i] = all_uvs[base_src + i]

		var new_arrays := []
		new_arrays.resize(Mesh.ARRAY_MAX)
		new_arrays[Mesh.ARRAY_VERTEX] = rec["verts"]
		new_arrays[Mesh.ARRAY_NORMAL] = rec["normals"]
		new_arrays[Mesh.ARRAY_TEX_UV] = surf_uvs

		var mat = rec["mat"]
		var added_idx := new_mesh.get_surface_count()
		new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, new_arrays)
		if mat != null:
			new_mesh.surface_set_material(added_idx, mat)

	return new_mesh


static func bake_texture_to_atlas(old_mesh: Mesh, new_mesh: Mesh, src_img: Image, tex_size: int) -> Image:
	var dst_img := Image.create(tex_size, tex_size, false, Image.FORMAT_RGBA8)
	dst_img.fill(Color(0.92, 0.92, 0.94, 1.0))
	if old_mesh == null or new_mesh == null or src_img == null or src_img.is_empty():
		return dst_img

	var src_w := src_img.get_width()
	var src_h := src_img.get_height()
	var inv_tex := 1.0 / float(tex_size)

	var new_surf := 0
	for surf_idx in range(old_mesh.get_surface_count()):
		var old_arrays := old_mesh.surface_get_arrays(surf_idx)
		var old_verts: PackedVector3Array = old_arrays[Mesh.ARRAY_VERTEX]
		if old_verts.is_empty():
			continue
		if new_surf >= new_mesh.get_surface_count():
			break

		var old_uvs = old_arrays[Mesh.ARRAY_TEX_UV]
		if old_uvs == null or (old_uvs as PackedVector2Array).is_empty():
			new_surf += 1
			continue

		var old_uv_arr: PackedVector2Array = old_uvs
		var old_indices = old_arrays[Mesh.ARRAY_INDEX]
		var new_arrays := new_mesh.surface_get_arrays(new_surf)
		var new_uv_arr: PackedVector2Array = new_arrays[Mesh.ARRAY_TEX_UV]
		new_surf += 1

		var tri_count: int = (old_indices.size() / 3) if (old_indices != null and old_indices.size() > 0) else (old_verts.size() / 3)
		for t in range(tri_count):
			var i0: int = old_indices[t * 3] if (old_indices != null and old_indices.size() > 0) else (t * 3)
			var i1: int = old_indices[t * 3 + 1] if (old_indices != null and old_indices.size() > 0) else (t * 3 + 1)
			var i2: int = old_indices[t * 3 + 2] if (old_indices != null and old_indices.size() > 0) else (t * 3 + 2)

			var ouv0 := old_uv_arr[i0]
			var ouv1 := old_uv_arr[i1]
			var ouv2 := old_uv_arr[i2]

			var base := t * 3
			if base + 2 >= new_uv_arr.size():
				break
			var nuv0 := new_uv_arr[base]
			var nuv1 := new_uv_arr[base + 1]
			var nuv2 := new_uv_arr[base + 2]

			var d0 := nuv1 - nuv0
			var d1 := nuv2 - nuv0
			var denom := d0.x * d1.y - d1.x * d0.y
			if absf(denom) < 1e-9:
				continue
			var inv_denom := 1.0 / denom

			var area_px := absf(denom) * float(tex_size)
			var m0 := clampf(0.85 * maxf(nuv1.distance_to(nuv2), 1e-5) / maxf(area_px, 1e-4), 0.0005, 0.35)
			var m1 := clampf(0.85 * maxf(nuv2.distance_to(nuv0), 1e-5) / maxf(area_px, 1e-4), 0.0005, 0.35)
			var m2 := clampf(0.85 * maxf(nuv0.distance_to(nuv1), 1e-5) / maxf(area_px, 1e-4), 0.0005, 0.35)

			var min_u := minf(nuv0.x, minf(nuv1.x, nuv2.x))
			var max_u := maxf(nuv0.x, maxf(nuv1.x, nuv2.x))
			var min_v := minf(nuv0.y, minf(nuv1.y, nuv2.y))
			var max_v := maxf(nuv0.y, maxf(nuv1.y, nuv2.y))

			var px_min := clampi(int(floor(min_u * float(tex_size))) - 1, 0, tex_size - 1)
			var px_max := clampi(int(ceil(max_u * float(tex_size))) + 1, 0, tex_size - 1)
			var py_min := clampi(int(floor(min_v * float(tex_size))) - 1, 0, tex_size - 1)
			var py_max := clampi(int(ceil(max_v * float(tex_size))) + 1, 0, tex_size - 1)

			for py in range(py_min, py_max + 1):
				var v_coord := (float(py) + 0.5) * inv_tex
				for px in range(px_min, px_max + 1):
					var u_coord := (float(px) + 0.5) * inv_tex
					var d2 := Vector2(u_coord, v_coord) - nuv0
					var w1 := (d2.x * d1.y - d1.x * d2.y) * inv_denom
					var w2 := (d0.x * d2.y - d2.x * d0.y) * inv_denom
					var w0 := 1.0 - w1 - w2
					if w0 < -m0 or w1 < -m1 or w2 < -m2:
						continue
					var cw0 := maxf(w0, 0.0)
					var cw1 := maxf(w1, 0.0)
					var cw2 := maxf(w2, 0.0)
					var csum := cw0 + cw1 + cw2
					var suv := (ouv0 * cw0 + ouv1 * cw1 + ouv2 * cw2) / maxf(csum, 1e-6)
					var sx := clampi(int(floor(posmod(suv.x, 1.0) * float(src_w))), 0, src_w - 1)
					var sy := clampi(int(floor(posmod(suv.y, 1.0) * float(src_h))), 0, src_h - 1)
					dst_img.set_pixel(px, py, src_img.get_pixel(sx, sy))

	return dst_img

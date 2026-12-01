class_name ObjLoader
extends RefCounted

## Runtime Wavefront .obj parser that produces a Godot ArrayMesh.
## Automatically computes flat/smooth normals if missing and box-projects UVs if missing.

static func load_from_file(path: String) -> ArrayMesh:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("ObjLoader: Failed to open file: %s" % path)
		return null

	var positions: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	var normals: Array[Vector3] = []

	var out_verts := PackedVector3Array()
	var out_uvs := PackedVector2Array()
	var out_normals := PackedVector3Array()

	var has_uvs := false
	var has_normals := false

	while not file.eof_reached():
		var line := file.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue

		var parts := line.split(" ", false)
		if parts.is_empty():
			continue

		match parts[0]:
			"v":
				if parts.size() >= 4:
					positions.append(Vector3(parts[1].to_float(), parts[2].to_float(), parts[3].to_float()))
			"vt":
				if parts.size() >= 3:
					has_uvs = true
					uvs.append(Vector2(parts[1].to_float(), 1.0 - parts[2].to_float()))
			"vn":
				if parts.size() >= 4:
					has_normals = true
					normals.append(Vector3(parts[1].to_float(), parts[2].to_float(), parts[3].to_float()).normalized())
			"f":
				if parts.size() >= 4:
					var face_indices: Array[Vector3i] = []
					for i in range(1, parts.size()):
						face_indices.append(_parse_face_vertex(parts[i], positions.size(), uvs.size(), normals.size()))

					# Fan-triangulate polygons (triangles, quads, n-gons)
					for i in range(1, face_indices.size() - 1):
						var tri := [face_indices[0], face_indices[i], face_indices[i + 1]]
						var v0 := positions[tri[0].x]
						var v1 := positions[tri[1].x]
						var v2 := positions[tri[2].x]
						var face_normal := (v2 - v0).cross(v1 - v0).normalized()
						if face_normal.length_squared() < 0.00001:
							face_normal = Vector3.UP

						for idx in tri:
							var pos := positions[idx.x]
							out_verts.append(pos)

							if has_normals and idx.z >= 0 and idx.z < normals.size():
								out_normals.append(normals[idx.z])
							else:
								out_normals.append(face_normal)

							if has_uvs and idx.y >= 0 and idx.y < uvs.size():
								out_uvs.append(uvs[idx.y])
							else:
								out_uvs.append(_box_uv(pos, face_normal))

	file.close()

	if out_verts.is_empty():
		push_error("ObjLoader: No geometry found in %s" % path)
		return null

	# If UVs were missing, normalize box UVs to 0..1 based on model bounds
	if not has_uvs:
		var aabb := AABB(out_verts[0], Vector3.ZERO)
		for v in out_verts:
			aabb = aabb.expand(v)
		var max_dim := maxf(maxf(aabb.size.x, aabb.size.y), maxf(aabb.size.z, 0.001))
		for i in out_uvs.size():
			var p := (out_verts[i] - aabb.position) / max_dim
			var n := out_normals[i].abs()
			if n.x >= n.y and n.x >= n.z:
				out_uvs[i] = Vector2(p.z, p.y)
			elif n.y >= n.x and n.y >= n.z:
				out_uvs[i] = Vector2(p.x, p.z)
			else:
				out_uvs[i] = Vector2(p.x, p.y)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out_verts
	arrays[Mesh.ARRAY_NORMAL] = out_normals
	arrays[Mesh.ARRAY_TEX_UV] = out_uvs

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _parse_face_vertex(token: String, pos_count: int, uv_count: int, norm_count: int) -> Vector3i:
	var comps := token.split("/")
	var vi := _resolve_index(comps[0].to_int(), pos_count)
	var ti := -1
	var ni := -1
	if comps.size() >= 2 and not comps[1].is_empty():
		ti = _resolve_index(comps[1].to_int(), uv_count)
	if comps.size() >= 3 and not comps[2].is_empty():
		ni = _resolve_index(comps[2].to_int(), norm_count)
	return Vector3i(vi, ti, ni)


static func _resolve_index(idx: int, count: int) -> int:
	if idx > 0:
		return clampi(idx - 1, 0, max(count - 1, 0))
	elif idx < 0:
		return clampi(count + idx, 0, max(count - 1, 0))
	return 0


static func _box_uv(pos: Vector3, normal: Vector3) -> Vector2:
	var n := normal.abs()
	if n.x >= n.y and n.x >= n.z:
		return Vector2(pos.z, pos.y)
	elif n.y >= n.x and n.y >= n.z:
		return Vector2(pos.x, pos.z)
	return Vector2(pos.x, pos.y)

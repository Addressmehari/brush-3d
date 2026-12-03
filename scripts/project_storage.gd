class_name ProjectStorage
extends RefCounted

## Saves and loads painted 3D projects locally in user://projects/ (.b3d ZIP archives).
## Stores model.glb, base_<i>.png, meta.json (name + updated_at), and thumb.png.

const PROJECTS_DIR := "user://projects"


static func _ensure_dir() -> void:
	if not DirAccess.dir_exists_absolute(PROJECTS_DIR):
		DirAccess.make_dir_recursive_absolute(PROJECTS_DIR)


static func sanitize_id(raw: String) -> String:
	var cleaned := raw.strip_edges()
	for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", ".", " "]:
		cleaned = cleaned.replace(ch, "_")
	if cleaned.is_empty():
		cleaned = "proj_%d" % Time.get_unix_time_from_system()
	return cleaned


static func generate_id(prefix: String = "proj") -> String:
	return "%s_%d" % [sanitize_id(prefix), Time.get_unix_time_from_system()]


static func list_projects() -> Array[Dictionary]:
	_ensure_dir()
	var result: Array[Dictionary] = []
	var dir := DirAccess.open(PROJECTS_DIR)
	if dir == null:
		return result

	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.to_lower().ends_with(".b3d"):
			var proj_id := fname.get_basename()
			var info := _read_project_metadata("%s/%s" % [PROJECTS_DIR, fname], proj_id)
			result.append(info)
		fname = dir.get_next()
	dir.list_dir_end()

	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["updated_at"]) > int(b["updated_at"])
	)
	return result


static func _read_project_metadata(path: String, fallback_id: String) -> Dictionary:
	var info := {
		"id": fallback_id,
		"name": fallback_id,
		"tex_size": 0,
		"updated_at": 0,
		"thumb": null
	}
	var reader := ZIPReader.new()
	if reader.open(path) != OK:
		return info

	if reader.file_exists("meta.json"):
		var raw := reader.read_file("meta.json").get_string_from_utf8()
		var parsed = JSON.parse_string(raw)
		if parsed is Dictionary:
			info["name"] = str(parsed.get("name", fallback_id))
			info["tex_size"] = int(parsed.get("tex_size", 0))
			info["updated_at"] = int(parsed.get("updated_at", 0))

	if reader.file_exists("thumb.png"):
		var png := reader.read_file("thumb.png")
		var img := Image.new()
		if img.load_png_from_buffer(png) == OK:
			info["thumb"] = ImageTexture.create_from_image(img)

	reader.close()
	return info


static func save_project(project_id: String, display_name: String, model_root: Node3D, base_images: Array[Image], thumb_img: Image = null, tex_size: int = 512, filter_mode: String = "nearest", paint_images: Array[Image] = [], timelapse_frames: Array[PackedByteArray] = []) -> Dictionary:
	_ensure_dir()
	var safe_id := sanitize_id(project_id)
	var path := "%s/%s.b3d" % [PROJECTS_DIR, safe_id]

	_clear_scene_paths(model_root)
	var export_root := model_root.duplicate()
	_strip_paint_colliders(export_root)

	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var err := gltf.append_from_scene(export_root, state)
	export_root.queue_free()
	if err != OK:
		return {"ok": false, "error": "Failed to serialize scene (%d)" % err}

	var glb_bytes := gltf.generate_buffer(state)
	if glb_bytes.is_empty():
		return {"ok": false, "error": "Failed to generate GLB buffer"}

	var zip := ZIPPacker.new()
	var zerr := zip.open(path)
	if zerr != OK:
		return {"ok": false, "error": "Failed to open project file (%d)" % zerr}

	var meta := {
		"id": safe_id,
		"name": display_name if not display_name.strip_edges().is_empty() else safe_id,
		"tex_size": tex_size,
		"filter_mode": filter_mode,
		"updated_at": int(Time.get_unix_time_from_system())
	}
	zip.start_file("meta.json")
	zip.write_file(JSON.stringify(meta).to_utf8_buffer())
	zip.close_file()

	if thumb_img != null and not thumb_img.is_empty():
		zip.start_file("thumb.png")
		zip.write_file(thumb_img.save_png_to_buffer())
		zip.close_file()

	zip.start_file("model.glb")
	zip.write_file(glb_bytes)
	zip.close_file()

	for i in range(base_images.size()):
		var img := base_images[i]
		if img == null:
			continue
		zip.start_file("base_%d.png" % i)
		zip.write_file(img.save_png_to_buffer())
		zip.close_file()

	for i in range(paint_images.size()):
		var p_img := paint_images[i]
		if p_img == null:
			continue
		zip.start_file("paint_%d.png" % i)
		zip.write_file(p_img.save_png_to_buffer())
		zip.close_file()

	for i in range(timelapse_frames.size()):
		var frame_bytes := timelapse_frames[i]
		if frame_bytes.is_empty():
			continue
		zip.start_file("tl_%04d.jpg" % i)
		zip.write_file(frame_bytes)
		zip.close_file()

	zip.close()
	return {"ok": true, "id": safe_id, "name": meta["name"], "error": ""}


static func load_project(project_id: String) -> Dictionary:
	var safe_id := sanitize_id(project_id)
	var path := "%s/%s.b3d" % [PROJECTS_DIR, safe_id]
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "Project not found"}

	var reader := ZIPReader.new()
	var err := reader.open(path)
	if err != OK:
		return {"ok": false, "error": "Failed to open project (%d)" % err}

	if not reader.file_exists("model.glb"):
		reader.close()
		return {"ok": false, "error": "Invalid project archive"}

	var display_name := safe_id
	var tex_size := 0
	var filter_mode := "nearest"
	if reader.file_exists("meta.json"):
		var parsed = JSON.parse_string(reader.read_file("meta.json").get_string_from_utf8())
		if parsed is Dictionary:
			display_name = str(parsed.get("name", safe_id))
			tex_size = int(parsed.get("tex_size", 0))
			filter_mode = str(parsed.get("filter_mode", "nearest"))

	var glb_bytes := reader.read_file("model.glb")
	var base_imgs: Array[Image] = []
	var idx := 0
	while reader.file_exists("base_%d.png" % idx):
		var png := reader.read_file("base_%d.png" % idx)
		var img := Image.new()
		if img.load_png_from_buffer(png) == OK:
			base_imgs.append(img)
		else:
			base_imgs.append(null)
		idx += 1

	var paint_imgs: Array[Image] = []
	var pidx := 0
	while reader.file_exists("paint_%d.png" % pidx):
		var png := reader.read_file("paint_%d.png" % pidx)
		var img := Image.new()
		if img.load_png_from_buffer(png) == OK:
			paint_imgs.append(img)
		else:
			paint_imgs.append(null)
		pidx += 1

	var tl_frames: Array[PackedByteArray] = []
	var tidx := 0
	while reader.file_exists("tl_%04d.jpg" % tidx):
		tl_frames.append(reader.read_file("tl_%04d.jpg" % tidx))
		tidx += 1
	reader.close()

	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var gerr := gltf.append_from_buffer(glb_bytes, "", state)
	if gerr != OK:
		return {"ok": false, "error": "Failed to load project model (%d)" % gerr}

	var root := gltf.generate_scene(state)
	if root == null:
		return {"ok": false, "error": "Failed to generate project scene"}

	return {"ok": true, "id": safe_id, "name": display_name, "tex_size": tex_size, "filter_mode": filter_mode, "node": root, "base_images": base_imgs, "paint_images": paint_imgs, "timelapse_frames": tl_frames, "error": ""}


static func delete_project(project_id: String) -> bool:
	var safe_id := sanitize_id(project_id)
	var path := "%s/%s.b3d" % [PROJECTS_DIR, safe_id]
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path) == OK
	return false


static func _clear_scene_paths(node: Node) -> void:
	if not node.scene_file_path.is_empty():
		node.scene_file_path = ""
	for child in node.get_children():
		_clear_scene_paths(child)


static func _strip_paint_colliders(node: Node) -> void:
	for child in node.get_children():
		if child is StaticBody3D and child.name == "PaintCollider":
			node.remove_child(child)
			child.queue_free()
		else:
			_strip_paint_colliders(child)

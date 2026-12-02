class_name ProjectStorage
extends RefCounted

## Saves and loads painted 3D projects locally in user://projects/ (.b3d ZIP archives).
## Works on Android internal storage without requiring extra filesystem permissions.

const PROJECTS_DIR := "user://projects"


static func _ensure_dir() -> void:
	if not DirAccess.dir_exists_absolute(PROJECTS_DIR):
		DirAccess.make_dir_recursive_absolute(PROJECTS_DIR)


static func sanitize_name(raw: String) -> String:
	var cleaned := raw.strip_edges()
	for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|", "."]:
		cleaned = cleaned.replace(ch, "_")
	if cleaned.is_empty():
		cleaned = "project_%d" % Time.get_unix_time_from_system()
	return cleaned


static func list_projects() -> Array[String]:
	_ensure_dir()
	var result: Array[String] = []
	var dir := DirAccess.open(PROJECTS_DIR)
	if dir == null:
		return result
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.to_lower().ends_with(".b3d"):
			result.append(fname.get_basename())
		fname = dir.get_next()
	dir.list_dir_end()
	result.sort()
	return result


static func save_project(project_name: String, model_root: Node3D, base_images: Array[Image]) -> Dictionary:
	_ensure_dir()
	var safe_name := sanitize_name(project_name)
	var path := "%s/%s.b3d" % [PROJECTS_DIR, safe_name]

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

	zip.start_file("model.glb")
	zip.write_file(glb_bytes)
	zip.close_file()

	for i in range(base_images.size()):
		var img := base_images[i]
		if img == null:
			continue
		var png := img.save_png_to_buffer()
		zip.start_file("base_%d.png" % i)
		zip.write_file(png)
		zip.close_file()

	zip.close()
	return {"ok": true, "name": safe_name, "error": ""}


static func load_project(project_name: String) -> Dictionary:
	var safe_name := sanitize_name(project_name)
	var path := "%s/%s.b3d" % [PROJECTS_DIR, safe_name]
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "Project not found"}

	var reader := ZIPReader.new()
	var err := reader.open(path)
	if err != OK:
		return {"ok": false, "error": "Failed to open project (%d)" % err}

	if not reader.file_exists("model.glb"):
		reader.close()
		return {"ok": false, "error": "Invalid project archive"}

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
	reader.close()

	var gltf := GLTFDocument.new()
	var state := GLTFState.new()
	var gerr := gltf.append_from_buffer(glb_bytes, "", state)
	if gerr != OK:
		return {"ok": false, "error": "Failed to load project model (%d)" % gerr}

	var root := gltf.generate_scene(state)
	if root == null:
		return {"ok": false, "error": "Failed to generate project scene"}

	return {"ok": true, "node": root, "base_images": base_imgs, "error": ""}


static func delete_project(project_name: String) -> bool:
	var safe_name := sanitize_name(project_name)
	var path := "%s/%s.b3d" % [PROJECTS_DIR, safe_name]
	if FileAccess.file_exists(path):
		return DirAccess.remove_absolute(path) == OK
	return false


static func _strip_paint_colliders(node: Node) -> void:
	for child in node.get_children():
		if child is StaticBody3D and child.name == "PaintCollider":
			node.remove_child(child)
			child.queue_free()
		else:
			_strip_paint_colliders(child)

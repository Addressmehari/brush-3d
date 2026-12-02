class_name WebImportServer
extends RefCounted

## Lightweight threaded HTTP server for importing 3D models via any browser
## (on the same Android device via 127.0.0.1 or from a PC over Wi-Fi).
## Bypasses Android Scoped Storage & FileDialog callback issues completely.

const UPLOAD_DIR := "user://imports"

var _server: TCPServer
var _thread: Thread
var _mutex := Mutex.new()
var _running := false
var _port := 8765
var _uploaded_files: Array[String] = []


func start_server(preferred_port: int = 8765) -> int:
	stop_server()
	DirAccess.make_dir_recursive_absolute(UPLOAD_DIR)

	_server = TCPServer.new()
	var bound := false
	for p in range(preferred_port, preferred_port + 10):
		if _server.listen(p, "0.0.0.0") == OK:
			_port = p
			bound = true
			break
	if not bound:
		_server = null
		return -1

	_running = true
	_thread = Thread.new()
	_thread.start(_server_loop)
	return _port


func stop_server() -> void:
	_running = false
	if _server != null:
		_server.stop()
	if _thread != null and _thread.is_started():
		_thread.wait_to_finish()
	_thread = null
	_server = null


func pop_uploaded_file() -> String:
	_mutex.lock()
	var path := ""
	if not _uploaded_files.is_empty():
		path = _uploaded_files.pop_front()
	_mutex.unlock()
	return path


func get_port() -> int:
	return _port


func get_lan_url() -> String:
	for addr in IP.get_local_addresses():
		if addr.begins_with("192.168.") or addr.begins_with("10.") or addr.begins_with("172."):
			return "http://%s:%d" % [addr, _port]
	return "http://127.0.0.1:%d" % _port


func _server_loop() -> void:
	while _running and _server != null and _server.is_listening():
		if _server.is_connection_available():
			var peer := _server.take_connection()
			if peer != null:
				_handle_client(peer)
		else:
			OS.delay_msec(25)


func _handle_client(peer: StreamPeerTCP) -> void:
	peer.set_no_delay(true)
	var header_buf := PackedByteArray()
	var header_end := -1
	var deadline := Time.get_ticks_msec() + 5000

	while _running and Time.get_ticks_msec() < deadline:
		peer.poll()
		var st := peer.get_status()
		if st != StreamPeerTCP.STATUS_CONNECTED:
			break
		var avail := peer.get_available_bytes()
		if avail > 0:
			var res := peer.get_data(mini(avail, 65536))
			if res[0] == OK:
				header_buf.append_array(res[1])
				var header_str := header_buf.get_string_from_utf8()
				var idx := header_str.find("\r\n\r\n")
				if idx >= 0:
					header_end = idx
					break
		else:
			OS.delay_msec(10)

	if header_end < 0:
		peer.disconnect_from_host()
		return

	var full_str := header_buf.get_string_from_utf8()
	var header_text := full_str.substr(0, header_end)
	var body_start_bytes := header_text.to_utf8_buffer().size() + 4
	var extra_body := header_buf.slice(body_start_bytes)

	var lines := header_text.split("\r\n")
	if lines.is_empty():
		peer.disconnect_from_host()
		return

	var req_parts := lines[0].split(" ")
	var method := req_parts[0] if req_parts.size() >= 1 else "GET"
	var req_path := req_parts[1] if req_parts.size() >= 2 else "/"

	var content_length := 0
	var raw_filename := "model.glb"
	for i in range(1, lines.size()):
		var colon := lines[i].find(":")
		if colon > 0:
			var k := lines[i].substr(0, colon).strip_edges().to_lower()
			var v := lines[i].substr(colon + 1).strip_edges()
			if k == "content-length":
				content_length = v.to_int()
			elif k == "x-filename":
				raw_filename = v.uri_decode()

	if method == "GET":
		var html := _build_upload_html()
		_send_http_response(peer, "200 OK", "text/html; charset=utf-8", html.to_utf8_buffer())
		peer.disconnect_from_host()
		return

	if method == "POST" and req_path.begins_with("/upload"):
		var body := PackedByteArray()
		body.append_array(extra_body)
		var upload_deadline := Time.get_ticks_msec() + 30000
		while _running and body.size() < content_length and Time.get_ticks_msec() < upload_deadline:
			peer.poll()
			if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
				break
			var avail := peer.get_available_bytes()
			if avail > 0:
				var to_read := mini(avail, content_length - body.size())
				var res := peer.get_data(to_read)
				if res[0] == OK:
					body.append_array(res[1])
			else:
				OS.delay_msec(5)

		if body.is_empty():
			_send_http_response(peer, "400 Bad Request", "application/json", "{\"ok\":false,\"error\":\"Empty file\"}".to_utf8_buffer())
			peer.disconnect_from_host()
			return

		var clean_name := raw_filename.get_file().validate_filename()
		if clean_name.is_empty():
			clean_name = "uploaded_%d.glb" % Time.get_unix_time_from_system()
		var save_path := "%s/%s" % [UPLOAD_DIR, clean_name]
		var f := FileAccess.open(save_path, FileAccess.WRITE)
		if f == null:
			_send_http_response(peer, "500 Internal Server Error", "application/json", "{\"ok\":false,\"error\":\"Save failed\"}".to_utf8_buffer())
			peer.disconnect_from_host()
			return
		f.store_buffer(body)
		f.close()

		_mutex.lock()
		_uploaded_files.append(save_path)
		_mutex.unlock()

		_send_http_response(peer, "200 OK", "application/json", "{\"ok\":true}".to_utf8_buffer())
		peer.disconnect_from_host()
		return

	_send_http_response(peer, "404 Not Found", "text/plain", "Not Found".to_utf8_buffer())
	peer.disconnect_from_host()


func _send_http_response(peer: StreamPeerTCP, status: String, content_type: String, body: PackedByteArray) -> void:
	var hdr := "HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\nAccess-Control-Allow-Origin: *\r\n\r\n" % [
		status, content_type, body.size()
	]
	peer.put_data(hdr.to_utf8_buffer())
	peer.put_data(body)
	OS.delay_msec(30)


static func _build_upload_html() -> String:
	return """<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>brush3D Model Import</title>
<style>
  body { font-family: system-ui, sans-serif; background: #0f1219; color: #f0f4ff; margin: 0; padding: 24px; display: flex; justify-content: center; }
  .card { max-width: 420px; width: 100%; background: #181d29; border: 1px solid #2b3347; border-radius: 16px; padding: 22px; box-sizing: border-box; }
  h2 { margin: 0 0 6px; font-size: 20px; }
  p { margin: 0 0 18px; color: #9aa5be; font-size: 14px; }
  input[type=file] { width: 100%; padding: 14px; background: #10141e; border: 1px dashed #3d6ef7; border-radius: 10px; color: #dbe4ff; box-sizing: border-box; }
  button { margin-top: 14px; width: 100%; padding: 14px; border: 0; border-radius: 10px; background: #3d8bfd; color: #fff; font-size: 16px; font-weight: 600; cursor: pointer; }
  button:disabled { opacity: 0.5; }
  #msg { margin-top: 14px; font-size: 14px; color: #7ce38b; min-height: 20px; }
</style>
</head>
<body>
<div class="card">
  <h2>Import to brush3D</h2>
  <p>Select a .glb, .gltf, .obj, or .fbx file from your device.</p>
  <input id="file" type="file" accept=".glb,.gltf,.obj,.fbx,*/*">
  <button id="btn" onclick="upload()">Send to brush3D</button>
  <div id="msg"></div>
</div>
<script>
async function upload() {
  const input = document.getElementById('file');
  const msg = document.getElementById('msg');
  const btn = document.getElementById('btn');
  if (!input.files.length) { msg.style.color='#ff8080'; msg.textContent='Please choose a file first.'; return; }
  const f = input.files[0];
  btn.disabled = true;
  msg.style.color = '#9aa5be';
  msg.textContent = 'Sending ' + f.name + '...';
  try {
    const res = await fetch('/upload', {
      method: 'POST',
      headers: { 'X-Filename': encodeURIComponent(f.name) },
      body: f
    });
    const data = await res.json();
    if (data.ok) {
      msg.style.color = '#7ce38b';
      msg.textContent = 'Sent! Switch back to brush3D now.';
    } else {
      msg.style.color = '#ff8080';
      msg.textContent = 'Error: ' + (data.error || 'Failed');
    }
  } catch (e) {
    msg.style.color = '#ff8080';
    msg.textContent = 'Upload error: ' + e;
  }
  btn.disabled = false;
}
</script>
</body>
</html>"""

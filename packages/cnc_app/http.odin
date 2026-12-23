package cnc_app

import "core:c"
import "core:strings"
import curl "vendor:curl"

// Blocking operations belong on a worker. Responses own their bytes.
HTTP_Response :: struct { status: int, body: []byte, error: string }
@(private)
Sink :: struct { bytes: []byte, used: int, overflow: bool }

@(private)
receive :: proc "c" (src: [^]byte, size, count: c.size_t, user: rawptr) -> c.size_t {
	s := cast(^Sink)user
	if size == 0 || count > c.size_t(int(len(s.bytes))-s.used)/size { s.overflow = true; return 0 }
	n := int(size*count)
	copy(s.bytes[s.used:],src[:n])
	s.used += n
	return size*count
}

http_get :: proc(url: string, limit := 1024*1024, timeout_ms := 10000) -> HTTP_Response {
	if limit <= 0 || timeout_ms <= 0 || strings.contains(url,"\x00") { return {error="Invalid request"} }
	handle := curl.easy_init()
	if handle == nil { return {error="HTTP unavailable"} }
	defer curl.easy_cleanup(handle)
	target := strings.clone_to_cstring(url)
	defer delete(target)
	sink := Sink{bytes=make([]byte,limit)}
	defer delete(sink.bytes)
	if curl.easy_setopt(handle,.PROTOCOLS_STR,cstring("https,http")) != .E_OK ||
	   curl.easy_setopt(handle,.URL,target) != .E_OK ||
	   curl.easy_setopt(handle,.NOSIGNAL,c.long(1)) != .E_OK ||
	   curl.easy_setopt(handle,.TIMEOUT_MS,c.long(timeout_ms)) != .E_OK ||
	   curl.easy_setopt(handle,.WRITEFUNCTION,receive) != .E_OK ||
	   curl.easy_setopt(handle,.WRITEDATA,&sink) != .E_OK { return {error="Invalid HTTP settings"} }
	if curl.easy_perform(handle) != .E_OK {
		return {error="Response too large" if sink.overflow else "Transfer failed"}
	}
	status: c.long
	if curl.easy_getinfo(handle,.RESPONSE_CODE,&status) != .E_OK { return {error="Missing HTTP status"} }
	body := make([]byte,sink.used)
	copy(body,sink.bytes[:sink.used])
	return {status=int(status),body=body}
}

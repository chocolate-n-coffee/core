package cnc_router

import "core:strings"
import "core:unicode/utf8"

Match :: struct {
	pattern, path, query: string,
}

Route :: struct($T: typeid) {
	pattern: string,
	decode: proc(Match) -> (T, bool),
}

// Patterns are ordered. Once a path matches, its decoder owns validation.
resolve :: proc(routes: []Route($T), location: string) -> (T, bool) {
	path, _, query := strings.partition(location, "?")
	if len(path) == 0 || path[0] != '/' || strings.contains(location, "#") ||
	   strings.contains(path, "//") || (len(path) > 1 && path[len(path)-1] == '/') {
		return {}, false
	}
	if _, ok := decode(location); !ok { return {}, false }
	for route in routes {
		if route.decode == nil || !matches(route.pattern, path) { continue }
		return route.decode({route.pattern, path, query})
	}
	return {}, false
}

@(private)
matches :: proc(pattern, path: string) -> bool {
	if pattern == "/" { return path == "/" }
	if len(pattern) < 2 || pattern[0] != '/' { return false }
	p, rest := pattern[1:], path[1:]
	for {
		key, sep, tail := strings.partition(p, "/")
		part, slash, remaining := strings.partition(rest, "/")
		if len(key) == 0 || len(part) == 0 || sep != slash { return false }
		if key[0] == ':' {
			if len(key) == 1 { return false }
		} else if key != part { return false }
		if sep == "" { return true }
		p, rest = tail, remaining
	}
}

// Decoded strings use the temporary allocator. Copy before retaining them.
param :: proc(m: Match, name: string) -> (string, bool) {
	p, path := m.pattern, m.path
	for len(p) > 0 {
		key, _, tail := strings.partition(p, "/")
		part, _, rest := strings.partition(path, "/")
		if len(key) > 1 && key[0] == ':' && key[1:] == name { return decode(part) }
		p, path = tail, rest
	}
	return "", false
}

query :: proc(m: Match, name: string) -> (string, bool) {
	q := m.query
	for len(q) > 0 {
		pair, _, rest := strings.partition(q, "&")
		key, _, value := strings.partition(pair, "=")
		if decoded, ok := decode(key); ok && decoded == name { return decode(value) }
		q = rest
	}
	return "", false
}

@(private)
digit :: proc(c: byte) -> int {
	switch c {
	case '0'..='9': return int(c-'0')
	case 'a'..='f': return int(c-'a')+10
	case 'A'..='F': return int(c-'A')+10
	}
	return -1
}

@(private)
decode :: proc(s: string) -> (string, bool) {
	if !strings.contains(s, "%") { return s, utf8.valid_string(s) }
	buf := make([]byte, len(s), context.temp_allocator)
	n := 0
	for i := 0; i < len(s); i += 1 {
		c := s[i]
		if c == '%' {
			if i+2 >= len(s) { return "", false }
			a, b := digit(s[i+1]), digit(s[i+2])
			if a < 0 || b < 0 { return "", false }
			c = byte(a*16+b)
			i += 2
		}
		buf[n] = c
		n += 1
	}
	value := string(buf[:n])
	return value, utf8.valid_string(value)
}

// Escape one path segment or query component, never a whole URL.
escape :: proc(value: string) -> string {
	hex := "0123456789ABCDEF"
	buf := make([]byte, 3*len(value), context.temp_allocator)
	n := 0
	for c in transmute([]byte)value {
		switch c {
		case 'a'..='z', 'A'..='Z', '0'..='9', '-', '_', '.', '~':
			buf[n] = c
			n += 1
		case:
			buf[n], buf[n+1], buf[n+2] = '%', hex[c>>4], hex[c&15]
			n += 3
		}
	}
	return string(buf[:n])
}

package text_editing

import "core:mem"
import "core:strings"
import "core:unicode/utf8"

// Piece slices borrow immutable storage. Edits move descriptors, never the
// untouched document bytes. Each change owns the inserted bytes it introduces.
Document :: struct {
	original: string,
	pieces: [dynamic]string,
	changes: [dynamic]Change,
	position, length: int,
}

Change :: struct {
	at, removed: int,
	inserted: string,
	previous: []string,
}

document_init :: proc(doc: ^Document, value: string) {
	owned := strings.clone(value)
	document_destroy(doc)
	doc.original, doc.length = owned, len(owned)
	if doc.length > 0 { append(&doc.pieces, owned) }
}

document_destroy :: proc(doc: ^Document) {
	for change in doc.changes { delete(change.previous); delete(change.inserted) }
	delete(doc.original)
	delete(doc.pieces)
	delete(doc.changes)
	doc^ = {}
}

document_range :: proc(doc: ^Document, start, end: int, allocator := context.allocator) -> string {
	if start < 0 || start >= end || end > doc.length { return "" }
	out := make([]byte, end-start, allocator)
	offset := 0
	for piece in doc.pieces {
		next := offset + len(piece)
		if next > start { copy(out[max(0,offset-start):], piece[max(0,start-offset):min(len(piece),end-offset)]) }
		if next >= end { break }
		offset = next
	}
	return string(out)
}

@(private)
boundary :: proc(doc: ^Document, index: int) -> bool {
	offset := index
	for piece in doc.pieces {
		if offset < len(piece) { return piece[offset] & 0xc0 != 0x80 }
		offset -= len(piece)
	}
	return offset == 0
}

@(private)
splice :: proc(doc: ^Document, start, end: int, insert: []string) {
	next := make([dynamic]string, 0, len(doc.pieces)+len(insert)+1)
	offset := 0
	for piece in doc.pieces {
		if offset >= start { break }
		append(&next, piece[:min(len(piece),start-offset)])
		offset += len(piece)
	}
	size := doc.length - (end-start)
	for piece in insert {
		if len(piece) > 0 { append(&next,piece); size += len(piece) }
	}
	offset = 0
	for piece in doc.pieces {
		if offset + len(piece) > end { append(&next,piece[max(0,end-offset):]) }
		offset += len(piece)
	}
	delete(doc.pieces)
	doc.pieces, doc.length = next, size
}

document_replace :: proc(doc: ^Document, start, end: int, text: string) -> bool {
	if start < 0 || start > end || end > doc.length || !utf8.valid_string(text) ||
	   !boundary(doc,start) || !boundary(doc,end) { return false }
	change := Change{at=start, removed=end-start, inserted=strings.clone(text)}
	for old in doc.changes[doc.position:] { delete(old.inserted); delete(old.previous) }
	resize(&doc.changes,doc.position)
	parts := make([dynamic]string)
	offset := 0
	for piece in doc.pieces {
		if offset >= end { break }
		if offset+len(piece)>start && end>start {
			append(&parts,piece[max(0,start-offset):min(len(piece),end-offset)])
		}
		offset += len(piece)
	}
	change.previous = parts[:]
	splice(doc,start,end,{change.inserted})
	append(&doc.changes,change)
	doc.position += 1
	return true
}

document_undo :: proc(doc: ^Document) -> (cursor: int, ok: bool) {
	if doc.position == 0 { return }
	doc.position -= 1
	c := doc.changes[doc.position]
	splice(doc,c.at,c.at+len(c.inserted),c.previous)
	return c.at+c.removed,true
}

document_redo :: proc(doc: ^Document) -> (cursor: int, ok: bool) {
	if doc.position == len(doc.changes) { return }
	c := doc.changes[doc.position]
	splice(doc,c.at,c.at+c.removed,{c.inserted})
	doc.position += 1
	return c.at+len(c.inserted),true
}

package sum_tree

import "core:mem"

// Fenwick representation. Indices are zero based and prefix excludes end.
Tree :: struct { sums: []f64, revision: u64 }

make_tree :: proc(count: int, initial: f64, allocator := context.allocator) -> Tree {
	tree := Tree{sums = make([]f64, max(0,count), allocator)}
	for _, i in tree.sums {
		n := i+1
		tree.sums[i] = f64(n & -n) * max(0,initial)
	}
	return tree
}

destroy :: proc(tree: ^Tree, allocator := context.allocator) {
	delete(tree.sums, allocator)
	tree^ = {}
}

prefix :: proc(tree: ^Tree, end: int) -> (sum: f64) {
	for n := clamp(end,0,len(tree.sums)); n > 0; n -= n & -n { sum += tree.sums[n-1] }
	return
}

set :: proc(tree: ^Tree, index: int, value: f64) -> bool {
	if index < 0 || index >= len(tree.sums) || !(value >= 0 && value <= max(f64)) { return false }
	delta := value - (prefix(tree,index+1) - prefix(tree,index))
	if delta != 0 {
		for n := index+1; n <= len(tree.sums); n += n & -n { tree.sums[n-1] += delta }
		tree.revision += 1
	}
	return true
}

// First item whose exclusive upper edge exceeds offset. Count means past end.
seek :: proc(tree: ^Tree, offset: f64) -> int {
	index := 0
	left := offset
	bit := 1
	for bit <= len(tree.sums)/2 { bit *= 2 }
	for ; bit > 0; bit /= 2 {
		next := index + bit
		if next <= len(tree.sums) && tree.sums[next-1] <= left {
			left -= tree.sums[next-1]
			index = next
		}
	}
	return index
}

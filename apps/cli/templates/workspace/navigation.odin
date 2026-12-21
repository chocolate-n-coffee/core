package workspace

Page :: enum { Overview, Notes }
Navigate :: distinct Page
Command :: enum { None }
Snapshot :: struct { page: Page }

transition :: proc(before: Snapshot, message: Navigate) -> (Snapshot, Maybe(Command)) {
	after := before
	after.page = Page(message)
	return after, nil
}

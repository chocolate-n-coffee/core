package main

import app "cnc:cnc_app"
import "core:os"

APPKIT_SIZE :: #config(APPKIT_SIZE, false)

main :: proc() {
	if !app.run(app.Application(int,int,int){
		title = "Hello", width = 402 if APPKIT_SIZE else 640, height = 700 if APPKIT_SIZE else 480,
		minimum = {320,420}, mode = .Light,
		render_mode = .GPU if #config(FORCE_GPU,false) else .Automatic,
		update = proc(s, _: int) -> (int, Maybe(int)) { return s, nil },
		view = proc(_: int, ctx: ^app.Build_Context(int)) -> app.Widget(int) {
			return app.text(ctx, "Hello world", size = 16)
		},
	}) { os.exit(1) }
}

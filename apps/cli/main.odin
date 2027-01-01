package main

import "core:fmt"
import "core:io"
import "core:os"
import "core:strings"

Template_File :: struct {
	path: string,
	contents: []byte,
}

directories := [?]string{
	".moon", "assets", "apps", "apps/app", "apps/app/workspace", "build", "packages",
	"packages/domain", "packages/domain/layout", "packages/domain/interaction",
	"packages/domain/rendering", "packages/domain/sum_tree", "packages/domain/navigation", "packages/domain/text_editing", "packages/application",
	"packages/components",
	"packages/cnc_app", "packages/cnc_core", "packages/cnc_state", "packages/cnc_theme",
	"packages/cnc_ui", "packages/cnc_ui/assets", "packages/platform", "packages/platform/macos",
	"packages/platform/macos/desktop", "packages/platform/sdl", "packages/platform/linux", "packages/platform/windows",
}

optional_files := [?]Template_File{
	{"packages/blocks/floating/floating.odin", #load("../../packages/blocks/floating/floating.odin")},
	{"packages/blocks/headers/workspace.odin", #load("../../packages/blocks/headers/workspace.odin")},
	{"packages/blocks/sidebars/searchable.odin", #load("../../packages/blocks/sidebars/searchable.odin")},
	{"packages/cnc_router/router.odin", #load("../../packages/cnc_router/router.odin")},
	{"packages/cnc_router/location.odin", #load("../../packages/cnc_router/location.odin")},
	{"packages/charts/component.json", #load("../../packages/charts/component.json")},
	{"packages/charts/meter.odin", #load("../../packages/charts/meter.odin")},
}

web_files := [?]Template_File{
	{"packages/platform/web/build.py", #load("../../packages/platform/web/build.py")},
	{"packages/platform/web/canvas.js", #load("../../packages/platform/web/canvas.js")},
	{"packages/platform/web/canvas.odin", #load("../../packages/platform/web/canvas.odin")},
	{"packages/platform/web/gpu.js", #load("../../packages/platform/web/gpu.js")},
	{"packages/platform/web/host/app.odin", #load("../../packages/platform/web/host/app.odin")},
	{"packages/platform/web/index.html", #load("../../packages/platform/web/index.html")},
	{"packages/platform/web/platform.json", #load("../../packages/platform/web/platform.json")},
	{"packages/platform/web/runtime.css", #load("../../packages/platform/web/runtime.css")},
	{"packages/platform/web/runtime.js", #load("../../packages/platform/web/runtime.js")},
}

files := [?]Template_File{
	{"packages/platform/macos/desktop/mac_darwin.odin", #load("../../packages/platform/macos/desktop/mac_darwin.odin")},
	{"packages/platform/macos/desktop/services_darwin.odin", #load("../../packages/platform/macos/desktop/services_darwin.odin")},
	{"packages/platform/sdl/services.odin", #load("../../packages/platform/sdl/services.odin")},
	{"packages/platform/sdl/desktop.odin", #load("../../packages/platform/sdl/desktop.odin")},
	{"packages/platform/linux/platform.json", #load("../../packages/platform/linux/platform.json")},
	{"packages/platform/windows/platform.json", #load("../../packages/platform/windows/platform.json")},
	{"packages/application/surface.odin", #load("../../packages/application/surface.odin")},
	{"packages/platform/macos/platform.json", #load("../../packages/platform/macos/platform.json")},
	{"packages/application/editors.odin", #load("../../packages/application/editors.odin")},
	{"packages/application/messages.odin", #load("../../packages/application/messages.odin")},
	{"packages/application/visuals.odin", #load("../../packages/application/visuals.odin")},
	{"packages/application/panels.odin", #load("../../packages/application/panels.odin")},
	{"packages/application/primitives.odin", #load("../../packages/application/primitives.odin")},
	{"packages/cnc_app/http.odin", #load("../../packages/cnc_app/http.odin")},
	{"packages/cnc_app/live.odin", #load("../../packages/cnc_app/live.odin")},
	{"packages/cnc_app/scheduler.odin", #load("../../packages/cnc_app/scheduler.odin")},
	{"packages/cnc_app/services_darwin.odin", #load("../../packages/cnc_app/services_darwin.odin")},
	{"packages/domain/text_editing/document.odin", #load("../../packages/domain/text_editing/document.odin")},
	{"packages/domain/sum_tree/tree.odin", #load("../../packages/domain/sum_tree/tree.odin")},
	{"packages/cnc_app/host_fallback.odin", #load("../../packages/cnc_app/host_fallback.odin")},
	{"packages/cnc_app/mac_darwin.odin", #load("../../packages/cnc_app/mac_darwin.odin")},
	{"packages/cnc_app/preview.odin", #load("../../packages/cnc_app/preview.odin")},
	{"packages/application/desktop.odin", #load("../../packages/application/desktop.odin")},
	{".gitignore", #load("../../.gitignore")},
	{".prototools", #load("../../.prototools")},
	{".moon/workspace.yml", #load("templates/workspace.yml")},
	{"build/.gitignore", #load("../../build/.gitignore")},
	{"assets/icon.png", #load("templates/icon.png")},
	{"apps/app/moon.yml", #load("../demo/moon.yml")},
	{"apps/app/main.odin", #load("templates/main.odin")},
	{"apps/app/workspace/navigation.odin", #load("templates/workspace/navigation.odin")},
	{"packages/application/composition.odin", #load("../../packages/application/composition.odin")},
	{"packages/application/controls.odin", #load("../../packages/application/controls.odin")},
	{"packages/application/workspace.odin", #load("../../packages/application/workspace.odin")},
	{"packages/application/data.odin", #load("../../packages/application/data.odin")},
	{"packages/application/frame.odin", #load("../../packages/application/frame.odin")},
	{"packages/application/overlay.odin", #load("../../packages/application/overlay.odin")},
	{"packages/domain/rendering/schedule.odin", #load("../../packages/domain/rendering/schedule.odin")},
	{"packages/domain/rendering/policy.odin", #load("../../packages/domain/rendering/policy.odin")},
	{"packages/application/ports.odin", #load("../../packages/application/ports.odin")},
	{"packages/application/retained.odin", #load("../../packages/application/retained.odin")},
	{"packages/application/session.odin", #load("../../packages/application/session.odin")},
	{"packages/components/widgets.odin", #load("../../packages/components/widgets.odin")},
	{"packages/application/sidebar.odin", #load("../../packages/application/sidebar.odin")},
	{"packages/application/text_field.odin", #load("../../packages/application/text_field.odin")},
	{"packages/application/widget.odin", #load("../../packages/application/widget.odin")},
	{"packages/cnc_app/app.odin", #load("../../packages/cnc_app/app.odin")},
	{"packages/cnc_app/desktop.odin", #load("../../packages/cnc_app/desktop.odin")},
	{"packages/cnc_app/effects.odin", #load("../../packages/cnc_app/effects.odin")},
	{"packages/cnc_app/widgets.odin", #load("../../packages/cnc_app/widgets.odin")},
	{"packages/domain/interaction/native_input.odin", #load("../../packages/domain/interaction/native_input.odin")},
	{"packages/domain/interaction/widget.odin", #load("../../packages/domain/interaction/widget.odin")},
	{"packages/domain/layout/layout.odin", #load("../../packages/domain/layout/layout.odin")},
	{"packages/domain/layout/scaffold.odin", #load("../../packages/domain/layout/scaffold.odin")},
	{"packages/domain/layout/sidebar.odin", #load("../../packages/domain/layout/sidebar.odin")},
	{"packages/domain/navigation/focus.odin", #load("../../packages/domain/navigation/focus.odin")},
	{"packages/domain/navigation/scene.odin", #load("../../packages/domain/navigation/scene.odin")},
	{"packages/domain/text_editing/text_edit.odin", #load("../../packages/domain/text_editing/text_edit.odin")},
	{"packages/cnc_core/layout.odin", #load("../../packages/cnc_core/layout.odin")},
	{"packages/cnc_core/native_input.odin", #load("../../packages/cnc_core/native_input.odin")},
	{"packages/cnc_core/scaffold.odin", #load("../../packages/cnc_core/scaffold.odin")},
	{"packages/cnc_core/scene.odin", #load("../../packages/cnc_core/scene.odin")},
	{"packages/cnc_core/text_edit.odin", #load("../../packages/cnc_core/text_edit.odin")},
	{"packages/cnc_core/widget.odin", #load("../../packages/cnc_core/widget.odin")},
	{"packages/cnc_state/actor.odin", #load("../../packages/cnc_state/actor.odin")},
	{"packages/cnc_theme/theme.odin", #load("../../packages/cnc_theme/theme.odin")},
	{"packages/cnc_ui/contracts.odin", #load("../../packages/cnc_ui/contracts.odin")},
	{"packages/cnc_ui/binding_sdl.odin", #load("../../packages/cnc_ui/binding_sdl.odin")},
	{"packages/platform/macos/view.h", #load("../../packages/platform/macos/view.h")},
	{"packages/platform/macos/build.py", #load("../../packages/platform/macos/build.py")},
	{"packages/platform/macos/canvas.odin", #load("../../packages/platform/macos/canvas.odin")},
	{"packages/platform/macos/host.m", #load("../../packages/platform/macos/host.m")},
	{"packages/platform/macos/host.odin", #load("../../packages/platform/macos/host.odin")},
	{"packages/platform/macos/input.odin", #load("../../packages/platform/macos/input.odin")},
	{"packages/platform/macos/drawable.m", #load("../../packages/platform/macos/drawable.m")},
	{"packages/platform/macos/labels.m", #load("../../packages/platform/macos/labels.m")},
	{"packages/platform/macos/metal.m", #load("../../packages/platform/macos/metal.m")},
	{"packages/platform/macos/paint.h", #load("../../packages/platform/macos/paint.h")},
	{"packages/platform/macos/paint.m", #load("../../packages/platform/macos/paint.m")},
	{"packages/platform/macos/services.odin", #load("../../packages/platform/macos/services.odin")},
	{"packages/cnc_ui/offscreen.odin", #load("../../packages/cnc_ui/offscreen.odin")},
	{"packages/cnc_ui/platform_sdl.odin", #load("../../packages/cnc_ui/platform_sdl.odin")},
	{"packages/cnc_ui/ports.odin", #load("../../packages/cnc_ui/ports.odin")},
	{"packages/cnc_ui/canvas.odin", #load("../../packages/cnc_ui/canvas.odin")},
	{"packages/cnc_ui/canvas_text.odin", #load("../../packages/cnc_ui/canvas_text.odin")},
	{"packages/cnc_ui/effects_queue.odin", #load("../../packages/cnc_ui/effects_queue.odin")},
	{"packages/cnc_ui/effects_timer.odin", #load("../../packages/cnc_ui/effects_timer.odin")},
	{"packages/cnc_ui/gpu_canvas.odin", #load("../../packages/cnc_ui/gpu_canvas.odin")},
	{"packages/cnc_ui/gpu_shaders.odin", #load("../../packages/cnc_ui/gpu_shaders.odin")},
	{"packages/cnc_ui/layout.odin", #load("../../packages/cnc_ui/layout.odin")},
	{"packages/cnc_ui/native_dialog.odin", #load("../../packages/cnc_ui/native_dialog.odin")},
	{"packages/cnc_ui/native_events.odin", #load("../../packages/cnc_ui/native_events.odin")},
	{"packages/cnc_ui/native_services.odin", #load("../../packages/cnc_ui/native_services.odin")},
	{"packages/cnc_ui/surface.odin", #load("../../packages/cnc_ui/surface.odin")},
	{"packages/cnc_ui/workspace.odin", #load("../../packages/cnc_ui/workspace.odin")},
	{"packages/cnc_ui/assets/AtkinsonHyperlegible-Regular.ttf", #load("../../packages/cnc_ui/assets/AtkinsonHyperlegible-Regular.ttf")},
	{"packages/cnc_ui/assets/OFL.txt", #load("../../packages/cnc_ui/assets/OFL.txt")},
	{"packages/cnc_ui/assets/canvas.frag", #load("../../packages/cnc_ui/assets/canvas.frag")},
	{"packages/cnc_ui/assets/canvas.frag.spv", #load("../../packages/cnc_ui/assets/canvas.frag.spv")},
	{"packages/cnc_ui/assets/canvas.vert", #load("../../packages/cnc_ui/assets/canvas.vert")},
	{"packages/cnc_ui/assets/canvas.vert.spv", #load("../../packages/cnc_ui/assets/canvas.vert.spv")},
	{"packages/LICENSE", #load("../../LICENSE")},
	{"README.md", #load("templates/README.md")},
}

VERSION :: "0.0.40"
USAGE :: "Usage: cnc version [--json] | upgrade [VERSION] [--check|--dry-run] [--offline] [--app NAME] [--from-cli PATH] | self-update [VERSION] | create [project-name] | add|update|remove router|charts|blocks | packages | install | add --path DIRECTORY | platform add web|macos|linux|windows | doctor | run [--app NAME] | build [--binary] [--target web|macos|linux|windows] | dev [--native] [--target web|macos|linux|windows] | live | profile | click | type | record | replay | test | inspect | screenshot | bench | mcp | release | bundle [--app NAME]"

upgrade_command :: proc(args: []string) -> int {
	exe, err := os.get_executable_path(context.temp_allocator)
	if err != nil { fmt.eprintln(os.error_string(err)); return 1 }
	command := make([dynamic]string, 0, len(args)+6, context.temp_allocator)
	append(&command, "python3", "-c", #load("upgrade.py", string), VERSION, exe, #load("legacy.json", string))
	append(&command, ..args)
	switch args[0] {
	case "packages", "install", "add", "update", "remove":
		for file in optional_files { append(&command, file.path, string(file.contents)) }
		append(&command, fmt.tprintf("%d", len(optional_files)))
	}
	return execute(command[:])
}

main :: proc() {
	os.exit(run(os.args[1:]))
}

run :: proc(args: []string) -> int {
	if len(args) == 0 || args[0] == "-h" || args[0] == "--help" {
		fmt.println(USAGE)
		return 0
	}
	if args[0] == "--version" { fmt.println(VERSION); return 0 }
	switch args[0] {
	case "version", "upgrade", "self-update", "framework-archive":
		return upgrade_command(args)
	case "_icon":
		_, err := io.write_full(os.to_writer(os.stdout), #load("templates/icon.png"))
		return 1 if err != nil else 0
	case "_starter":
		if len(args) != 2 || !valid_name(args[1]) || !create(args[1]) { return 1 }
		return 0
	}
	if args[0] == "packages" || args[0] == "install" || args[0] == "update" || args[0] == "remove" ||
	   (args[0] == "add" && (len(args) < 2 || args[1] != "--path")) {
		return upgrade_command(args)
	}
	if args[0] == "platform" {
		if len(args) != 3 || args[1] != "add" || (args[2] != "web" && args[2] != "macos" && args[2] != "linux" && args[2] != "windows") {
			fmt.eprintln("Usage: cnc platform add web|macos|linux|windows")
			return 2
		}
		if !os.exists("packages/application/surface.odin") {
			fmt.eprintln("cnc: expected a project with platform contract v1")
			return 1
		}
		root := strings.concatenate({"packages/platform/", args[2]}, context.temp_allocator)
		if os.exists(root) {
			fmt.eprintln("cnc: platform directory exists, leaving it unchanged:", root)
			return 1 if !os.exists(strings.concatenate({root,"/platform.json"},context.temp_allocator)) else 0
		}
		if os.exists("cnc.toml") || os.exists("cnc.lock") {
			return upgrade_command([]string{"platform", root})
		}
		selected := make([dynamic]Template_File,0,16,context.temp_allocator)
		source := web_files[:] if args[2]=="web" else files[:]
		for entry in source {
			if strings.has_prefix(entry.path,root) {
				append(&selected, Template_File{entry.path[len(root)+1:],entry.contents})
			}
		}
		subdirs := []string{"host"}
		if args[2]=="macos" { subdirs=[]string{"desktop"} }
		if args[2]=="linux" || args[2]=="windows" { subdirs=nil }
		if !install(root,subdirs,selected[:]) { return 1 }
		fmt.println("Installed",args[2])
		return 0
	}
	if args[0] != "create" {
		command := make([dynamic]string, 0, len(args)+4, context.temp_allocator)
		exe, err := os.get_executable_path(context.temp_allocator)
		if err != nil { fmt.eprintln(os.error_string(err)); return 1 }
		append(&command, "python3", "-c", #load("desktop.py", string), VERSION, exe)
		append(&command, ..args)
		if args[0] == "mcp" {
			append(&command, #load("../storybook/workspace/main.odin", string))
			append(&command, #load("../web/src/gallery.json", string),
			       #load("../../docs/DESKTOP.md", string), #load("../../docs/COMPONENTS.md", string),
			       #load("../web/src/content/docs/getting-started/upgrading.mdx", string),
			       #load("../../docs/ROUTER.md", string),
			       #load("router_example/workspace/navigation.odin", string), #load("router_example/main.odin", string))
		}
		return execute(command[:])
	}
	if len(args) > 2 {
		fmt.eprintln(USAGE)
		return 2
	}
	if len(args) == 2 && (args[1] == "-h" || args[1] == "--help") {
		fmt.println(USAGE)
		return 0
	}

	prompt: [128]byte
	name: string
	if len(args) == 2 {
		name = args[1]
	} else if os.is_tty(os.stdin) {
		fmt.print("Project name: ")
		count, _ := os.read(os.stdin, prompt[:])
		name = strings.trim_space(string(prompt[:count]))
	} else {
		fmt.eprintln(USAGE)
		return 2
	}
	if !valid_name(name) {
		fmt.eprintln("cnc: use 1 to 63 ASCII letters, digits, hyphens, or underscores, starting with a letter or digit.")
		return 2
	}
	if !create(name) { return 1 }
	if code := upgrade_command([]string{"init",name}); code != 0 { return code }
	fmt.printf("Created %s\n\n  cd %s\n  cnc dev\n", name, name)
	when ODIN_OS != .Darwin { check_sdl3_setup() }
	return 0
}

valid_name :: proc(name: string) -> bool {
	if len(name) == 0 || len(name) > 63 { return false }
	for b, i in transmute([]u8)name {
		alnum := ('a' <= b && b <= 'z') || ('A' <= b && b <= 'Z') || ('0' <= b && b <= '9')
		if !alnum && (i == 0 || (b != '-' && b != '_')) { return false }
	}
	lower := strings.to_lower(name, context.temp_allocator)
	switch lower {
	case "con", "prn", "aux", "nul", "com0", "com1", "com2", "com3", "com4", "com5",
	     "com6", "com7", "com8", "com9", "lpt0", "lpt1", "lpt2", "lpt3", "lpt4",
	     "lpt5", "lpt6", "lpt7", "lpt8", "lpt9":
		return false
	}
	return true
}

create :: proc(name: string) -> bool {
	return install(name,directories[:],files[:])
}

install :: proc(name: string, dirs: []string, entries: []Template_File) -> bool {
	if err := os.make_directory(name); err != nil {
		report(name, err)
		return false
	}
	// Only paths created by this invocation are eligible for cleanup.
	created := make([]string,len(dirs)+len(entries)+1,context.temp_allocator)
	created[0] = name
	count := 1
	done := false
	defer if !done {
		for i := count - 1; i >= 0; i -= 1 {
			if err := os.remove(created[i]); err != nil { report(created[i], err) }
		}
	}

	for dir in dirs {
		path := strings.concatenate({name, "/", dir}, context.temp_allocator)
		if err := os.make_directory(path); err != nil {
			report(path, err)
			return false
		}
		created[count] = path
		count += 1
	}
	for entry in entries {
		path := strings.concatenate({name, "/", entry.path}, context.temp_allocator)
		handle, open_err := os.open(path, {.Write, .Create, .Excl})
		if open_err != nil {
			report(path, open_err)
			return false
		}
		created[count] = path
		count += 1

		data := entry.contents
		if entry.path == "README.md" || entry.path == "apps/app/main.odin" {
			content, _ := strings.replace_all(string(data), "CNC Workspace", name, context.temp_allocator)
			data = transmute([]byte)content
		}
		_, write_err := io.write_full(os.to_writer(handle), data)
		close_err := os.close(handle)
		if write_err != nil || close_err != nil {
			report(path, write_err if write_err != nil else close_err)
			return false
		}
	}
	done = true
	return true
}

report :: proc(path: string, err: os.Error) {
	fmt.eprintf("cnc: %s: %s\n", path, os.error_string(err))
}

execute :: proc(command: []string) -> int {
	child, err := os.process_start({command = command, stdin = os.stdin, stdout = os.stdout, stderr = os.stderr})
	if err != nil { fmt.eprintln(os.error_string(err)); return 1 }
	result, wait_err := os.process_wait(child)
	if wait_err != nil || !result.exited { return 1 }
	return int(result.exit_code)
}

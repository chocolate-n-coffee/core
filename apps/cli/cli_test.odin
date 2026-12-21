package main

import "core:testing"
import "core:strings"

@(test)
darwin_install_options_reflect_brew_availability :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	with_brew := sdl_install_options(SDL3, .Darwin, true, false, false, false, false)
	testing.expect(t, len(with_brew) == 3)
	testing.expect(t, len(with_brew[0].command) == 3 && with_brew[0].command[0] == "brew")

	without_brew := sdl_install_options(SDL3, .Darwin, false, false, false, false, false)
	testing.expect(t, len(without_brew) == 3)
	testing.expect(t, len(without_brew[0].command) == 0)
	testing.expect(t, without_brew[0].display == "brew install sdl3")
}

@(test)
linux_install_options_prioritize_detected_package_managers :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	apt := sdl_install_options(SDL3, .Linux, false, true, false, false, false)
	testing.expect(t, len(apt) == 2)
	testing.expect(t, len(apt[0].command) > 0 && apt[0].command[1] == "apt-get")

	arch := sdl_install_options(SDL3, .Linux, false, false, true, false, false)
	testing.expect(t, len(arch) == 2 && arch[0].command[1] == "pacman")

	none := sdl_install_options(SDL3, .Linux, false, false, false, false, false)
	testing.expect(t, len(none) == 2 && len(none[0].command) == 0)
}

@(test)
windows_install_options_include_dll_and_release :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	win := sdl_install_options(SDL3, .Windows, false, false, false, false, false)
	testing.expect(t, len(win) == 3)
	testing.expect(t, win[0].label == "Odin vendor DLL")
}

@(test)
ttf_install_options_use_addon_packages :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	darwin := sdl_install_options(SDL3_TTF, .Darwin, true, false, false, false, false)
	testing.expect(t, darwin[0].display == "brew install sdl3_ttf")
	testing.expect(t, len(darwin[0].command) == 3 && darwin[0].command[2] == "sdl3_ttf")

	linux := sdl_install_options(SDL3_TTF, .Linux, false, true, true, true, false)
	testing.expect(t, linux[0].display == "sudo apt-get install -y libsdl3-ttf-dev")
	testing.expect(t, linux[1].display == "sudo pacman -S sdl3_ttf")
	testing.expect(t, linux[2].display == "sudo dnf install -y SDL3_ttf-devel")

	win := sdl_install_options(SDL3_TTF, .Windows, false, false, false, false, false)
	testing.expect(t, win[1].display == "https://github.com/libsdl-org/SDL_ttf/releases")
	testing.expect(t, win[2].display == "vcpkg install sdl3-ttf")
}

@(test)
parse_install_choice_handles_numbers_yes_and_skips :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	opts := sdl_install_options(SDL3, .Darwin, true, false, false, false, false)

	_, empty_ok := parse_install_choice("\n", opts)
	testing.expect(t, !empty_ok)

	yes_idx, yes_ok := parse_install_choice("y\n", opts)
	testing.expect(t, yes_ok && yes_idx == 0)

	one_idx, one_ok := parse_install_choice("1", opts)
	testing.expect(t, one_ok && one_idx == 0)

	two_idx, two_ok := parse_install_choice("2", opts)
	testing.expect(t, two_ok && two_idx == 1 && len(opts[two_idx].command) == 0)

	_, bad_ok := parse_install_choice("99", opts)
	testing.expect(t, !bad_ok)

	_, text_ok := parse_install_choice("no", opts)
	testing.expect(t, !text_ok)
}

@(test)
detect_sdl3_reports_without_crashing :: proc(t: ^testing.T) {
	defer free_all(context.temp_allocator)
	status := detect_sdl_library(SDL3, current_host_os())
	when ODIN_OS == .Darwin {
		testing.expect(t, status.found && len(status.location) > 0)
	}
}

@(test)
starter_keeps_domain_and_application_independent_of_desktop :: proc(t: ^testing.T) {
	for file in files {
		domain := strings.has_prefix(file.path, "packages/domain/") ||
			strings.has_prefix(file.path, "apps/app/workspace/")
		if !domain && !strings.has_prefix(file.path, "packages/application/") { continue }
		source := string(file.contents)
		for line in strings.split_iterator(&source, "\n") {
			if !strings.has_prefix(strings.trim_space(line), "import ") { continue }
			desktop := strings.contains(line, "vendor:sdl") || strings.contains(line, "cnc_ui") ||
				strings.contains(line, "cnc_app")
			testing.expectf(t, !desktop, "%s depends on the desktop host via %s", file.path, line)
			if domain {
				testing.expectf(t, !strings.contains(line, "cnc:") && !strings.contains(line, "../application"),
					"%s imports a higher layer via %s", file.path, line)
			}
		}
	}
}

package main

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"

Host_OS :: enum {
	Darwin,
	Linux,
	Windows,
	Other,
}

SDL_Library :: struct {
	name, pkg_config, formula: string,
	apt, rpm, vcpkg: string,
	vendor_dir, releases: string,
}

SDL3 :: SDL_Library{
	name = "SDL3", pkg_config = "sdl3", formula = "sdl3",
	apt = "libsdl3-dev", rpm = "SDL3-devel", vcpkg = "sdl3",
	vendor_dir = "vendor\\sdl3", releases = "https://github.com/libsdl-org/SDL/releases",
}

SDL3_TTF :: SDL_Library{
	name = "SDL3_ttf", pkg_config = "SDL3_ttf", formula = "sdl3_ttf",
	apt = "libsdl3-ttf-dev", rpm = "SDL3_ttf-devel", vcpkg = "sdl3-ttf",
	vendor_dir = "vendor\\sdl3\\ttf", releases = "https://github.com/libsdl-org/SDL_ttf/releases",
}

SDL_Status :: struct {
	found:    bool,
	location: string,
}

Install_Option :: struct {
	label:   string,
	command: []string,
	display: string,
}

current_host_os :: proc() -> Host_OS {
	when ODIN_OS == .Darwin {
		return .Darwin
	} else when ODIN_OS == .Linux {
		return .Linux
	} else when ODIN_OS == .Windows {
		return .Windows
	} else {
		return .Other
	}
}

host_os_name :: proc(host: Host_OS) -> string {
	switch host {
	case .Darwin:  return "macOS"
	case .Linux:   return "Linux"
	case .Windows: return "Windows"
	case .Other:   return "this OS"
	}
	return "this OS"
}

find_on_path :: proc(name: string, allocator := context.temp_allocator) -> (string, bool) {
	path_env, ok := os.lookup_env("PATH", allocator)
	if !ok || len(path_env) == 0 { return "", false }
	dirs, err := os.split_path_list(path_env, allocator)
	if err != nil { return "", false }

	sep := "\\" if current_host_os() == .Windows else "/"
	for dir in dirs {
		if len(dir) == 0 { continue }
		candidate := strings.concatenate({strings.trim_right(dir, "/\\"), sep, name}, allocator)
		if os.is_file(candidate) {
			return candidate, true
		}
	}
	return "", false
}

run_probe :: proc(command: []string, allocator := context.temp_allocator) -> (string, bool) {
	state, stdout, _, err := os.process_exec({command = command}, allocator)
	if err != nil || !state.exited || state.exit_code != 0 {
		return "", false
	}
	return strings.trim_space(string(stdout)), true
}

detect_sdl_library :: proc(library: SDL_Library, host := Host_OS.Other, allocator := context.temp_allocator) -> SDL_Status {
	target := host if host != .Other else current_host_os()
	if target == .Windows {
		filename := strings.concatenate({library.name, ".dll"}, allocator)
		if dll, ok := find_on_path(filename, allocator); ok { return {true, dll} }
		if odin_root, ok := os.lookup_env("ODIN_ROOT", allocator); ok && len(odin_root) > 0 {
			candidate := strings.join({strings.trim_right(odin_root, "/\\"), library.vendor_dir, filename}, "\\", allocator)
			if os.is_file(candidate) { return {true, candidate} }
		}
		return {}
	}
	if target != .Darwin && target != .Linux { return {} }

	if _, ok := find_on_path("pkg-config", allocator); ok {
		if _, found := run_probe({"pkg-config", "--exists", library.pkg_config}, allocator); found {
			prefix, has_prefix := run_probe({"pkg-config", "--variable=prefix", library.pkg_config}, allocator)
			if has_prefix && len(prefix) > 0 { return {true, prefix} }
			return {true, strings.concatenate({"pkg-config (", library.pkg_config, ")"}, allocator)}
		}
	}

	extension := ".dylib" if target == .Darwin else ".so"
	filename := strings.concatenate({"lib", library.name, extension}, allocator)
	if library_path, ok := os.lookup_env("LIBRARY_PATH", allocator); ok {
		dirs, _ := os.split_path_list(library_path, allocator)
		for dir in dirs {
			if len(dir) == 0 { continue }
			candidate := strings.join({strings.trim_right(dir, "/"), filename}, "/", allocator)
			if os.is_file(candidate) { return {true, candidate} }
		}
	}

	paths: []string
	if target == .Darwin {
		if _, ok := find_on_path("brew", allocator); ok {
			if prefix, found := run_probe({"brew", "--prefix", library.formula}, allocator); found && len(prefix) > 0 {
				dylib := strings.concatenate({prefix, "/lib/", filename}, allocator)
				dylib0 := strings.concatenate({prefix, "/lib/lib", library.name, ".0.dylib"}, allocator)
				if os.exists(dylib) || os.exists(dylib0) {
					return {true, prefix}
				}
			}
		}
		paths = {
			strings.concatenate({"/opt/homebrew/opt/", library.formula, "/lib"}, allocator),
			"/opt/homebrew/lib",
			strings.concatenate({"/usr/local/opt/", library.formula, "/lib"}, allocator),
			"/usr/local/lib",
		}
	} else {
		paths = {
			"/usr/lib", "/usr/lib/x86_64-linux-gnu", "/usr/lib/aarch64-linux-gnu",
			"/usr/lib64", "/usr/local/lib", "/usr/local/lib64",
		}
	}
	for dir in paths {
		candidate := strings.join({dir, filename}, "/", allocator)
		if os.is_file(candidate) { return {true, candidate} }
	}
	if target == .Darwin {
		framework := strings.concatenate({"/Library/Frameworks/", library.name, ".framework"}, allocator)
		if os.exists(framework) { return {true, framework} }
	}
	return {}
}

command_option :: proc(label: string, command: []string, allocator := context.temp_allocator) -> Install_Option {
	return {label, slice.clone(command, allocator), strings.join(command, " ", allocator)}
}

sdl_install_options :: proc(
	library: SDL_Library,
	host: Host_OS,
	has_brew, has_apt, has_pacman, has_dnf, has_zypper: bool,
	allocator := context.temp_allocator,
) -> []Install_Option {
	options := make([dynamic]Install_Option, allocator)
	switch host {
	case .Darwin:
		brew := command_option("Homebrew (can run now)", {"brew", "install", library.formula}, allocator)
		if has_brew {
			append(&options, brew)
		} else {
			append(&options, Install_Option{label = "Homebrew", display = brew.display})
		}
		append(&options, Install_Option{
			label = "Official release (.dmg / XCFramework)",
			display = library.releases,
		})
		append(&options, Install_Option{
			label = "Build from source (CMake)",
			display = "cmake -S . -B build && cmake --build build && sudo cmake --install build",
		})

	case .Linux:
		if has_apt {
			append(&options, command_option("Debian / Ubuntu (apt)",
				{"sudo", "apt-get", "install", "-y", library.apt}, allocator))
		}
		if has_pacman {
			append(&options, command_option("Arch Linux (pacman)",
				{"sudo", "pacman", "-S", library.formula}, allocator))
		}
		if has_dnf {
			append(&options, command_option("Fedora (dnf)",
				{"sudo", "dnf", "install", "-y", library.rpm}, allocator))
		}
		if has_zypper {
			append(&options, command_option("openSUSE (zypper)",
				{"sudo", "zypper", "install", "-y", library.rpm}, allocator))
		}
		if !has_apt && !has_pacman && !has_dnf && !has_zypper {
			append(&options, Install_Option{
				label = "Distro package manager",
				display = strings.concatenate({"apt: ", library.apt, " | pacman: ", library.formula,
					" | dnf: ", library.rpm}, allocator),
			})
		}
		append(&options, Install_Option{
			label = "Build from source (CMake)",
			display = strings.concatenate({library.releases,
				" (cmake -S . -B build && cmake --build build && sudo cmake --install build)"}, allocator),
		})

	case .Windows:
		append(&options, Install_Option{
			label = "Odin vendor DLL",
			display = strings.concatenate({"Use ", library.name, ".lib in %ODIN_ROOT%\\", library.vendor_dir,
				" and place ", library.name, ".dll in build\\ or on PATH"}, allocator),
		})
		append(&options, Install_Option{
			label = "Official release (.zip)",
			display = library.releases,
		})
		append(&options, Install_Option{
			label = "vcpkg",
			display = strings.concatenate({"vcpkg install ", library.vcpkg}, allocator),
		})

	case .Other:
		append(&options, Install_Option{
			label = "Build from source (CMake)",
			display = library.releases,
		})
	}
	return options[:]
}

parse_install_choice :: proc(input: string, options: []Install_Option) -> (int, bool) {
	trimmed := strings.trim_space(input)
	if len(trimmed) == 0 { return -1, false }
	lower := strings.to_lower(trimmed, context.temp_allocator)
	if lower == "y" || lower == "yes" {
		for opt, i in options {
			if len(opt.command) > 0 { return i, true }
		}
		return -1, false
	}
	idx := 0
	for ch in trimmed {
		if ch < '0' || ch > '9' { return -1, false }
		idx = idx * 10 + int(ch - '0')
	}
	if idx < 1 || idx > len(options) { return -1, false }
	return idx - 1, true
}

check_sdl3_setup :: proc() {
	host := current_host_os()
	check_sdl_library(SDL3, host)
	check_sdl_library(SDL3_TTF, host)
}

check_sdl_library :: proc(library: SDL_Library, host: Host_OS) {
	status := detect_sdl_library(library, host)
	if status.found {
		fmt.printf("\n%s (%s): found at %s\n", library.name, host_os_name(host), status.location)
		return
	}

	_, has_brew := find_on_path("brew")
	_, has_apt := find_on_path("apt-get")
	_, has_pacman := find_on_path("pacman")
	_, has_dnf := find_on_path("dnf")
	_, has_zypper := find_on_path("zypper")

	options := sdl_install_options(library, host, has_brew, has_apt, has_pacman, has_dnf, has_zypper)
	fmt.printf("\n%s (%s): not detected. Install options:\n", library.name, host_os_name(host))
	runnable_count := 0
	for opt, i in options {
		fmt.printf("  %d. %s: %s\n", i + 1, opt.label, opt.display)
		if len(opt.command) > 0 { runnable_count += 1 }
	}

	if runnable_count == 0 || !os.is_tty(os.stdin) || !os.is_tty(os.stdout) {
		return
	}

	fmt.print("\nChoose an option number to run now (or press Enter to skip): ")
	buf: [64]byte
	count, read_err := os.read(os.stdin, buf[:])
	if read_err != nil || count <= 0 { return }

	chosen, ok := parse_install_choice(string(buf[:count]), options)
	if !ok { return }

	opt := options[chosen]
	if len(opt.command) == 0 {
		fmt.printf("Follow option %d manually: %s\n", chosen + 1, opt.display)
		return
	}
	fmt.printf("Running: %s\n", opt.display)
	proc_handle, start_err := os.process_start({
		command = opt.command,
		stdin   = os.stdin,
		stdout  = os.stdout,
		stderr  = os.stderr,
	})
	if start_err != nil {
		fmt.eprintf("cnc: failed to start installer: %s\n", os.error_string(start_err))
		return
	}
	proc_state, wait_err := os.process_wait(proc_handle)
	if wait_err != nil || !proc_state.exited || proc_state.exit_code != 0 {
		fmt.eprintf("cnc: %s install did not complete cleanly; you can install it manually before running the app.\n", library.name)
		return
	}
	fmt.printf("%s installation finished.\n", library.name)
}

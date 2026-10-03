## Informational platform identity for LAN menus. It does not gate compatibility.
extends RefCounted


static func local_info() -> Dictionary:
	# Report the running binary's architecture, including when it runs under emulation.
	return normalize({"build_os": OS.get_name(), "build_arch": Engine.get_architecture_name()})


static func normalize(info: Dictionary) -> Dictionary:
	var os_name: String = str(info.get("build_os", "")).strip_edges()
	var arch: String = str(info.get("build_arch", "")).strip_edges().to_lower()
	if os_name not in ["Windows", "macOS", "Linux", "Android", "iOS", "Web", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]:
		os_name = ""
	match arch:
		"x86_64", "amd64": arch = "amd64"
		"x86_32", "x86", "i386", "i686": arch = "x86"
		"aarch64", "arm64": arch = "arm64"
		"arm32", "armv7", "armv7a", "arm": arch = "arm32"
		"riscv64", "rv64": arch = "riscv64"
		"wasm32", "wasm64", "ppc64", "loongarch64": pass
		_: arch = ""
	return {"build_os": os_name, "build_arch": arch}


static func label(info: Dictionary) -> String:
	var platform: Dictionary = normalize(info)
	var os_name: String = platform["build_os"]
	var arch: String = platform["build_arch"]
	return "%s · %s" % [os_name if not os_name.is_empty() else "Unknown OS",
		arch if not arch.is_empty() else "Unknown architecture"]

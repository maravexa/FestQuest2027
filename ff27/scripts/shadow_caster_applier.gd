## ShadowCasterApplier — the GeometryInstance3D half of VideoSettings' Object Shadows option.
##
## This exists as its own file for ONE reason: VideoSettings is an autoload, so it is parsed at boot
## in every build, and the Icons TCG standalone boots on a `disable_3d=yes` engine template where
## naming GeometryInstance3D is a compile error (see BuildProfile.has_3d). Keeping the walk here and
## having VideoSettings reach it through a runtime `load()` means the 3D class is never resolved in a
## binary that has no 3D.
##
## Nothing else about the behaviour changed: the walk, the group set and the keep_shadow opt-out are
## the same code that used to live inline in VideoSettings, and the public entry points are still
## VideoSettings.apply_object_shadows_to_tree / apply_object_shadows_to, so no caller moved.
class_name ShadowCasterApplier
extends RefCounted


## Applies [enabled] to every node in [groups] found in [tree]. Called from
## VideoSettings.apply_object_shadows_to_tree.
static func apply_to_tree(tree: SceneTree, groups: Array, enabled: bool) -> void:
	if tree == null:
		return
	var mode: int = _mode(enabled)
	for group: StringName in groups:
		for node: Node in tree.get_nodes_in_group(group):
			_set_cast_shadow_recursive(node, mode)


## Applies [enabled] to a single freshly-spawned subtree. Called from
## VideoSettings.apply_object_shadows_to.
static func apply_to(node: Node, enabled: bool) -> void:
	if node == null:
		return
	_set_cast_shadow_recursive(node, _mode(enabled))


static func _mode(enabled: bool) -> int:
	return GeometryInstance3D.SHADOW_CASTING_SETTING_ON if enabled \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _set_cast_shadow_recursive(node: Node, mode: int) -> void:
	# Nodes flagged keep_shadow (palm fronds) opt OUT of the OFF walk, so they still cast once the sun shadow
	# is enabled even in the cheap "object shadows off" mode — a bounded set of targeted shadow casters.
	if node is GeometryInstance3D and not (mode == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and node.has_meta(&"keep_shadow")):
		(node as GeometryInstance3D).cast_shadow = mode as GeometryInstance3D.ShadowCastingSetting
	for child: Node in node.get_children():
		_set_cast_shadow_recursive(child, mode)

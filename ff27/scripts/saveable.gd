class_name Saveable
extends RefCounted

## Interface for objects that participate in save/load.
## Objects don't need to extend this — just implement the methods.
## FF27SaveManager finds saveables by group membership.
##
## Duck-typed contract: any node in a "saveable_*" group with these methods:
##   func get_save_id() -> String
##   func save_data() -> Dictionary
##   func load_data(data: Dictionary) -> void

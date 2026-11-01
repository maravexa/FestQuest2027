extends VBoxContainer
signal parameters_changed(values: Dictionary)
const Beam=preload("res://shared/vfx/beam_parameters.gd")
const Row=preload("res://shared/ui/editor_field_row.gd")
var fields: Dictionary={}
var syncing:=false
func _init() -> void:
 add_theme_constant_override("separation",8)
 for entry in [["beam_flow","Particle flow",["Static","Forward toward target","Backward toward source"]],["beam_orbit_pattern","Orbit pattern",["Orbit","Helical twisted pair"]]]:
  var field=preload("res://shared/ui/editor_asset_choice.gd").new()
  for text in entry[2]:field.add_item(text)
  fields[entry[0]]=field;add_child(Row.create(entry[1],field));field.item_selected.connect(func(_index):_changed())
 for entry in [["beam_flow_velocity","Flow speed (units/sec)",0.0,600.0,5.0],["beam_density","Particle density",0.25,3.0,0.25]]:
  var line:=HBoxContainer.new();line.add_theme_constant_override("separation",8)
  var slider:=HSlider.new();slider.min_value=entry[2];slider.max_value=entry[3];slider.step=entry[4];slider.size_flags_horizontal=Control.SIZE_EXPAND_FILL;slider.custom_minimum_size.x=100;line.add_child(slider)
  var spin:=SpinBox.new();spin.min_value=entry[2];spin.max_value=entry[3];spin.step=0.0;spin.custom_minimum_size.x=100;line.add_child(spin)
  fields[entry[0]]=spin
  slider.value_changed.connect(func(value):spin.value=value)
  spin.value_changed.connect(func(value):slider.set_value_no_signal(value);_changed())
  add_child(Row.create(entry[1],line))
 var core:=CheckBox.new();core.text="Visible";fields.beam_core_visible=core;add_child(Row.create("Beam core",core));core.toggled.connect(func(_value):_changed())
 load_values({})
func values() -> Dictionary:
 return Beam.read({"beam_flow":fields.beam_flow.selected,"beam_orbit_pattern":fields.beam_orbit_pattern.selected,"beam_flow_velocity":fields.beam_flow_velocity.value,"beam_density":fields.beam_density.value,"beam_core_visible":fields.beam_core_visible.button_pressed})
func load_values(source: Variant) -> void:
 syncing=true
 var data:=Beam.read(source)
 for key in data:
  var field=fields[key]
  if field is OptionButton:field.select(int(data[key]))
  elif field is BaseButton:field.set_pressed_no_signal(bool(data[key]))
  else:field.value=float(data[key])
 syncing=false
func _changed() -> void:
 if not syncing:parameters_changed.emit(values())

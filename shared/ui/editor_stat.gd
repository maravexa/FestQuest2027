extends VBoxContainer
## Two-row stat cell; the retained SpinBox is the serialization/value model.
static func create(title: String, color: Color, low: float, high: float, initial: float) -> Dictionary:
	var cell := new();cell.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var spin := SpinBox.new();spin.min_value=low;spin.max_value=high;spin.value=initial;spin.hide();cell.add_child(spin)
	var row := HBoxContainer.new();row.add_theme_constant_override("separation",8);cell.add_child(row)
	var value := Label.new();value.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	value.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER;value.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	value.add_theme_font_size_override("font_size",30);value.add_theme_color_override("font_color",color.lightened(0.18))
	value.add_theme_color_override("font_outline_color",color.lightened(0.18));value.add_theme_constant_override("outline_size",1)
	var left := preload("res://shared/ui/audio_transport.gd").button("−","Decrease "+title,func():spin.value-=spin.step)
	var right := preload("res://shared/ui/audio_transport.gd").button("+","Increase "+title,func():spin.value+=spin.step)
	left.custom_minimum_size=Vector2(44,62);right.custom_minimum_size=Vector2(44,62)
	row.add_child(left);row.add_child(value);row.add_child(right)
	var caption := Label.new();caption.text=title;caption.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size",22);cell.add_child(caption)
	var refresh := func(_v: float): value.text=str(int(spin.value));left.disabled=spin.value<=low;right.disabled=spin.value>=high
	spin.value_changed.connect(refresh);refresh.call(spin.value)
	return {"container":cell,"spin":spin,"decrement":left,"increment":right,"value_label":value}
static func grid(min_width: float = 180) -> GridContainer:
	var grid := GridContainer.new();grid.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",12);grid.add_theme_constant_override("v_separation",12)
	var grid_ref: WeakRef = weakref(grid)
	var adapt:=func():
		var live_grid := grid_ref.get_ref() as GridContainer
		if live_grid == null or not live_grid.is_inside_tree(): return
		var available:float=live_grid.size.x
		var ancestor:Node=live_grid.get_parent()
		while ancestor!=null:
			if ancestor is Control and ancestor.size.x>0:available=minf(available,maxf(1,ancestor.size.x-24))
			ancestor=ancestor.get_parent()
		live_grid.columns=mini(maxi(1,live_grid.get_child_count()),clampi(int((available+12)/(min_width+12)),1,4))
	grid.resized.connect(adapt)
	var observed:Array[Control]=[]
	grid.tree_exiting.connect(func():
		for control in observed:
			if is_instance_valid(control) and control.resized.is_connected(adapt):control.resized.disconnect(adapt))
	grid.ready.connect(func():
		var ancestor:Node=grid.get_parent()
		while ancestor!=null:
			if ancestor is Control:ancestor.resized.connect(adapt);observed.append(ancestor)
			ancestor=ancestor.get_parent()
		adapt.call_deferred())
	return grid

@tool
extends Button
## "Ground" button of the 3D toolbar. Opens a panel with the Ground Level
## options. It only reports changes (setting_changed) and shows the values it
## is given (sync); the plugin stores them in the editor settings.

signal setting_changed(setting: String, value: Variant)

const PREFIX := "plugins/ground_level/"

var _panel: PopupPanel
var _checks := {}
var _color_button: ColorPickerButton
var _opacity_slider: HSlider
var _opacity_value: Label
var _style_grid: GridContainer
var _match_grid: CheckBox
var _enabled := true


func _init() -> void:
	text = "Ground"
	tooltip_text = "Ground Level: plane at Y = 0 and height of the selected nodes."
	flat = true
	focus_mode = Control.FOCUS_NONE
	# The plugin is in English: don't let the editor translate "Enabled" alone.
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	_build_panel()
	pressed.connect(_open_panel)


func _ready() -> void:
	icon = get_theme_icon("arrow", "OptionButton")
	icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT


## Shows the current values without emitting setting_changed.
func sync(values: Dictionary) -> void:
	for setting in _checks:
		(_checks[setting] as CheckBox).set_pressed_no_signal(values[setting])
	_color_button.color = values[PREFIX + "plane_color"]
	_opacity_slider.set_value_no_signal(values[PREFIX + "plane_opacity"])
	_update_opacity_label()
	_enabled = values[PREFIX + "enabled"]
	_match_grid.set_pressed_no_signal(values[PREFIX + "match_grid_color"])
	_match_grid.disabled = not _enabled
	# Dim the button and the options when everything is off.
	modulate.a = 1.0 if _enabled else 0.55
	for setting in _checks:
		if setting != PREFIX + "enabled":
			(_checks[setting] as CheckBox).disabled = not _enabled
	# With Match Grid Color, the swatch shows the grid color and is read-only.
	_color_button.disabled = not _enabled or _match_grid.button_pressed
	_opacity_slider.editable = _enabled
	# Darken rather than fade, so the color swatch shows no checkerboard.
	_style_grid.modulate = Color.WHITE if _enabled else Color(0.5, 0.5, 0.5)


func _build_panel() -> void:
	_panel = PopupPanel.new()
	_panel.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	add_child(_panel)

	var box := VBoxContainer.new()
	_panel.add_child(box)

	_add_check(box, "enabled", "Enabled", "Turn all Ground Level helpers on or off.")
	box.add_child(HSeparator.new())
	_add_check(box, "show_plane", "Ground Plane", "Translucent plane on Y = 0.")
	_add_check(box, "show_height_line", "Height Line", "Line from the selected nodes to the ground, with a mark where it hits it.")
	_add_check(box, "show_height_label", "Height Label", "Height of the selected nodes (green above the ground, red below).")
	_add_check(box, "show_cut_outline", "Cut Outline", "Where the bounding box of the selected nodes cuts the ground.")
	box.add_child(HSeparator.new())

	_match_grid = CheckBox.new()
	_match_grid.text = "Match Grid Color"
	_match_grid.tooltip_text = "Use the color of the 3D grid (Editor Settings > Editors > 3D),\nso the plane follows the editor theme."
	_match_grid.toggled.connect(func(pressed: bool) -> void:
		setting_changed.emit(PREFIX + "match_grid_color", pressed))
	box.add_child(_match_grid)

	var grid := GridContainer.new()
	grid.columns = 2
	box.add_child(grid)
	_style_grid = grid

	grid.add_child(_make_label("Color"))
	_color_button = ColorPickerButton.new()
	_color_button.edit_alpha = false
	_color_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_color_button.tooltip_text = "Color of the ground plane."
	_color_button.color_changed.connect(func(color: Color) -> void:
		setting_changed.emit(PREFIX + "plane_color", color))
	grid.add_child(_color_button)

	grid.add_child(_make_label("Opacity"))
	var opacity_row := HBoxContainer.new()
	opacity_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(opacity_row)
	_opacity_slider = HSlider.new()
	_opacity_slider.min_value = 0.0
	_opacity_slider.max_value = 1.0
	_opacity_slider.step = 0.01
	_opacity_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opacity_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_opacity_slider.tooltip_text = "Opacity of the ground plane."
	_opacity_slider.value_changed.connect(func(value: float) -> void:
		_update_opacity_label()
		setting_changed.emit(PREFIX + "plane_opacity", value))
	opacity_row.add_child(_opacity_slider)
	_opacity_value = Label.new()
	_opacity_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	opacity_row.add_child(_opacity_value)


func _add_check(parent: Control, key: String, label: String, tooltip: String) -> void:
	var check := CheckBox.new()
	check.text = label
	check.tooltip_text = tooltip
	check.toggled.connect(func(pressed: bool) -> void:
		setting_changed.emit(PREFIX + key, pressed))
	parent.add_child(check)
	_checks[PREFIX + key] = check


func _make_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label


func _update_opacity_label() -> void:
	_opacity_value.text = "%d%%" % roundi(_opacity_slider.value * 100.0)


func _open_panel() -> void:
	var scale := EditorInterface.get_editor_scale()
	_opacity_slider.custom_minimum_size.x = 120.0 * scale
	_opacity_value.custom_minimum_size.x = 40.0 * scale
	_panel.reset_size()
	_panel.popup(Rect2i(Vector2i(get_screen_position() + Vector2(0.0, size.y)), Vector2i.ZERO))

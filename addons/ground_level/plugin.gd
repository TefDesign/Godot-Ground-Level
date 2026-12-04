@tool
extends EditorPlugin
## Ground Level: editor-only helpers to see where Y = 0 is in the 3D view.
##
## - A translucent plane on Y = 0, created with the RenderingServer in the
##   edited world (no node is added to the scene, nothing is saved or run).
## - For each selected Node3D, a vertical line from its origin to the ground,
##   a mark at the impact point and its height (green above, red below).
## - When a selected node crosses Y = 0, the outline where its bounding box
##   (AABB) cuts the ground.
## - A "Ground" menu in the 3D toolbar to change all of this. Every control is
##   bound to an editor setting (Editor Settings > Plugins > Ground Level).

const GroundLevelMenu := preload("ground_level_menu.gd")

const SETTINGS_PREFIX := "plugins/ground_level/"
const SETTING_ENABLED := SETTINGS_PREFIX + "enabled"
const SETTING_COLOR := SETTINGS_PREFIX + "plane_color"
const SETTING_OPACITY := SETTINGS_PREFIX + "plane_opacity"
const SETTING_SHOW_PLANE := SETTINGS_PREFIX + "show_plane"
const SETTING_MATCH_GRID := SETTINGS_PREFIX + "match_grid_color"
## Godot's own 3D grid color (also set by editor theme plugins). Only read.
const GRID_COLOR_SETTING := "editors/3d/primary_grid_color"
const SETTING_SHOW_LINE := SETTINGS_PREFIX + "show_height_line"
const SETTING_SHOW_LABEL := SETTINGS_PREFIX + "show_height_label"
const SETTING_SHOW_CUT := SETTINGS_PREFIX + "show_cut_outline"

const DEFAULT_ENABLED := true
const DEFAULT_COLOR := Color(0.3, 0.5, 0.8)
const DEFAULT_OPACITY := 0.35
const DEFAULT_SHOW_PLANE := true
const DEFAULT_MATCH_GRID := false
const DEFAULT_SHOW_LINE := true
const DEFAULT_SHOW_LABEL := true
const DEFAULT_SHOW_CUT := true

const ABOVE_COLOR := Color(0.35, 0.9, 0.45)
const BELOW_COLOR := Color(1.0, 0.35, 0.35)
const OUTLINE_COLOR := Color(0.0, 0.0, 0.0, 0.6)
const LABEL_BACKGROUND := Color(0.0, 0.0, 0.0, 0.65)
const CUT_COLOR := Color(1.0, 0.75, 0.2)
const CUT_FILL_COLOR := Color(1.0, 0.75, 0.2, 0.15)
## Visual instances merged into one bounding box, per selected node.
const MAX_CUT_INSTANCES := 256

## Size of the plane mesh; the shader fades it out well before its edges.
const PLANE_SIZE := 10000.0
## Radius of the impact mark, in screen pixels (before editor scale).
const MARK_RADIUS_PX := 8.0
const MARK_SEGMENTS := 24
## Do not draw markers for huge selections.
const MAX_MARKED_NODES := 64
## Height label box, in screen pixels (before editor scale).
const LABEL_PADDING_X := 6.0
const LABEL_PADDING_Y := 3.0
## Height of digits and capitals, as a fraction of the font size (about 0.73
## for Inter, the default editor font). The label box is fitted to it, because
## the font ascent leaves extra room above the digits.
const LABEL_CAP_HEIGHT_RATIO := 0.73

## Languages that write decimals with a comma.
const COMMA_DECIMAL_LANGUAGES := [
	"fr", "de", "es", "it", "pt", "nl", "ru", "uk", "pl", "cs", "sk", "sv",
	"da", "nb", "fi", "tr", "el", "hu", "ro", "bg", "id", "vi",
]

var _enabled := DEFAULT_ENABLED
var _show_plane := DEFAULT_SHOW_PLANE
var _show_line := DEFAULT_SHOW_LINE
var _show_label := DEFAULT_SHOW_LABEL
var _show_cut := DEFAULT_SHOW_CUT
var _mesh: PlaneMesh
var _material: ShaderMaterial
var _instance := RID()
var _scenario := RID()
var _menu: GroundLevelMenu
var _last_state_hash := 0


func _enter_tree() -> void:
	_register_settings()

	_mesh = PlaneMesh.new()
	_mesh.size = Vector2(PLANE_SIZE, PLANE_SIZE)
	_material = ShaderMaterial.new()
	_material.shader = preload("ground_plane.gdshader")

	_menu = GroundLevelMenu.new()
	_menu.setting_changed.connect(_on_menu_setting_changed)
	add_control_to_container(CONTAINER_SPATIAL_EDITOR_MENU, _menu)

	EditorInterface.get_editor_settings().settings_changed.connect(_on_settings_changed)
	EditorInterface.get_selection().selection_changed.connect(_on_selection_changed)
	scene_changed.connect(_on_scene_changed)

	set_force_draw_over_forwarding_enabled()
	_apply_settings()


func _exit_tree() -> void:
	EditorInterface.get_editor_settings().settings_changed.disconnect(_on_settings_changed)
	EditorInterface.get_selection().selection_changed.disconnect(_on_selection_changed)
	scene_changed.disconnect(_on_scene_changed)

	_free_plane()
	if is_instance_valid(_menu):
		remove_control_from_container(CONTAINER_SPATIAL_EDITOR_MENU, _menu)
		_menu.queue_free()
	_menu = null
	_material = null
	_mesh = null
	update_overlays()


func _process(_delta: float) -> void:
	if not _enabled or not (_show_line or _show_label or _show_cut):
		return
	# Redraw the overlays only when a selected node or a camera has moved.
	var state := []
	for node in _selected_nodes():
		state.append(node.global_transform)
	for i in 4:
		var camera := EditorInterface.get_editor_viewport_3d(i).get_camera_3d()
		if camera:
			state.append(camera.global_transform)
	var state_hash := hash(state)
	if state_hash != _last_state_hash:
		_last_state_hash = state_hash
		update_overlays()


# --- Settings ---------------------------------------------------------------

func _register_settings() -> void:
	var settings := EditorInterface.get_editor_settings()
	_add_setting(settings, SETTING_ENABLED, DEFAULT_ENABLED, TYPE_BOOL)
	_add_setting(settings, SETTING_COLOR, DEFAULT_COLOR, TYPE_COLOR, PROPERTY_HINT_COLOR_NO_ALPHA)
	_add_setting(settings, SETTING_OPACITY, DEFAULT_OPACITY, TYPE_FLOAT, PROPERTY_HINT_RANGE, "0,1,0.01")
	_add_setting(settings, SETTING_SHOW_PLANE, DEFAULT_SHOW_PLANE, TYPE_BOOL)
	_add_setting(settings, SETTING_MATCH_GRID, DEFAULT_MATCH_GRID, TYPE_BOOL)
	_add_setting(settings, SETTING_SHOW_LINE, DEFAULT_SHOW_LINE, TYPE_BOOL)
	_add_setting(settings, SETTING_SHOW_LABEL, DEFAULT_SHOW_LABEL, TYPE_BOOL)
	_add_setting(settings, SETTING_SHOW_CUT, DEFAULT_SHOW_CUT, TYPE_BOOL)


func _add_setting(settings: EditorSettings, setting: String, default_value: Variant,
		type: int, hint := PROPERTY_HINT_NONE, hint_string := "") -> void:
	if not settings.has_setting(setting):
		settings.set_setting(setting, default_value)
	settings.set_initial_value(setting, default_value, false)
	settings.add_property_info({
		"name": setting,
		"type": type,
		"hint": hint,
		"hint_string": hint_string,
	})


func _on_settings_changed() -> void:
	var settings := EditorInterface.get_editor_settings()
	# The grid color matters too: the plane can follow it (Match Grid Color).
	if settings.check_changed_settings_in_group(SETTINGS_PREFIX.trim_suffix("/")) \
			or settings.check_changed_settings_in_group(GRID_COLOR_SETTING):
		_apply_settings()


func _apply_settings() -> void:
	var settings := EditorInterface.get_editor_settings()
	_enabled = settings.get_setting(SETTING_ENABLED)
	_show_plane = settings.get_setting(SETTING_SHOW_PLANE)
	_show_line = settings.get_setting(SETTING_SHOW_LINE)
	_show_label = settings.get_setting(SETTING_SHOW_LABEL)
	_show_cut = settings.get_setting(SETTING_SHOW_CUT)
	var match_grid: bool = settings.get_setting(SETTING_MATCH_GRID)
	var color: Color = settings.get_setting(SETTING_COLOR)
	if match_grid and settings.has_setting(GRID_COLOR_SETTING):
		var grid_color: Color = settings.get_setting(GRID_COLOR_SETTING)
		color = Color(grid_color, 1.0)
	var opacity := clampf(settings.get_setting(SETTING_OPACITY), 0.0, 1.0)
	_material.set_shader_parameter("plane_color", Color(color, opacity))
	_menu.sync({
		SETTING_ENABLED: _enabled,
		SETTING_SHOW_PLANE: _show_plane,
		SETTING_SHOW_LINE: _show_line,
		SETTING_SHOW_LABEL: _show_label,
		SETTING_SHOW_CUT: _show_cut,
		SETTING_MATCH_GRID: match_grid,
		SETTING_COLOR: color,
		SETTING_OPACITY: opacity,
	})
	_update_plane()
	update_overlays()


func _on_menu_setting_changed(setting: String, value: Variant) -> void:
	# Goes through the editor setting, so the state is saved and shared with
	# the Editor Settings dialog. _apply_settings() runs on settings_changed.
	EditorInterface.get_editor_settings().set_setting(setting, value)


# --- Ground plane -----------------------------------------------------------

func _on_scene_changed(_scene_root: Node) -> void:
	_update_plane()


func _on_selection_changed() -> void:
	update_overlays()


## Creates the plane in the world shown by the 3D viewports, or moves it there
## if that world changed. Hides it when the plugin is disabled.
func _update_plane() -> void:
	var scenario := _editor_scenario()
	if scenario != _scenario:
		_free_plane()
	if not scenario.is_valid():
		return
	if not _instance.is_valid():
		_scenario = scenario
		_instance = RenderingServer.instance_create2(_mesh.get_rid(), _scenario)
		RenderingServer.instance_geometry_set_material_override(_instance, _material.get_rid())
		RenderingServer.instance_geometry_set_cast_shadows_setting(
				_instance, RenderingServer.SHADOW_CASTING_SETTING_OFF)
		# The shader moves the quad under the camera: never cull it.
		RenderingServer.instance_set_custom_aabb(_instance,
				AABB(Vector3(-1e7, -1.0, -1e7), Vector3(2e7, 2.0, 2e7)))
	RenderingServer.instance_set_visible(_instance, _enabled and _show_plane)


func _free_plane() -> void:
	if _instance.is_valid():
		RenderingServer.free_rid(_instance)
	_instance = RID()
	_scenario = RID()


func _editor_scenario() -> RID:
	var viewport := EditorInterface.get_editor_viewport_3d(0)
	if viewport == null:
		return RID()
	var world := viewport.find_world_3d()
	return world.scenario if world else RID()


# --- Height markers ---------------------------------------------------------

func _forward_3d_force_draw_over_viewport(overlay: Control) -> void:
	if not _enabled or not (_show_line or _show_label or _show_cut):
		return
	var viewport := _viewport_for_overlay(overlay)
	if viewport == null:
		return
	var camera := viewport.get_camera_3d()
	if camera == null:
		return
	var nodes := _selected_nodes()
	if nodes.is_empty():
		return
	# The SubViewport can render at a lower resolution than the overlay.
	var to_overlay := overlay.size / Vector2(viewport.size)
	var editor_scale := EditorInterface.get_editor_scale()
	var theme := EditorInterface.get_editor_theme()
	var font := theme.get_font("bold", "EditorFonts")
	var font_size := theme.get_font_size("main_size", "EditorFonts")
	for node in nodes:
		if _show_cut:
			_draw_cut_outline(overlay, camera, to_overlay, editor_scale, node)
		_draw_marker(overlay, camera, to_overlay, editor_scale, font, font_size, node.global_position)


func _draw_marker(overlay: Control, camera: Camera3D, to_overlay: Vector2, editor_scale: float,
		font: Font, font_size: int, origin: Vector3) -> void:
	var impact := Vector3(origin.x, 0.0, origin.z)
	var color := ABOVE_COLOR if origin.y >= 0.0 else BELOW_COLOR

	if _show_line:
		_draw_line_and_mark(overlay, camera, to_overlay, editor_scale, origin, impact, color)
	if _show_label:
		_draw_label(overlay, camera, to_overlay, editor_scale, font, font_size, origin, color)


func _draw_line_and_mark(overlay: Control, camera: Camera3D, to_overlay: Vector2, editor_scale: float,
		origin: Vector3, impact: Vector3, color: Color) -> void:
	# Vertical line, clipped to what is in front of the camera.
	var segment := clip_segment(camera, origin, impact)
	if segment.size() == 2:
		var a := camera.unproject_position(segment[0]) * to_overlay
		var b := camera.unproject_position(segment[1]) * to_overlay
		overlay.draw_line(a, b, OUTLINE_COLOR, 4.0 * editor_scale, true)
		overlay.draw_line(a, b, color, 2.0 * editor_scale, true)

	# Impact mark: a circle lying on the ground, so it reads in perspective.
	var world_per_pixel := _world_per_pixel(camera, impact, overlay.size.y)
	if world_per_pixel > 0.0:
		var radius := MARK_RADIUS_PX * editor_scale * world_per_pixel
		var ring := PackedVector2Array()
		for i in MARK_SEGMENTS + 1:
			var angle := TAU * i / MARK_SEGMENTS
			var point := impact + Vector3(cos(angle), 0.0, sin(angle)) * radius
			if camera.is_position_behind(point):
				ring.clear()
				break
			ring.append(camera.unproject_position(point) * to_overlay)
		if ring.size() > 2:
			overlay.draw_polyline(ring, OUTLINE_COLOR, 4.0 * editor_scale, true)
			overlay.draw_polyline(ring, color, 2.0 * editor_scale, true)
			overlay.draw_circle(camera.unproject_position(impact) * to_overlay, 2.0 * editor_scale, color)


## Height label next to the origin. The box is fitted to the digits (no room
## for descenders or for the ascent above them), so the text looks centered.
func _draw_label(overlay: Control, camera: Camera3D, to_overlay: Vector2, editor_scale: float,
		font: Font, font_size: int, origin: Vector3, color: Color) -> void:
	if camera.is_position_behind(origin):
		return
	var text := "Y = " + format_height(origin.y)
	var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var cap_height := roundf(font_size * LABEL_CAP_HEIGHT_RATIO)
	var padding := Vector2(LABEL_PADDING_X, LABEL_PADDING_Y) * editor_scale
	# Bottom-left corner of the box, up and right of the origin.
	var corner := camera.unproject_position(origin) * to_overlay + Vector2(12.0, -12.0) * editor_scale
	var box := Rect2(corner.x, corner.y - cap_height - padding.y * 2.0, text_width + padding.x * 2.0,
			cap_height + padding.y * 2.0)
	overlay.draw_rect(box, LABEL_BACKGROUND)
	overlay.draw_string(font, Vector2(box.position.x + padding.x, box.end.y - padding.y),
			text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


## Outline (and light fill) of the section of the node's bounding box by the
## plane Y = 0. Nothing is drawn if the box does not cross the plane.
func _draw_cut_outline(overlay: Control, camera: Camera3D, to_overlay: Vector2, editor_scale: float,
		node: Node3D) -> void:
	var section := cut_polygon(bounding_box_corners(node))
	if section.size() < 3:
		return
	# The fill needs the whole polygon in front of the camera.
	var fill := PackedVector2Array()
	for point in section:
		if camera.is_position_behind(point):
			fill.clear()
			break
		fill.append(camera.unproject_position(point) * to_overlay)
	if fill.size() >= 3:
		overlay.draw_colored_polygon(fill, CUT_FILL_COLOR)
	# The outline is clipped edge by edge, so it still shows up close.
	for i in section.size():
		var segment := clip_segment(camera, section[i], section[(i + 1) % section.size()])
		if segment.size() != 2:
			continue
		var a := camera.unproject_position(segment[0]) * to_overlay
		var b := camera.unproject_position(segment[1]) * to_overlay
		overlay.draw_line(a, b, OUTLINE_COLOR, 4.0 * editor_scale, true)
		overlay.draw_line(a, b, CUT_COLOR, 2.0 * editor_scale, true)


## The 8 world-space corners of the node's bounding box: its own AABB for a
## VisualInstance3D, else the AABBs of its visual descendants merged in the
## node's space (like a character scene with a mesh child). Empty if none.
static func bounding_box_corners(node: Node3D) -> PackedVector3Array:
	var to_node := node.global_transform.affine_inverse()
	var box := AABB()
	var found := false
	var instances: Array[Node] = [node]
	if not node is VisualInstance3D:
		instances = node.find_children("*", "VisualInstance3D", true, false)
	for i in mini(instances.size(), MAX_CUT_INSTANCES):
		var instance := instances[i] as VisualInstance3D
		if not instance.is_visible_in_tree():
			continue
		var local_box := instance.get_aabb()
		var to_box := to_node * instance.global_transform
		for c in 8:
			var corner := to_box * local_box.get_endpoint(c)
			if found:
				box = box.expand(corner)
			else:
				box = AABB(corner, Vector3.ZERO)
				found = true
	var corners := PackedVector3Array()
	if found:
		for c in 8:
			corners.append(node.global_transform * box.get_endpoint(c))
	return corners


## Section of a box (8 corners, AABB.get_endpoint order) by the plane Y = 0,
## as a convex polygon of points on the plane, in order. Empty if the box does
## not cross the plane.
static func cut_polygon(corners: PackedVector3Array) -> PackedVector3Array:
	if corners.size() != 8:
		return PackedVector3Array()
	var points := PackedVector2Array()
	# The 12 edges of the box: corners whose indices differ by one bit.
	for a in 8:
		for bit in [1, 2, 4]:
			var b: int = a | bit
			if b == a:
				continue
			var ya := corners[a].y
			var yb := corners[b].y
			if (ya < 0.0) == (yb < 0.0):
				continue
			var p := corners[a].lerp(corners[b], ya / (ya - yb))
			points.append(Vector2(p.x, p.z))
	if points.size() < 3:
		return PackedVector3Array()
	var hull := Geometry2D.convex_hull(points)
	var polygon := PackedVector3Array()
	# convex_hull() repeats the first point at the end.
	for i in hull.size() - 1:
		polygon.append(Vector3(hull[i].x, 0.0, hull[i].y))
	return polygon


## World units covered by one overlay pixel at the depth of `point`, or 0 if
## the point is behind the camera.
func _world_per_pixel(camera: Camera3D, point: Vector3, overlay_height: float) -> float:
	if overlay_height <= 0.0:
		return 0.0
	if camera.projection == Camera3D.PROJECTION_ORTHOGONAL:
		return camera.size / overlay_height
	var depth := -(camera.global_transform.affine_inverse() * point).z
	if depth <= camera.near:
		return 0.0
	return 2.0 * depth * tan(deg_to_rad(camera.fov) * 0.5) / overlay_height


## Returns the part of the segment [a, b] that is in front of the camera's near
## plane, as two world points, or an empty array if none of it is.
static func clip_segment(camera: Camera3D, a: Vector3, b: Vector3) -> PackedVector3Array:
	var to_camera := camera.global_transform.affine_inverse()
	var local_a := to_camera * a
	var local_b := to_camera * b
	var near := -camera.near * 1.01
	var a_in_front := local_a.z < near
	var b_in_front := local_b.z < near
	if not a_in_front and not b_in_front:
		return PackedVector3Array()
	if not a_in_front:
		local_a = local_a.lerp(local_b, (near - local_a.z) / (local_b.z - local_a.z))
	elif not b_in_front:
		local_b = local_b.lerp(local_a, (near - local_b.z) / (local_a.z - local_b.z))
	return PackedVector3Array([camera.global_transform * local_a, camera.global_transform * local_b])


## "Y = −0,42" style: two decimals, a real minus sign, and the decimal
## separator of the editor language.
static func format_height(y: float) -> String:
	if absf(y) < 0.005:
		y = 0.0
	var text := "%.2f" % y
	text = text.replace("-", "−")
	var language := TranslationServer.get_tool_locale().get_slice("_", 0)
	if language in COMMA_DECIMAL_LANGUAGES:
		text = text.replace(".", ",")
	return text


func _viewport_for_overlay(overlay: Control) -> SubViewport:
	# The overlay and the SubViewportContainer are siblings under the
	# Node3DEditorViewport control.
	for i in 4:
		var viewport := EditorInterface.get_editor_viewport_3d(i)
		if viewport and viewport.get_parent() and viewport.get_parent().get_parent() == overlay.get_parent():
			return viewport
	return null


func _selected_nodes() -> Array[Node3D]:
	var nodes: Array[Node3D] = []
	for node in EditorInterface.get_selection().get_selected_nodes():
		var node_3d := node as Node3D
		if node_3d and node_3d.is_inside_tree() and node_3d.is_visible_in_tree():
			nodes.append(node_3d)
			if nodes.size() >= MAX_MARKED_NODES:
				break
	return nodes

// Translucent plane at Y = 0, drawn only in the editor by Ground Level.
// The quad follows the camera on X/Z and fades out with distance,
// so it looks infinite without a hard edge.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 plane_color : source_color = vec4(0.3, 0.5, 0.8, 0.35);
uniform float min_fade_distance = 50.0;
uniform float max_fade_distance = 4000.0;

varying vec3 world_position;

void vertex() {
	// The instance transform is identity, so VERTEX is already in world space.
	VERTEX.xz += INV_VIEW_MATRIX[3].xz;
	world_position = VERTEX;
}

void fragment() {
	vec3 camera_position = INV_VIEW_MATRIX[3].xyz;
	// See farther when the camera is high above (or far below) the ground.
	float fade_distance = clamp(abs(camera_position.y) * 40.0, min_fade_distance, max_fade_distance);
	float distance_to_camera = length(world_position.xz - camera_position.xz);
	float fade = 1.0 - smoothstep(fade_distance * 0.5, fade_distance, distance_to_camera);
	ALBEDO = plane_color.rgb;
	ALPHA = plane_color.a * fade;
}

class_name Fx
extends RefCounted
## Shared visual effects (shaders). One Shader resource per effect is loaded once and shared; each
## node that needs the effect gets its own small ShaderMaterial (the material holds the node's own
## parameters, such as how white it is right now), so creating one is cheap and compiles nothing.

const FLASH_SHADER: Shader = preload("res://assets/shared/shaders/flash.gdshader")


## A material that whitens what it is applied to by its `amount` parameter, which Motion.pulse
## animates. `keep_black` leaves pure-black pixels (a shadow) alone.
static func flash_material(keep_black: bool = false) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = FLASH_SHADER
	material.set_shader_parameter("amount", 0.0)
	material.set_shader_parameter("keep_black", 1.0 if keep_black else 0.0)
	return material

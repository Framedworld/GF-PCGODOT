@tool
class_name LoomTextureImage
extends RefCounted

## Reads the pixels of a Texture2D for nodes that sample textures on the CPU.
##
## Texture2D.get_image() returns null for a NoiseTexture2D until its image has
## been generated on a worker thread, which is still the case when a scene's
## _ready runs. For a NoiseTexture2D the image is then built here from its
## noise, with the texture's own settings, so the pixels match what the
## texture produces.

## The image of `texture`, or null when it has none (see missing_reason()).
static func image_of(texture: Texture2D) -> Image:
	if texture == null:
		return null
	var image: Image = texture.get_image()
	if image != null and not image.is_empty():
		return image
	if texture is NoiseTexture2D:
		return noise_texture_image(texture)
	return null

## Builds the image a NoiseTexture2D generates (Godot's
## NoiseTexture2D::_generate_texture) synchronously: size, invert, in_3d_space,
## seamless and seamless_blend_skirt, normalize, color_ramp and as_normal_map
## with bump_strength, and mipmaps when generate_mipmaps is on. Null when the
## texture has no noise.
static func noise_texture_image(texture: NoiseTexture2D) -> Image:
	if texture == null or texture.noise == null:
		return null
	var image: Image
	if texture.seamless:
		image = texture.noise.get_seamless_image(texture.width, texture.height, texture.invert, texture.in_3d_space, texture.seamless_blend_skirt, texture.normalize)
	else:
		image = texture.noise.get_image(texture.width, texture.height, texture.invert, texture.in_3d_space, texture.normalize)
	if image == null:
		return null
	if texture.color_ramp != null:
		image = _modulate_with_gradient(image, texture.color_ramp)
	if texture.as_normal_map:
		image.bump_map_to_normal_map(texture.bump_strength)
	if texture.generate_mipmaps:
		image.generate_mipmaps()
	return image

## Why image_of(`texture`) returned null, for an error message.
static func missing_reason(texture: Texture2D) -> String:
	if texture == null:
		return "texture is not assigned"
	if texture is NoiseTexture2D:
		return "NoiseTexture2D has no noise assigned"
	var where := " '%s'" % texture.resource_path if texture.resource_path != "" else ""
	return "texture%s (%s) has no image data to read; use an imported image texture, an ImageTexture or a NoiseTexture2D" % [where, texture.get_class()]

# NoiseTexture2D::_modulate_with_gradient: each pixel's luminance picks the
# ramp colour.
static func _modulate_with_gradient(source: Image, gradient: Gradient) -> Image:
	var width := source.get_width()
	var height := source.get_height()
	var result := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	for y in height:
		for x in width:
			result.set_pixel(x, y, gradient.sample(source.get_pixel(x, y).get_luminance()))
	return result

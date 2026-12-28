@tool
class_name LoomIcons
extends RefCounted
## The graph editor's icons, all drawn here (16 x 16): the toolbar, the Details panel, the menus. They are
## DPITextures made at the editor's display scale, so they stay sharp at any scale and need no import step.

## SVG bodies (inside a 16 x 16 viewBox): #e0e0e0 is the icon colour, #81d8c3 PCGODOT's accent.
const _DRAWN := {
	# a spark over a few scattered points
	"Generate": "<path fill='#81d8c3' d='M11 .8l1.15 3.05L15.2 5l-3.05 1.15L11 9.2 9.85 6.15 6.8 5l3.05-1.15z'/><circle cx='3.2' cy='12.6' r='1.8' fill='#e0e0e0'/><circle cx='8.2' cy='13.2' r='1.3' fill='#e0e0e0'/><circle cx='4.2' cy='7.4' r='1.3' fill='#e0e0e0'/>",
	# two arrows round a point: generate again after every change
	"AutoGenerate": "<path fill='none' stroke='#e0e0e0' stroke-width='1.6' stroke-linecap='round' d='M13 8a5 5 0 0 1-8.4 3.6M3 8a5 5 0 0 1 8.4-3.6'/><path fill='#e0e0e0' d='M13.2 1.4v4.4H8.8zM2.8 14.6v-4.4h4.4z'/><circle cx='8' cy='8' r='1.6' fill='#e0e0e0'/>",
	# a list with a tick
	"Validate": "<path stroke='#e0e0e0' stroke-width='1.5' stroke-linecap='round' d='M2 3.4h12M2 7.4h5.4M2 11.4h3.6'/><path fill='none' stroke='#81d8c3' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round' d='M7.8 11.2l2.4 2.4 4.2-5.2'/>",
	# a table with a header row
	"InspectData": "<rect x='1.6' y='2.6' width='12.8' height='10.8' rx='1.4' fill='none' stroke='#e0e0e0' stroke-width='1.2'/><rect x='2' y='3' width='12' height='3' fill='#e0e0e0'/><path stroke='#e0e0e0' stroke-width='1' d='M6 6v7M10 6v7M2 9.5h12'/>",
	# two pins wired into a graph
	"GraphInputs": "<rect x='8.6' y='2.6' width='5.8' height='10.8' rx='1.4' fill='none' stroke='#e0e0e0' stroke-width='1.2'/><circle cx='3' cy='5.5' r='1.8' fill='#e0e0e0'/><circle cx='3' cy='10.5' r='1.8' fill='#e0e0e0'/><path stroke='#e0e0e0' stroke-width='1.2' d='M4.6 5.5h4M4.6 10.5h4'/>",
	# three nodes put in order
	"Arrange": "<rect x='1' y='2' width='5' height='4' rx='1' fill='#e0e0e0'/><rect x='10' y='2' width='5' height='4' rx='1' fill='#e0e0e0'/><rect x='10' y='10' width='5' height='4' rx='1' fill='#e0e0e0'/><path fill='none' stroke='#e0e0e0' stroke-width='1.2' d='M6 4h4M7.5 4c1.5 0 1 8 2.5 8'/>",
	"Grid": "<path fill='none' stroke='#e0e0e0' stroke-width='1.2' d='M1.5 5.5h13M1.5 10.5h13M5.5 1.5v13M10.5 1.5v13'/>",
	# the whole graph with the part in view
	# the toggle under a node's ports that shows or hides its unconnected inputs
	"ChevronDown": "<path fill='none' stroke='#bbb3ab' stroke-width='1.6' stroke-linecap='round' stroke-linejoin='round' d='M4.5 6.5 8 10l3.5-3.5'/>",
	"ChevronUp": "<path fill='none' stroke='#81d8c3' stroke-width='1.6' stroke-linecap='round' stroke-linejoin='round' d='M4.5 9.5 8 6l3.5 3.5'/>",
	# a folder
	"Open": "<path fill='none' stroke='#e0e0e0' stroke-width='1.3' stroke-linejoin='round' d='M1.8 12.6V3.6h4.1l1.5 1.8h6.8v7.2z'/><path stroke='#e0e0e0' stroke-width='1.3' d='M1.8 7.6h12.4'/>",
	# a disk
	"Save": "<path fill='none' stroke='#e0e0e0' stroke-width='1.3' stroke-linejoin='round' d='M2.4 2.4h8.8l2.4 2.4v8.8H2.4z'/><rect x='5' y='2.6' width='4.8' height='3' fill='#e0e0e0'/><rect x='4.6' y='9' width='6.8' height='4.4' fill='#e0e0e0'/>",
	# a target: find the graph's file in the FileSystem dock
	"Browse": "<circle cx='8' cy='8' r='3.6' fill='none' stroke='#e0e0e0' stroke-width='1.3'/><circle cx='8' cy='8' r='1.3' fill='#e0e0e0'/><path stroke='#e0e0e0' stroke-width='1.3' stroke-linecap='round' d='M8 1.6v2.2M8 12.2v2.2M1.6 8h2.2M12.2 8h2.2'/>",
	# an arrow round to its start: read the file again
	"Reload": "<path fill='none' stroke='#e0e0e0' stroke-width='1.6' stroke-linecap='round' d='M11.8 5.2A5 5 0 1 0 13 8.6'/><path fill='#e0e0e0' d='M14.6 2.2l-5 .7 3.6 3.9z'/>",
	# three sliders
	"Settings": "<path stroke='#e0e0e0' stroke-width='1.2' stroke-linecap='round' d='M2 4.4h12M2 8h12M2 11.6h12'/><circle cx='5.4' cy='4.4' r='1.8' fill='#e0e0e0'/><circle cx='10.6' cy='8' r='1.8' fill='#e0e0e0'/><circle cx='6.6' cy='11.6' r='1.8' fill='#e0e0e0'/>",
	# an arrow out of a window: give the graph editor its own window
	"Float": "<path fill='none' stroke='#e0e0e0' stroke-width='1.2' stroke-linejoin='round' stroke-linecap='round' d='M7 4.6H2.6v8.8h8.8V9'/><path fill='none' stroke='#e0e0e0' stroke-width='1.5' stroke-linecap='round' stroke-linejoin='round' d='M8.2 7.8l5.4-5.4M9.6 2.2h4.2v4.2'/>",
	# a check box, on and off
	"CheckOn": "<rect x='1.5' y='1.5' width='13' height='13' rx='3' fill='#81d8c3'/><path fill='none' stroke='#1e1c1a' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round' d='M4.6 8.3l2.4 2.4 4.5-5'/>",
	"CheckOff": "<rect x='2.1' y='2.1' width='11.8' height='11.8' rx='2.6' fill='#23211f' stroke='#6a635c' stroke-width='1.2'/>",
	# the chosen entry of a drop-down's list, and the others
	"RadioOn": "<circle cx='8' cy='8' r='2.6' fill='#81d8c3'/>",
	"RadioOff": "<circle cx='8' cy='8' r='2.6' fill='#ffffff' fill-opacity='0'/>",
	# the Details panel: a sidebar beside the canvas
	"Details": "<rect x='1.6' y='2.6' width='12.8' height='10.8' rx='1.4' fill='none' stroke='#e0e0e0' stroke-width='1.2'/><path fill='#e0e0e0' d='M9.4 3h4.2a.4.4 0 0 1 .4.4v9.2a.4.4 0 0 1-.4.4H9.4z'/>",
	# the arrow of a section in the Details panel, open and shut
	"SectionOpen": "<path fill='#cfc8c0' d='M3.6 5.6h8.8L8 11z'/>",
	"SectionShut": "<path fill='#cfc8c0' d='M5.6 3.6v8.8L11 8z'/>",
	# puts a setting back to its default
	"Reset": "<path fill='none' stroke='#ffcc40' stroke-width='1.6' stroke-linecap='round' d='M4.2 5.2A5 5 0 1 1 3 8.6'/><path fill='#ffcc40' d='M1.4 2.2l5 .7-3.6 3.9z'/>",
	"Add": "<path fill='none' stroke='#e0e0e0' stroke-width='1.6' stroke-linecap='round' d='M8 3v10M3 8h10'/>",
	"Remove": "<path fill='none' stroke='#e0e0e0' stroke-width='1.6' stroke-linecap='round' d='M4.2 4.2l7.6 7.6M11.8 4.2l-7.6 7.6'/>",
	# a magnifying glass
	"Search": "<circle cx='6.8' cy='6.8' r='4' fill='none' stroke='#bbb3ab' stroke-width='1.5'/><path stroke='#bbb3ab' stroke-width='1.7' stroke-linecap='round' d='M10 10l3.6 3.6'/>",
	"Minimap": "<rect x='1.6' y='2.6' width='12.8' height='10.8' rx='1.4' fill='none' stroke='#e0e0e0' stroke-width='1.2'/><rect x='8' y='8' width='5' height='4' rx='.6' fill='#e0e0e0'/><circle cx='4.5' cy='5.8' r='1' fill='#e0e0e0'/><circle cx='7.5' cy='5' r='1' fill='#e0e0e0'/>",
}

static var _cache := {}


## The icon for `name` (a key of _DRAWN). Null for an unknown name.
static func get_icon(name: String) -> Texture2D:
	if not _DRAWN.has(name):
		return null
	var scale := _scale()
	var key := "%s@%s" % [name, scale]
	if not _cache.has(key):
		var texture := DPITexture.new()
		texture.base_scale = scale
		texture.set_source("<svg xmlns='http://www.w3.org/2000/svg' width='16' height='16' viewBox='0 0 16 16'>%s</svg>" % _DRAWN[name])
		_cache[key] = texture
	return _cache[key]


static func drawn_names() -> Array:
	return _DRAWN.keys()


static func _scale() -> float:
	return LoomStyle.ui_scale()

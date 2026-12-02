class_name TossCoin
extends Control
## The coin the coin toss throws (CoinTossOverlay): a thick gold sixteen-sided coin, drawn as if seen from a little
## above, that turns over about its horizontal axis. Its two faces are the two players' coin faces: `faces` takes the
## players' animal icons and shows the gold coin face made for each (PlayerInfo.coin_face); a player without one (a
## coloured disc) gets a plain gold face with their icon on it. `turn`
## says how far it has turned, and the face, the rim and the edge are all drawn from that, so a tween on `turn` is
## the whole spin. It is drawn around the middle of its rect, which is the coin's size; the edge and a tilted coin
## reach a little past the rect's top and bottom.
##
##     coin.faces = [icon_a, icon_b]
##     coin.turn = TossCoin.rest_turn(1)       # lying on the floor, icon_b up

## How thick the coin is, as a share of its width.
const THICKNESS := 0.138
const SIDES := 16
## How steeply the floor is seen: a coin lying on it shows its face this far turned away (0 would be face-on).
const REST_TILT := 66.0
## The rings of a face, as shares of its size: the light outer band, then a dark groove, then the face itself.
const GROOVE := 0.925
const INNER := 0.875
## How much of the coin's width an icon fills on a plain face.
const ICON := 0.7
## The coin face art is a square picture whose coin, flat side to flat side, fills this share of it.
const ART_COIN := 752.0 / 800.0
## The plain face's colours: those of the coin face art.
const FACE_COLOR := Color8(255, 188, 65)
const BAND_COLOR := Color8(255, 197, 69)
const BAND_LIGHT := Color8(255, 205, 80)
const GROOVE_COLOR := Color8(182, 124, 21)

## The two players' icons (textures, either may be null); each side shows that player's coin face.
var faces: Array = []:
	set(value):
		faces = value
		_art = []
		for icon in faces:
			_art.append(PlayerInfo.coin_face(icon))
		queue_redraw()
var _art: Array = []
## How far the coin has turned, in degrees. 0 shows face 0 square on, 180 face 1, 90 and 270 the edge. Turning
## down (the way it spins in the air) tips the top of the face away from the viewer.
var turn: float = 0.0:
	set(value):
		turn = value
		queue_redraw()
## How brightly the edge is lit: 0 on the floor, 1 high in the air (the floor shades it; the faces stay as they are).
var edge_light: float = 0.0:
	set(value):
		edge_light = value
		queue_redraw()


## The `turn` at which the coin lies on the floor with face `face` (0 or 1) up.
static func rest_turn(face: int) -> float:
	return -REST_TILT + 180.0 * face


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The face art is drawn far smaller than it is made; mipmaps keep it smooth.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


## The face turned towards the viewer: 0 or 1.
func shown_face() -> int:
	return 0 if cos(deg_to_rad(turn)) >= 0.0 else 1


## The coin face art on the side turned towards the viewer (null: a plain face with the icon).
func shown_art() -> Texture2D:
	var index := shown_face()
	return _art[index] if index < _art.size() else null


## The icon of the player whose side is turned towards the viewer.
func shown_texture() -> Texture2D:
	var index := shown_face()
	return faces[index] if index < faces.size() else null


func _draw() -> void:
	var middle := size / 2.0
	var angle := deg_to_rad(turn)
	var tilt := cos(angle)
	var lean := sin(angle)
	var apothem := size.x / 2.0
	var corner := apothem / cos(PI / SIDES)
	var half_thick := size.x * THICKNESS / 2.0
	var shown := shown_face()
	var face_z := half_thick if shown == 0 else -half_thick
	# The edge first: every side facet that faces the viewer, lit by how high the coin is and a little from the right.
	var light := 150.0 + 30.0 * sqrt(clampf(edge_light, 0.0, 1.0)) + 40.0 * minf(edge_light, 0.0)
	for k in SIDES:
		var normal_angle := TAU * (k + 1) / SIDES
		if sin(normal_angle) * lean <= 0.001:
			continue   # turned away
		var a := _corner(k, corner)
		var b := _corner(k + 1, corner)
		var quad := PackedVector2Array([
			_project(a, half_thick, angle, middle), _project(b, half_thick, angle, middle),
			_project(b, -half_thick, angle, middle), _project(a, -half_thick, angle, middle)])
		var red := clampf((light + 9.0 * cos(normal_angle)) * 1.08, 0.0, 255.0) / 255.0
		var shade := Color(red, red * 0.66, red * 0.1)
		draw_colored_polygon(quad, shade)
		_smooth(quad, shade)
	# Then the face (nothing when the coin is edge-on): the player's coin face art, squashed as the coin tilts...
	if absf(tilt) < 0.03:
		return
	var art := shown_art()
	if art != null:
		var centre := _project(Vector2.ZERO, face_z, angle, middle)
		var drawn := Vector2.ONE * size.x / ART_COIN
		draw_set_transform(centre, 0.0, Vector2(1.0, absf(tilt)))
		draw_texture_rect(art, Rect2(-drawn / 2.0, drawn), false)
		draw_set_transform(Vector2.ZERO)
		return
	# ...or, without art, a plain face (outer band, groove, face) with the icon on it.
	var rings := [[1.0, BAND_COLOR], [GROOVE, GROOVE_COLOR], [INNER, FACE_COLOR]]
	for ring in rings:
		var outline := PackedVector2Array()
		for k in SIDES:
			outline.append(_project(_corner(k, corner * ring[0]), face_z, angle, middle))
		draw_colored_polygon(outline, ring[1])
		_smooth(outline, BAND_LIGHT if ring[0] == 1.0 else ring[1])
	var picture := shown_texture()
	if picture != null and absf(tilt) > 0.04:
		var centre := _project(Vector2.ZERO, face_z, angle, middle)
		var box := size.x * ICON
		var picture_size := picture.get_size()
		var fit := box / maxf(picture_size.x, picture_size.y)
		var drawn := picture_size * fit
		draw_set_transform(centre, 0.0, Vector2(1.0, absf(tilt)))
		draw_texture_rect(picture, Rect2(-drawn / 2.0, drawn), false)
		draw_set_transform(Vector2.ZERO)


## Corner `k` of the face (flat at the top, bottom and sides), `radius` from the middle, on the coin's own plane.
func _corner(k: int, radius: float) -> Vector2:
	var at := TAU * (k + 0.5) / SIDES
	return Vector2(cos(at), sin(at)) * radius


## Where the point `flat` (on the coin's plane, y up) at height `z` across the coin lands on screen once the coin has
## turned `angle` about its horizontal axis.
func _project(flat: Vector2, z: float, angle: float, middle: Vector2) -> Vector2:
	var up := flat.y * cos(angle) - z * sin(angle)
	return middle + Vector2(flat.x, -up)


## Polygons are drawn without anti-aliasing; a thin smoothed outline in the same colour softens their edges.
func _smooth(points: PackedVector2Array, color: Color) -> void:
	var closed := points.duplicate()
	closed.append(points[0])
	draw_polyline(closed, color, 1.0, true)

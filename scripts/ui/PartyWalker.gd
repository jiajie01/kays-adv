class_name PartyWalker
extends Control

## V4-24: single-leader town walker. Reuses the exact PixelUnitSprite contract
## (64x64 frames, foot anchor (32,54), contact shadow, nearest sampling) with
## the battle ROW_RUN animation. The control origin IS the foot contact point,
## so callers position the walker by its feet.

signal arrived

const WALK_SPEED: float = 260.0
const STAGE_SIZE: Vector2 = Vector2(64.0, 64.0)
## PixelUnitSprite draws its stage relative to the foot anchor inside the 64x64
## stage; offset the stage so the control origin sits exactly on the feet.
const STAGE_FOOT_OFFSET: Vector2 = Vector2(-32.0, -54.0)

var speed_scale: float = 1.0
var is_walking: bool = false

var _sprite: PixelUnitSprite
var _path: PackedVector2Array = PackedVector2Array()
var _unit_id: StringName = &""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# V4-53: the walker keeps the shared pixel-art sampling contract — the leader
	# stage and its shadow both resolve with Nearest-Neighbour, whatever filter
	# the town map happens to set on its own layers.
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	z_index = 20
	size = STAGE_SIZE
	_sprite = PixelUnitSprite.new()
	_sprite.name = "LeaderSprite"
	_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sprite.custom_minimum_size = STAGE_SIZE
	_sprite.size = STAGE_SIZE
	_sprite.position = STAGE_FOOT_OFFSET
	_sprite.set_foot_anchor(Vector2(32.0, 54.0))
	add_child(_sprite)


## Bind the walking leader to the current roster head (id + job for job sheets).
func refresh_leader(roster: Array) -> void:
	if roster.is_empty():
		return
	var hero: Dictionary = roster[0]
	var uid := StringName(str(hero.get("id", "")))
	var job := StringName(str(hero.get("job_id", "")))
	if uid == &"" or (uid == _unit_id and _sprite != null and _sprite.has_unit_sprite()):
		return
	_unit_id = uid
	if _sprite == null:
		await ready
	_sprite.set_unit(uid, true, job)
	_sprite.play_state(&"idle", true)


## Start walking along absolute (TownMap-local) foot positions. Empty path -> idle.
func walk_path(points: PackedVector2Array) -> void:
	if _sprite == null and not is_inside_tree():
		await ready
	_path = PackedVector2Array(points)
	if _path.is_empty():
		_stop_walking()
		return
	is_walking = true
	_face(_path[0])
	_sprite.play_state(&"run", true)


func stop() -> void:
	_path = PackedVector2Array()
	_stop_walking()


## Remaining waypoints of the active route (test/diagnostic hook).
func current_path() -> PackedVector2Array:
	return _path.duplicate()


func _stop_walking() -> void:
	if is_walking:
		is_walking = false
		if _sprite != null:
			_sprite.play_state(&"idle", true)


func _process(delta: float) -> void:
	if not is_walking or _path.is_empty():
		return
	var step: float = WALK_SPEED * maxf(0.01, speed_scale) * delta
	var target := _path[0]
	var to_target := target - position
	var dist := to_target.length()
	if dist <= step:
		position = target
		_path.remove_at(0)
		if _path.is_empty():
			_stop_walking()
			arrived.emit()
			return
		_face(_path[0])
	else:
		position += to_target / dist * step
		_face(target)


## V4-53: the control origin is the leader's foot contact point; this reports it
## in local coordinates so callers/tests can assert the anchor contract.
func foot_anchor_local() -> Vector2:
	return Vector2.ZERO


## V4-53: shadow ground point in walker-local coordinates. The walker origin sits
## on the feet, so the shadow lands one SHADOW_GROUND_OFFSET above it (the same
## rule PixelUnitSprite applies at any pixel scale).
func shadow_ground_point() -> Vector2:
	if _sprite == null or not is_instance_valid(_sprite):
		return Vector2.ZERO
	return _sprite.position + _sprite.get_shadow_ground_point()


func _face(target: Vector2) -> void:
	if _sprite == null:
		return
	# The hero sheets face right by default; flip when moving left.
	_sprite.set_flip(target.x < position.x - 0.5)

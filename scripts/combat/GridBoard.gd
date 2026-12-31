class_name GridBoard
extends RefCounted

enum TerrainType {
	NORMAL,
	WALL,
	COVER,
	HAZARD_FIRE,
	HAZARD_SPIKE,
}

var width: int = 7
var height: int = 3

var _terrain: Dictionary = {}
var _occupants: Dictionary = {}

func _init(p_width: int = 7, p_height: int = 3) -> void:
	width = maxi(1, p_width)
	height = maxi(1, p_height)
	clear_board()

func clear_board() -> void:
	_terrain.clear()
	_occupants.clear()
	for y in range(height):
		for x in range(width):
			_terrain[Vector2i(x, y)] = TerrainType.NORMAL

func is_in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < width and cell.y >= 0 and cell.y < height

func set_terrain(cell: Vector2i, t: TerrainType) -> void:
	if is_in_bounds(cell):
		_terrain[cell] = t

func get_terrain(cell: Vector2i) -> TerrainType:
	if not is_in_bounds(cell):
		return TerrainType.WALL
	return _terrain.get(cell, TerrainType.NORMAL)

func place_unit(unit_id: StringName, cell: Vector2i) -> bool:
	if not is_in_bounds(cell) or get_terrain(cell) == TerrainType.WALL:
		return false
	if _occupants.has(cell) and _occupants[cell] != unit_id:
		return false
	remove_unit(unit_id)
	_occupants[cell] = unit_id
	return true

func remove_unit(unit_id: StringName) -> void:
	var to_erase: Array[Vector2i] = []
	for cell in _occupants:
		if _occupants[cell] == unit_id:
			to_erase.append(cell)
	for cell in to_erase:
		_occupants.erase(cell)

func get_unit_cell(unit_id: StringName) -> Vector2i:
	for cell in _occupants:
		if _occupants[cell] == unit_id:
			return cell
	return Vector2i(-1, -1)

func get_unit_at(cell: Vector2i) -> StringName:
	return _occupants.get(cell, &"")

## O-04: `facing` orients line/cone shapes when the target cell equals the origin
## (self-centered casts); otherwise the target direction defines the aim.
func get_aoe_cells(origin: Vector2i, target: Vector2i, shape: StringName, radius: int = 1, facing: Vector2i = Vector2i.RIGHT) -> Array[Dictionary]:
	var results: Dictionary = {}
	if not is_in_bounds(target):
		return []

	var dir := target - origin
	var step := Vector2i(signi(dir.x), signi(dir.y))
	if step == Vector2i.ZERO:
		step = Vector2i(signi(facing.x), signi(facing.y))
	if step == Vector2i.ZERO:
		step = Vector2i.RIGHT

	match shape:
		&"single":
			_add_weight(results, target, 1.0)
		&"line":
			var length := maxi(1, radius)
			for i in range(length):
				var c: Vector2i = target + step * int(i)
				if is_in_bounds(c) and get_terrain(c) != TerrainType.WALL:
					_add_weight(results, c, 1.0 if i == 0 else 0.65)
		&"cross":
			_add_weight(results, target, 1.0)
			var dirs: Array[Vector2i] = [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
			for d in dirs:
				for r in range(1, radius + 1):
					var c: Vector2i = target + d * int(r)
					if is_in_bounds(c):
						_add_weight(results, c, 0.65)
		&"diamond":
			for y in range(maxi(0, target.y - radius), mini(height, target.y + radius + 1)):
				for x in range(maxi(0, target.x - radius), mini(width, target.x + radius + 1)):
					var c := Vector2i(x, y)
					var dist := absi(x - target.x) + absi(y - target.y)
					if dist <= radius:
						_add_weight(results, c, 1.0 if dist == 0 else 0.65)
		&"cone":
			var perp := Vector2i(-step.y, step.x)
			for dist in range(0, maxi(1, radius)):
				var center: Vector2i = target + step * int(dist)
				if not is_in_bounds(center):
					continue
				_add_weight(results, center, 1.0 if dist == 0 else 0.65)
				for side in range(-int(dist), int(dist) + 1):
					var c: Vector2i = center + perp * int(side)
					if is_in_bounds(c):
						_add_weight(results, c, 0.65)
		_:
			_add_weight(results, target, 1.0)

	var out: Array[Dictionary] = []
	for c in results:
		out.append({"cell": c, "weight": results[c]})
	return out

func apply_displacement(unit_id: StringName, step_dir: Vector2i, distance: int, mode: StringName = &"push", swap_target_id: StringName = &"") -> Dictionary:
	var start_cell := get_unit_cell(unit_id)
	var report := {
		"unit_id": unit_id,
		"start_cell": start_cell,
		"final_cell": start_cell,
		"moved_tiles": 0,
		"hit_wall": false,
		"collided_with": &"",
		"triggered_hazards": [] as Array[StringName],
	}
	if start_cell == Vector2i(-1, -1):
		return report

	if mode == &"swap" and swap_target_id != &"":
		var other_cell := get_unit_cell(swap_target_id)
		if other_cell != Vector2i(-1, -1):
			_occupants[start_cell] = swap_target_id
			_occupants[other_cell] = unit_id
			report["final_cell"] = other_cell
			report["moved_tiles"] = absi(other_cell.x - start_cell.x) + absi(other_cell.y - start_cell.y)
			_append_hazard_if_any(report["triggered_hazards"], get_terrain(other_cell))
			return report

	var dir := Vector2i(signi(step_dir.x), signi(step_dir.y))
	if mode == &"pull":
		dir = -dir
	if dir == Vector2i.ZERO or distance <= 0:
		return report

	var current := start_cell
	for _i in range(distance):
		var next_cell := current + dir
		if not is_in_bounds(next_cell) or get_terrain(next_cell) == TerrainType.WALL:
			report["hit_wall"] = true
			break
		var blocker := get_unit_at(next_cell)
		if blocker != &"" and blocker != unit_id:
			report["collided_with"] = blocker
			break

		_occupants.erase(current)
		_occupants[next_cell] = unit_id
		current = next_cell
		report["moved_tiles"] += 1
		_append_hazard_if_any(report["triggered_hazards"], get_terrain(current))

	report["final_cell"] = current
	return report

func _add_weight(dict: Dictionary, cell: Vector2i, weight: float) -> void:
	if not dict.has(cell) or weight > dict[cell]:
		dict[cell] = weight

func _append_hazard_if_any(list: Array[StringName], t: TerrainType) -> void:
	if t == TerrainType.HAZARD_FIRE:
		list.append(&"fire")
	elif t == TerrainType.HAZARD_SPIKE:
		list.append(&"spike")

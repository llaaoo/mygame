class_name SurfaceScheduler
extends Node
## SurfaceScheduler — 表面状态倒计时 → 过期/自然迁移
##
## 每个活跃表面 cell 有 remaining 倒计时，到期后自动迁移到默认状态

const MAX_SURFACE_CELLS := 256

## _active_surfaces: Dictionary[Vector2i, Dictionary]
##   {"state": "burning", "remaining": 5.0, "source": "oil_barrel_03"}
var _active_surfaces: Dictionary = {}
var _versions: Dictionary = {}
var _serial := 0

func clear() -> void:
	_active_surfaces.clear()
	_versions.clear()

func active_count() -> int:
	return _active_surfaces.size()


func tick(delta: float) -> void:
	for cell: Vector2i in _active_surfaces.keys():
		var remaining_delta := delta
		while _active_surfaces.has(cell):
			var life := maxf(0.0, float(_active_surfaces[cell].remaining))
			if life > remaining_delta + 0.000001:
				_active_surfaces[cell].remaining = life - remaining_delta
				break
			remaining_delta = maxf(0, remaining_delta - life)
			_expire_cell(cell)
			if remaining_delta <= 0.000001:
				break


func set_surface(cell: Vector2i, state: String, duration: float, source: String = "") -> bool:
	if state == "dry" or duration <= 0:
		return not take_surface(cell).is_empty()
	if not _active_surfaces.has(cell) and _active_surfaces.size() >= MAX_SURFACE_CELLS:
		return false
	if not _active_surfaces.has(cell) or _active_surfaces[cell].state != state:
		_serial += 1
		_versions[cell] = _serial
	_active_surfaces[cell] = {
		"state": state,
		"remaining": duration,
		"source": source
	}
	return true

func state_at(cell: Vector2i) -> String:
	return _active_surfaces[cell].state if _active_surfaces.has(cell) else "dry"

## Forecast only natural transitions. A spray, removal or new source invalidates
## this projection at the next query and is always rechecked at execution.
func state_after(cell: Vector2i, delay: float) -> String:
	if not _active_surfaces.has(cell): return "dry"
	var state := state_at(cell)
	var remaining := float(_active_surfaces[cell].remaining)
	while delay + 0.000001 >= remaining:
		var definition := SurfaceCatalog.definition(state)
		if not definition or definition.expiry_state.is_empty() or definition.expiry_duration <= 0:
			return "dry"
		delay = maxf(0, delay - remaining)
		state = definition.expiry_state
		remaining = definition.expiry_duration
	return state

func available_cells_after(delay: float) -> int:
	var slots := MAX_SURFACE_CELLS - active_count()
	for cell: Vector2i in _active_surfaces:
		if state_after(cell, delay) == "dry": slots += 1
	return slots


func get_surface(cell: Vector2i) -> Dictionary:
	return _active_surfaces.get(cell, {"state": "dry", "remaining": 0.0}).duplicate()


func get_cells_in_radius(pos: Vector2, radius: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var cell_radius := ceili(radius / 64.0) + 1
	var center := Vector2i(floori(pos.x / 64), floori(pos.y / 64))

	for dx in range(-cell_radius, cell_radius + 1):
		for dy in range(-cell_radius, cell_radius + 1):
			var cell := Vector2i(center.x + dx, center.y + dy)
			if _active_surfaces.has(cell):
				result.append(cell)

	return result


func _expire_cell(cell: Vector2i) -> void:
	var surf: Dictionary = _active_surfaces[cell]
	var state: String = surf.get("state", "")

	var definition := SurfaceCatalog.definition(state)
	if definition and not definition.expiry_state.is_empty():
		set_surface(cell, definition.expiry_state, definition.expiry_duration, "expiry")
	else:
		take_surface(cell)


func _to_string() -> String:
	return "SurfaceScheduler(active=%d)" % _active_surfaces.size()

func active_cells() -> Array:
	return _active_surfaces.keys()

func revision(cell: Vector2i) -> int:
	return int(_versions.get(cell, -1))

func take_surface(cell: Vector2i) -> Dictionary:
	var previous: Dictionary = _active_surfaces.get(cell, {}).duplicate()
	_active_surfaces.erase(cell)
	_versions.erase(cell)
	return previous

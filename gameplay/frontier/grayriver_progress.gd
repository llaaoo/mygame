extends ExplorationProgress
## Resolve old positions against the authored walls before the session mounts
## actors or ground containers. This runs on a private copy, including F9 reload.
func deserialize_save_data(data: Dictionary) -> void:
	super.deserialize_save_data(data)
	if not condition_query or data.is_empty(): return
	for id in ["river_watch","river_watch_vault","river_prison"]:
		var region:=condition_query.regions.get(id) as ExplorationRegionData
		if not region: continue
		var layout:=region.make_layout()
		region.reserve_interaction_space(layout)
		var actors: Dictionary=foundation.get("actors",{})
		for spec in region.encounters:
			var actor: Dictionary=actors.get("river.enemy."+str(spec.get_meta("persistent_id","")),{})
			if actor.get("region","")!=id or actor.get("dead",false): continue
			# Only displaced guards resume at their post. Their gear and health survive.
			if _inside_wall(actor,layout,16):
				actor.position=[spec.pos.x,spec.pos.y]
		for record in loot_records.values():
			if record.region==id: _uncover(record,layout)
		var containers: Dictionary=foundation.get("inventory",{}).get("containers",{})
		for key: String in containers:
			var record: Dictionary=containers[key]
			if record.region!=id: continue
			if key.begins_with("ground.") or (record.kind=="pack" and not record.attached):
				_uncover(record,layout)

func _inside_wall(record: Dictionary,layout: RunRoomLayout,radius: float) -> bool:
	if record.get("position",[]).size()!=2: return false
	var p:=GrayriverDefinition.vector(record.position)
	return layout.contains_offset(p,radius+24) and not layout.is_walkable(p,radius)

func _uncover(record: Dictionary,layout: RunRoomLayout) -> void:
	if not _inside_wall(record,layout,0): return
	var point:=GrayriverDefinition.vector(record.position)
	var nearest:=Vector2.INF
	for wall in layout.obstacles:
		var rect:=Rect2(wall.position-wall.size*.5,wall.size)
		if not rect.has_point(point): continue
		rect=rect.grow(25)
		for edge: Vector2 in [rect.position,rect.end]:
			for side: Vector2 in [Vector2(edge.x,point.y),Vector2(point.x,edge.y)]:
				if layout.is_walkable(side) and side.distance_squared_to(point)<nearest.distance_squared_to(point):
					nearest=side
	if nearest.is_finite(): record.position=[nearest.x,nearest.y]

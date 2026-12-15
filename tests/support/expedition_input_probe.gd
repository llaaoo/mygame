extends "res://tests/support/input_scene_probe.gd"
## Shared real-input travel helpers. No position writes or inventory grants.
var route_length:=0.0

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func move_axis(code: Key,limit: float) -> bool:
	var horizontal:=code in [KEY_A,KEY_D]
	var direction:=1 if code in [KEY_D,KEY_S] else -1
	var initial:=game.player.position
	var event:=InputEventKey.new()
	event.keycode=code
	event.physical_keycode=code
	event.pressed=true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	var reached:=false
	for i in 660:
		await physics_frame
		var coordinate:=game.player.position.x if horizontal else game.player.position.y
		if (coordinate-limit)*direction>=0:
			reached=true
			break
		if game.player.health_component.is_dead:break
	await key(code,false)
	route_length+=initial.distance_to(game.player.position)
	check(reached,"Blocked walk from %s toward %s stopped at %s"%[initial,limit,game.player.position])
	return reached

func examine(id: String) -> void:
	await tap(KEY_F)
	check(game.progress.claims.has(id),"Could not read "+id+" at "+str(game.player.position))
	await click("记入日志，继续探索")

func repair(id: String,seconds:=6.0) -> void:
	await tap(KEY_F)
	await tap(KEY_F)
	check(game.player.field_work.is_busy(),"Could not begin "+id+" at "+str(game.player.position))
	if not game.player.field_work.is_busy():return
	await create_timer(seconds+.4).timeout
	check(game.progress.claims.has(id),"Did not finish "+id)

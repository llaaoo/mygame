extends "res://tests/support/pump_input_probe.gd"
## Independent fresh save staged at the west stairs. Only use the well's reserve.
func run() -> void:
	await begin(WELL)
	await chamber(false)
	if failures.is_empty(): await ladder()
	if failures.is_empty(): await reenter(false)
	if failures.is_empty():
		var box:=station(CACHE) as SpellWorldObject
		check(box!=null and box.completed and count("coin")==12,"Cache restored itself")
		await move_axis(KEY_D,3239)
		await move_axis(KEY_S,1656)
		await travel_to(WELL)
		if failures.is_empty():
			check(shaft() and game.player.position.distance_to(Vector2(1310,805))<40,"Reverse passage lost landing")
			await capture("reverse")
	await finish()

func ladder() -> void:
	var before:=route_length
	await move_axis(KEY_S,686)
	await move_axis(KEY_D,1317)
	await capture("ladder")
	await travel_to("camp")
	if not failures.is_empty():return
	check(shaft() and not station("demo.restored_water") and not station("demo.restored_cook"),"Dry yard still has stove")
	await move_axis(KEY_W,1390)
	await move_axis(KEY_A,2990)
	print("PUMP contain gate to box=",route_length-before)
	await capture("cache")
	await repair(CACHE,3.0)
	check(count("coin")==12 and count("metal_scrap")==4 and count("guard_tonic")==2,"Short maintenance reserve")
	print("PUMP contain coin=",count("coin")," metal=",count("metal_scrap")," tonic=",count("guard_tonic")," hurt=",hurt," alarms=",alarms)

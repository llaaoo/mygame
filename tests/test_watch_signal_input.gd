extends "res://tests/support/input_scene_probe.gd"
## Controlled staging at the west gate. Walk the authored routes on normal AI.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const Art:=preload("res://gameplay/frontier/watch_scenery.gd")
const COURT:="river_watch"
const LOWER:="river_watch_vault"
const WEST:="river.enemy.river_watch.1"
const GUARD:="river.enemy.river_watch.2"
const EAST:="river.enemy.river_watch.3"
var fixture:=Fixture.new(self)
var hurt:=0
var previous:=100
var alarms: Array[String]=[]
var route_length:=0.0

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func start(persist: bool) -> void:
	game=await fixture.boot(persist)
	await fixture.travel(COURT)
	GameRuntime.instance.set_process(true)
	for enemy in game.active_enemies: enemy.process_mode=Node.PROCESS_MODE_INHERIT
	game.player.get_node("Camera2D").reset_smoothing()
	previous=game.player.health_component.hp
	hurt=0
	route_length=0
	alarms.clear()
	game.player.health_component.health_changed.connect(func(hp: int,_maximum: int):
		hurt+=maxi(0,previous-hp)
		previous=hp)
	game.session.facts.committed.connect(func(fact: Dictionary):
		if fact.kind=="territory_alarm": alarms.append(fact.source))
	await frames()
	check(game.active_enemies.size()==4 and game.active_enemies.all(func(e):return e.can_process()),"Missing live court roster")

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

func stage() -> String:
	return (game.region_root.get_node("WatchScenery") as Art).signal_stage()

func examine(id: String) -> void:
	await tap(KEY_F)
	check(game.progress.claims.has(id),"Could not read "+id+" at "+str(game.player.position))
	await click("记入日志，继续探索")

func repair(id: String) -> void:
	await tap(KEY_F)
	await tap(KEY_F)
	check(game.player.field_work.is_busy(),"Could not begin "+id+" at "+str(game.player.position))
	if not game.player.field_work.is_busy():return
	await create_timer(6.4).timeout
	check(game.progress.claims.has(id),"Did not finish "+id)

func run() -> void:
	root.size=Vector2i(1152,648)
	await north()
	await southern_route()
	if failures.is_empty(): print("PASS watch: real movement with live AI, local alert, free retreat, manual work, stairs, exterior beacon and save")
	quit(0 if failures.is_empty() else 1)

func north() -> void:
	await start(false)
	var store:=game.session.inventory
	var arrows:=store.count(WEST,"arrow")
	var guard:=game.session.actor_for_id(GUARD) as Enemy
	var east:=game.session.actor_for_id(EAST) as Enemy
	check(game.session.encounters.cover_position(guard.actor_context,game.player).is_finite(),"East front line has no archer to cover")
	await capture("fork")
	await move_axis(KEY_W,-658)
	await move_axis(KEY_D,-582)
	await capture("north")
	await create_timer(2.8).timeout
	check(alarms==[WEST] and store.count(WEST,"arrow")<arrows,"Northern line failed to spend arrows locally: "+str(alarms))
	check(guard.actor_context.awareness.phase=="quiet" and east.actor_context.awareness.phase=="quiet","Alarm spread across walls to separate post")
	print("WATCH north contact distance=",route_length," hurt=",hurt," arrows spent=",arrows-store.count(WEST,"arrow"))
	await move_axis(KEY_A,-1330)
	await move_axis(KEY_S,-12)
	await tap(KEY_F)
	await frames(10)
	check(game.region_id=="camp" and not game.progress.claims.has(Art.GATE) and stage()=="cold","Free retreat failed or projected a false light")
	print("WATCH north retreat distance=",route_length," hurt=",hurt)
	await capture("cold")
	await fixture.close()

func southern_route() -> void:
	await start(true)
	var store:=game.session.inventory
	await move_axis(KEY_W,-282)
	await examine("demo.watch.entry")
	await move_axis(KEY_S,263)
	await examine("demo.watch.supply")
	await move_axis(KEY_S,307)
	await move_axis(KEY_D,309)
	await capture("south")
	await move_axis(KEY_D,1110)
	await move_axis(KEY_W,-713)
	await capture("gate")
	var east:=game.session.actor_for_id(EAST) as Enemy
	check(not east.can_see(game.player) and east.position.distance_to(game.player.position)<440,"East wall failed to break a real line of sight")
	check(alarms.is_empty() and hurt==0 and store.count(WEST,"arrow")==8 and store.count(EAST,"arrow")==8,"Marked approach triggered pursuit")
	print("WATCH south gate distance including entry note and supply=",route_length," hurt=",hurt," alarms=",alarms)
	await repair(Art.GATE)
	check(store.count("player","cloth")==1 and store.count("player","metal_scrap")==1,"Gate costs wrong")
	await capture("open")
	await move_axis(KEY_D,1317)
	await move_axis(KEY_S,-616)
	await tap(KEY_F)
	await frames(12)
	check(game.region_id==LOWER and game.active_enemies.size()==3,"Stairs failed without full clear")
	if game.region_id!=LOWER:await fixture.close();return
	await move_axis(KEY_W,-283)
	await examine("demo.watch.warning")
	await move_axis(KEY_S,550)
	await move_axis(KEY_D,-1136)
	await examine("demo.watch.resin")
	await move_axis(KEY_S,832)
	await move_axis(KEY_D,88)
	await move_axis(KEY_W,748)
	await capture("relay")
	check(not game.progress_service.solve_puzzle(game.catalog.fact(Art.SIGNAL).definition,"signal_work") and store.count("player","sap")==1 and store.count("player","charcoal")==2,"Unconnected signal took resources")
	check(stage()=="cold" and not game.current_data.exits[1].claims_satisfied(game.progress),"Ladder opened before signal")
	await repair(Art.RELAY)
	await capture("wire")
	check(stage()=="connected" and not game.current_data.exits[1].claims_satisfied(game.progress),"Relay failed or lit tower early")
	await move_axis(KEY_D,1237)
	await move_axis(KEY_W,364)
	await capture("hearth")
	await repair(Art.SIGNAL)
	await capture("lit")
	check(stage()=="lit" and game.current_data.exits[1].claims_satisfied(game.progress),"Ignition did not open maintenance ladder")
	check(store.count("player","metal_scrap")==2 and store.count("player","charcoal")==0 and store.count("player","sap")==0 and store.count("player","coin")==8,"Materials or signal rewards not conserved")
	check(alarms.is_empty() and hurt==0 and game.active_enemies.all(func(e):return e.can_process()),"Lower maintenance route no longer safe under live AI")
	print("WATCH distance to ignition=",route_length," hurt=",hurt," alarms=",alarms," hp=",game.player.health_component.hp)
	await move_axis(KEY_S,681)
	await move_axis(KEY_D,1317)
	await tap(KEY_F)
	await frames(14)
	check(game.region_id=="camp" and stage()=="lit","No lit tower on the north bank")
	await capture("bank")
	await tap(KEY_F5)
	await fixture.close()
	game=await fixture.boot(true)
	check(game.region_id=="camp" and stage()=="lit" and game.session.inventory.count("player","coin")==8,"Signal or reward reset on reentry")
	store=game.session.inventory
	check(store.count("player","metal_scrap")==2 and store.count("player","cloth")==1 and store.count("player","sap")==0 and store.count("player","charcoal")==0 and store.count("player","echo_ink")==1,"Saved supply balance changed")
	await fixture.travel(COURT)
	check(stage()=="lit" and not game.progress_service.discover(game.catalog.fact("demo.watch.supply").definition),"Emergency cache refilled or courtyard beacon reset")
	await fixture.travel(LOWER)
	check(not game.progress_service.discover(game.catalog.fact("demo.watch.resin").definition),"Oil cabinet refilled")
	check(stage()=="lit" and not game.progress_service.solve_puzzle(game.catalog.fact(Art.SIGNAL).definition,"signal_work"),"Signal replayed after return")
	await fixture.close()

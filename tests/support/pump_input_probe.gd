extends "res://tests/support/expedition_input_probe.gd"
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const WELL:="river_cistern_depths"
const HALL:="river_cistern"
const NORTH:="demo.cistern.cooler"
const SOUTH:="demo.cistern.lock"
const EVENT:="demo.cistern.decision"
const WATER:="demo.water_restored"
const LADDER:="demo.pressure_contained"
const CACHE:="demo.maintenance_cache"
var fixture:=Fixture.new(self)
var alarms: Array[String]=[]
var hurt:=0
var previous:=100

func begin(region: String, pos:=Vector2.INF) -> void:
	root.size=Vector2i(1152,648)
	game=await fixture.boot(true)
	await fixture.travel(region,pos)
	GameRuntime.instance.set_process(true)
	for enemy in game.active_enemies: enemy.process_mode=Node.PROCESS_MODE_INHERIT
	game.session.facts.committed.connect(func(fact: Dictionary):
		if fact.kind=="territory_alarm": alarms.append(fact.source))
	previous=game.player.health_component.hp
	game.player.health_component.health_changed.connect(func(hp: int,_max: int):
		hurt+=maxi(0,previous-hp)
		previous=hp)
	game.player.get_node("Camera2D").reset_smoothing()
	await frames()

func station(id: String) -> Node2D:
	for node in game.region_root.get_children():
		if node.has_meta("survival_station") and node.get_meta("survival_station").id==id: return node
		if node is SpellWorldObject and node.spec.id==id: return node
	return null

func shaft() -> bool:
	return game.region_root.get_children().any(func(node):return node is ExplorationInteractable and node.kind=="passage" and "竖井" in node.title)

func count(id: String) -> int:
	return game.session.inventory.count("player",id)

func travel_to(destination: String) -> void:
	await tap(KEY_F)
	await frames(9)
	check(game.region_id==destination,"Expected "+destination+" from "+str(game.player.position)+" got "+game.region_id)

func chamber(restore: bool) -> void:
	check(game.region_id==WELL and game.active_enemies.size()==3 and game.active_enemies.all(func(e):return e.can_process()),"Pressure well AI missing")
	check(not shaft(),"Premature shaft")
	await move_axis(KEY_W,-288)
	await examine("demo.cistern.warning")
	await move_axis(KEY_S,562)
	await move_axis(KEY_D,-1136)
	await examine("demo.cistern.reserve")
	var water:=count("clean_water")
	var cloth:=count("cloth")
	var metal:=count("metal_scrap")
	var fuel:=count("charcoal")
	var first:=NORTH if restore else SOUTH
	var second:=SOUTH if restore else NORTH
	var sign: int=-1 if restore else 1
	await move_axis(KEY_W if restore else KEY_S,sign*859)
	await move_axis(KEY_D,535)
	await move_axis(KEY_S if restore else KEY_W,sign*759)
	await repair(first)
	var other:=game.catalog.fact(second)
	check(other.title in game.ui.message.text,"First controller lost the other line: "+game.ui.message.text)
	var control:=station(first) as SpellWorldObject
	check(control and not control._label.visible and "已解开" in game.frontier_hud.interact.text,"Duplicate or missing controller feedback")
	await capture("first")
	if not failures.is_empty():return
	await move_axis(KEY_W if restore else KEY_S,sign*859)
	await move_axis(KEY_D,1286)
	await move_axis(KEY_S if restore else KEY_W,sign*14)
	await tap(KEY_F)
	check(not is_instance_valid(game.ui.modal) and other.title in game.ui.message.text,"One line unlocked gate")
	await capture("locked")
	await move_axis(KEY_S if restore else KEY_W,-sign*859)
	await move_axis(KEY_A,552)
	await move_axis(KEY_W if restore else KEY_S,-sign*759)
	await repair(second)
	check("已就绪" in game.ui.message.text and not "尚需" in game.ui.message.text,"Final controller still demands other line")
	check(count("clean_water")==water-1 and count("cloth")==cloth-1 and count("metal_scrap")==metal-1 and count("charcoal")==fuel-1,"Wrong repair costs")
	await move_axis(KEY_S if restore else KEY_W,-sign*859)
	await move_axis(KEY_D,1280)
	await move_axis(KEY_W if restore else KEY_S,-sign*12)
	await capture("ready")
	if not failures.is_empty():return
	var title:="恢复东岸供水" if restore else "永久封存压力"
	await tap(KEY_F)
	await capture("compare")
	await click(title)
	await capture("confirm")
	await click("返回比较")
	await click("稍后决定")
	check(not game.progress.claims.has(EVENT) and not shaft() and not is_instance_valid(game.ui.modal),"Preview committed")
	await tap(KEY_F)
	await click(title)
	await click("确认 · "+title)
	check(game.progress.claims.has(EVENT) and game.progress.claims.has(WATER)==restore and game.progress.claims.has(LADDER)!=restore,"Wrong gate outcome")
	check(shaft()!=restore and not game.region_root.has_node("WaterworksShortcut"),"Wrong return path")
	check(not game.progress.choices.has("waterworks_choice") and not game.progress.claims.has("alchemy.pump_open"),"Industrial event overwritten")
	await capture("decided")
	await tap(KEY_F)
	await click("离开")
	print("PUMP ",first," gate distance=",route_length," hurt=",hurt," alarms=",alarms," water=",count("clean_water")," metal=",count("metal_scrap")," cloth=",count("cloth")," fuel=",count("charcoal"))

func reenter(restore: bool) -> void:
	check(hurt==0 and alarms.is_empty(),"Outer route provoked defenders")
	var stock:=game.session.inventory.material_amounts("player")
	await tap(KEY_F5)
	await fixture.close()
	game=await fixture.boot(true)
	check(game.region_id=="camp" and shaft()!=restore and game.progress.choices.get(EVENT,"")==("restore" if restore else "contain"),"Reentry route lost")
	check(stock==game.session.inventory.material_amounts("player"),"Reentry changed provisions")
	check((station(CACHE)!=null)!=restore and (station("demo.restored_water")!=null)==restore and (station("demo.restored_cook")!=null)==restore,"Reentry pooled facilities")
	check(game.guidance.overworld_point(WELL)==(Vector2(2160,1650) if restore else Vector2(3240,1660)),"Wrong well entrance on map")
	check(("东岸 · 清水与柴灶" if restore else "东岸 · 维护竖井") in game.discovered_places(),"Wrong map legend")
	await capture("revisit")
	await tap(KEY_M)
	await capture("map")
	await tap(KEY_ESCAPE)

func finish() -> void:
	await fixture.close()
	if failures.is_empty(): print("PASS pump journey")
	quit(0 if failures.is_empty() else 1)

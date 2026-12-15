extends "res://tests/support/pump_input_probe.gd"
## Staged positions, frozen enemies and prerequisite claims to probe invalidation.
const INN:="river.innkeeper"
const SHOP:=TownServices.MERCHANT

func current(stage: String) -> void:
	var service:=game.session.conversations
	for id in [INN,SHOP]:
		var active:=service.catalog.profile(id).topics.filter(func(t):return t.story_thread=="pump_shifts" and service.topic_current(t))
		check(active.size()==(0 if stage.is_empty() else 1) and (active.is_empty() or active[0].story_stage==stage),"Inconsistent stage "+stage+" for "+id)

func discuss(id: String,stage: String) -> void:
	var service:=game.session.conversations
	var profile:=service.catalog.profile(id)
	await fixture.travel(profile.region_id)
	var actor:=game.session.actor_for_id(id) as ServiceNPC
	game.player.position=actor.position+(Vector2.LEFT if id==SHOP else Vector2.DOWN)*39
	await frames()
	await tap(KEY_F)
	await click_identity({"ui_action":"npc_topic","actor_id":id,"topic":"pump_"+stage})
	check(service.seen(id,"pump_"+stage),"No response for "+id+" "+stage)
	await capture(stage+("-inn" if id==INN else "-shop"))
	await tap(KEY_ESCAPE)

func run() -> void:
	root.size=Vector2i(960,600)
	game=await fixture.boot(false)
	game.progress.claims[WATER]=true
	current("restore")
	await discuss(INN,"restore")
	await discuss(SHOP,"restore")
	await fixture.close()
	game=await fixture.boot(true)
	current("")
	var broken:=GrayriverDefinition.build()
	var reserve:=ExplorationContentCatalog.new(broken).fact(CACHE).definition as SpellPuzzleData
	reserve.required_claims.append(WATER)
	check(ExplorationContentValidator.new().validate(ExplorationContentCatalog.new(broken)).any(func(e):return "Mutually exclusive prerequisites" in e),"Impossible cache escaped validation")
	game.progress.claims["demo.bell.receipt"]=true
	current("lead")
	game.progress.claims["demo.cistern.shift"]=true
	current("debate")
	await discuss(INN,"debate")
	await discuss(SHOP,"debate")
	await fixture.travel(WELL)
	var gate:=game.current_data.events[0]
	var store:=game.session.inventory
	var foreman:=game.session.actor_for_id("river.enemy.river_cistern_depths.3") as Enemy
	check(foreman.character_definition.id=="river_pump_foreman","A second named captain still spawns")
	var post:=foreman.position
	for id in gate.required_claims: game.progress.claims[id]=true
	var old:=store.snapshot()
	check(not game.progress_service.choose_world_event(gate,gate.choices[0]),"Remote decision accepted")
	game.player.position=gate.pos
	await frames()
	await tap(KEY_F)
	await click("永久封存压力")
	await tap(KEY_ESCAPE)
	check(not game.progress.claims.has(EVENT) and not shaft(),"Esc committed a choice")
	await tap(KEY_F)
	await click("永久封存压力")
	foreman.position=gate.pos+Vector2.LEFT*130
	await click("确认 · 永久封存压力")
	check(not game.progress.claims.has(EVENT) and not shaft() and not game.ui.modal and "守卫" in game.ui.message.text,"Guard arriving during confirmation ignored")
	foreman.position=post
	await tap(KEY_F)
	await click("恢复东岸供水")
	game.player.position=gate.pos+Vector2.UP*130
	await click("确认 · 恢复东岸供水")
	check(not game.progress.claims.has(EVENT) and not shaft() and old==store.snapshot(),"Out-of-reach action mutated world or supplies")
	game.player.position=gate.pos
	game.progress.claims[WATER]=true
	check(not game.progress_service.choose_world_event(gate,gate.choices[1]),"Partial legacy outcome could grant both branches")
	game.progress.claims.erase(WATER)
	await tap(KEY_F)
	await click("永久封存压力")
	await click("确认 · 永久封存压力")
	current("contain")
	check(not game.progress_service.choose_world_event(gate,gate.choices[0]) and shaft(),"Reopened a permanent result")
	await discuss(SHOP,"contain")
	await discuss(INN,"contain")
	check(not game.session.conversations.topic_current(game.session.conversations.catalog.profile(INN).topic("pump_debate")),"Old dialogue still live")
	game._save_progress()
	await fixture.close()
	game=await fixture.boot(true)
	current("contain")
	for id in [INN,SHOP]:
		for topic in ["pump_debate","pump_contain"]:
			check(game.session.conversations.seen(id,topic),"Lost reply "+topic)
	await finish()

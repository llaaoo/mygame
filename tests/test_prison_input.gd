extends "res://tests/support/expedition_input_probe.gd"
## Stage the two documents at the entrance. Walk to the watch, close
## the bellows and retreat with the actual simulation running.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const Prison:=preload("res://gameplay/frontier/prison_reckoning.gd")
var fixture:=Fixture.new(self)
var alarms: Array[String]=[]

func run() -> void:
	root.size=Vector2i(1152,648)
	game=await fixture.boot(true)
	for id in ["demo.watch.roll","demo.bell.receipt"]: game.progress.claims[id]=true
	await fixture.travel("river_prison")
	GameRuntime.instance.set_process(true)
	for enemy in game.active_enemies: enemy.process_mode=Node.PROCESS_MODE_INHERIT
	game.session.facts.committed.connect(func(fact: Dictionary):
		if fact.kind=="territory_alarm": alarms.append(fact.source))
	game.player.get_node("Camera2D").reset_smoothing()
	await frames()
	var hp:=game.player.health_component.hp
	check(game.active_enemies.size()==4 and game.active_enemies.all(func(e):return e.can_process()),"Missing prison AI")
	var bar:=get_first_node_in_group("boss_bar") as BossHPBar
	check(bar and not bar.visible,"Boss bar before detection")
	await move_axis(KEY_D,-1050)
	await move_axis(KEY_S,132)
	await examine("river.veteran_order")
	await move_axis(KEY_W,8)
	await move_axis(KEY_D,191)
	await capture("junction")
	await move_axis(KEY_W,-401)
	await tap(KEY_F)
	await capture("witnesses")
	await tap(KEY_ESCAPE)
	check(not game.progress.claims.has(Prison.DUTY) and not game.progress.claims.has(Prison.DAMPER),"Cancel settled duty")
	await tap(KEY_F)
	await click("对照巡哨名册与回执")
	check(game.progress.choices.get(Prison.DUTY)=="testimony" and not game.progress.claims.has(Prison.DAMPER),"No separate release")
	await click("请赫铎停下风箱")
	check(game.progress.claims.has(Prison.DAMPER) and not game.progress.claims.has("river.dossier"),"Missing damper or forged dossier")
	await click("离开")
	await capture("closed")
	if failures.is_empty():
		await move_axis(KEY_S,-8)
		await capture("return")
		await move_axis(KEY_A,-1200)
		check(hp==game.player.health_component.hp and alarms.is_empty(),"Alert or wound on safe route")
		print("Prison walk ",roundi(route_length)," px, HP ",hp," -> ",game.player.health_component.hp,", alarms ",alarms.size())
		await tap(KEY_F)
		await frames(10)
		check(game.region_id=="camp","No return to valley")
	if failures.is_empty(): await report()
	await fixture.close()
	if failures.is_empty(): print("PASS prison input: order, retreat, corroboration, damper and report")
	quit(0 if failures.is_empty() else 1)

func report() -> void:
	# Separate UI fixture. Stage the remaining objectives and inspect the
	# actual report/reward via the board and the completed filter.
	for id in ["river.dossier","demo.watch.signal","demo.bell.core","demo.cistern.decision","demo.pressure_contained"]:
		game.progress.claims[id]=true
	game.progress.cleared.river_prison=true
	await fixture.travel("camp",Vector2(-2900,2200))
	var points:=game.player.stats_component.attribute_points
	await tap(KEY_F)
	await capture("board")
	await click("巡河·灰河谷总报告")
	await click("在镇中报告")
	check(game.progress.claims.has(Prison.ENDING) and game.player.stats_component.attribute_points==points+2,"Missing final report")
	await capture("report")
	await click("继续在河谷行路")
	await tap(KEY_F)
	check(game.hub.filter_index==2 and game.hub.selected=="river_demo_finale","No focus on newly filed report")
	await capture("filed")
	await click("重读巡河总报告")
	await click("继续在河谷行路")
	check(game.player.stats_component.attribute_points==points+2,"Replayed report reward")

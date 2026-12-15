extends "res://tests/support/expedition_input_probe.gd"
## Equal approach with and without the damper. Let the lord chase right up
## to the player. Walk out of the locked circle and past the western leash.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const Prison:=preload("res://gameplay/frontier/prison_reckoning.gd")
var fixture:=Fixture.new(self)

func run() -> void:
	root.size=Vector2i(1152,648)
	for closed in [false,true]:
		game=await fixture.boot()
		if closed: game.progress.claims[Prison.DAMPER]=true
		await fixture.travel("river_prison",Vector2(260,0))
		GameRuntime.instance.set_process(true)
		for enemy in game.active_enemies: enemy.process_mode=Node.PROCESS_MODE_INHERIT
		game.player.get_node("Camera2D").reset_smoothing()
		await frames()
		await encounter(closed)
		await fixture.close()
		if not failures.is_empty(): break
	if failures.is_empty(): print("PASS furnace: live windups, aimed melee-range warning, sidestep, disengagement")
	quit(0 if failures.is_empty() else 1)

func encounter(closed: bool) -> void:
	var lord:=game.session.actor_for_id(Prison.LORD) as Boss
	var bar:=get_first_node_in_group("boss_bar") as BossHPBar
	var warning:=lord.attack_preparation
	check(not bar.visible and lord.can_process(),"Boss shown before contact or frozen")
	await move_axis(KEY_D,482)
	for tick in 480:
		await physics_frame
		if warning.kind=="aoe": break
	check(bar.visible and warning.kind=="aoe","Lord did not cast in melee")
	if warning.kind!="aoe": return
	var mark:=warning.point
	var distance:=lord.position.distance_to(game.player.position)
	check(distance<=lord.attack_range*1.35 and mark.distance_to(game.player.position)<10 and is_equal_approx(warning.duration,1.4 if closed else .75),"Warning missed melee target or used wrong duration")
	var hp:=game.player.health_component.hp
	await capture("damped" if closed else "fed")
	await move_axis(KEY_A,360)
	check(mark==warning.point and game.player.position.distance_to(mark)>warning.radius,"Warning tracked moving player")
	await move_axis(KEY_A,190)
	await frames(28)
	check(SurfaceManager.instance.surface_at(mark).get("state","dry")=="burning","Storm failed to land on its original mark")
	await capture("spent" if closed else "escape")
	check(not bar.visible and game.player.health_component.hp==hp,"Lost HP after evading or failed to disengage")
	print("Furnace closed=",closed," warning=",warning.duration,"s distance=",roundi(distance)," HP ",hp," -> ",game.player.health_component.hp)

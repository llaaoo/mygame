extends SceneTree
## Controlled world clock, real surface reactions, status damage and production.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
var failures: Array[String]=[]

func _init() -> void: call_deferred("run")

func check(ok: bool,message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func run() -> void:
	var fixture:=Fixture.new(self)
	var game:=await fixture.boot(false,true)
	var sim:=GameRuntime.instance.get_simulation_runtime()
	var actor:=game.player
	var buffs:=actor.get_node("BuffManager") as BuffManager
	var surfaces:=sim.get_surface_manager()
	var cell:=SurfaceManager.cell_at(actor.global_position)
	check_regeneration()
	var initial:=game.session.elapsed_seconds()
	sim.tick(-1.0)
	sim.tick(NAN)
	sim.tick(INF)
	check(game.session.elapsed_seconds()==initial,"Invalid simulation delta corrupted the clock")
	var results: Array[Dictionary]=[]
	for steps in [[.5,.5,.5,.5],[1.0,1.0],[.2,1.6,.2],[2.0]]:
		sim.clear_region()
		buffs.remove_status("burning")
		actor.health_component.hp=actor.health_component.max_hp
		surfaces.force_set_surface(cell,"burning",.75,"short_fire")
		var start:=sim.elapsed_time
		for step in steps: sim.tick(step)
		var fire:=buffs.serialize_state().filter(func(row):return row.runtime_id=="burning")
		var sample:={"damage":actor.health_component.max_hp-actor.health_component.hp,
			"life":snappedf(fire[0].remaining,.001) if fire else 0.0,
			"progress":snappedf(fire[0].tick_elapsed,.001) if fire else 0.0}
		results.append(sample)
		check(is_equal_approx(sim.elapsed_time-start,2.0) and sim.surface_at(cell).state=="dry","Surface lifetime or total time diverged")
		check(sample==results[0],"Split fire exposure differed for %s: %s vs %s"%[steps,sample,results[0]])
	check(results[0].damage>0 and results[0].life==2.5 and results[0].progress==.5,"No real half-second contact or subsequent DOT: "+str(results))
	buffs.remove_status("burning")
	# A fully expired surface cannot hit at the endpoint or on the next frame.
	sim.clear_region()
	surfaces.force_set_surface(cell,"burning",.5,"expires_at_contact")
	sim.tick(2)
	check(not buffs.has_buff("burning"),"Expired ground applied a late status")
	surfaces.force_set_surface(cell,"burning",2,"fresh")
	sim.tick(.25)
	check(not buffs.has_buff("burning"),"A large frame left overdue contacts")
	buffs.remove_status("burning")
	sim.clear_region()
	surfaces.force_set_surface(cell,"burning",2,"new_area")
	sim.tick(.25)
	check(not buffs.has_buff("burning"),"Contact phase crossed region cleanup")
	var before:=sim.elapsed_time
	var clock:=game.session.elapsed_seconds()
	paused=true
	sim.tick(.5)
	paused=false
	sim.is_paused=true
	sim.tick(.5)
	sim.is_paused=false
	check(sim.elapsed_time==before and game.session.elapsed_seconds()==clock and not buffs.has_buff("burning"),"Pause advanced the surface clock")
	sim.tick(.25)
	check(buffs.has_buff("burning"),"Pause discarded the fractional contact interval")
	buffs.remove_status("burning")
	sim.clear_region()
	check(is_equal_approx(game.session.elapsed_seconds()-initial,10.75),"Live time drifted across fractional advances and region cleanup")
	check_journey(game,sim)
	await fixture.close()
	if failures.is_empty():print("PASS world time: split contacts, expiry, DOT, pause, cleanup, production, coating, cooldowns and journey completion")
	quit(0 if failures.is_empty() else 1)

func check_regeneration() -> void:
	for steps in [[2.0],[1.0,1.0],[.5,.5,.5,.5],[.3,.95,.75]]:
		var health:=HealthComponent.new()
		var mana:=ManaComponent.new()
		mana.configure_magic(true,true)
		health.hp=10
		mana.mp=10
		health.regen_delay=1.25
		mana.mp_regen_delay=1.25
		health.regen_rate=8
		mana.mp_regen_rate=8
		for step in steps:
			health.tick(step)
			mana.tick(step)
		check(health.hp==16 and mana.mp==16,"Regen credited time before eligibility: %s -> %d HP / %d MP"%[steps,health.hp,mana.mp])
		health.free()
		mana.free()

func check_journey(game: GrayriverGame,sim: SimulationRuntime) -> void:
	var session:=game.session
	var store:=session.inventory
	sim.tick(.17)
	var start:=store.clock_seconds
	var life:=sim.elapsed_time
	var trigger:=Resource.new()
	var executor:=GameRuntime.instance.get_combat_executor()
	check(executor.claim_trigger_cooldown(trigger,90),"Trigger cooldown fixture failed")
	store.receive("player","river_sabre",1)
	var uid:=store.find_owned("player","river_sabre")
	check(store.set_properties(uid,{"coating":{"id":"fire_rag","expires_at":start+90}}),"Coating setup failed")
	check(session.production.start("town.fire_stone",2).accepted,"Real two-batch order was refused")
	game.survival.needs.harvests["time_check"]=130.0
	var timeline: Array[Array]=[]
	var rejected: Array[bool]=[]
	var stamina:=game.player.actor_context.actions.stamina
	check(stamina.spend(40),"Unable to arrange pre-journey fatigue")
	var observer:=func(fact: Dictionary):
		if fact.kind in ["production_completed","time_advanced"]:
			timeline.append([fact.kind,roundi((store.clock_seconds-start)*1000000),store.coating(uid)!=null,executor.can_trigger(trigger)])
			rejected.append(not session.advance_rest_time(.5))
	session.facts.committed.connect(observer)
	sim.is_paused=true
	var prior:=game.survival.needs.serialize()
	game.survival.advance_journey(2,1,5)
	check(store.clock_seconds==start and prior==game.survival.needs.serialize() and timeline.is_empty(),"Paused travel changed clock, provisions or production")
	sim.is_paused=false
	game.survival.advance_journey(2,0,5)
	session.facts.committed.disconnect(observer)
	check(rejected==[true,true,true] and stamina.current==stamina.maximum,"Reentrant time advance or missing player rest recovery")
	check(timeline==[["production_completed",60_000_000,true,false],["production_completed",120_000_000,false,true],["time_advanced",120_000_000,false,true]],"Journey observers saw an endpoint clock or stale cooldown: "+str(timeline))
	check(is_equal_approx(sim.elapsed_time-life,120) and is_equal_approx(store.clock_seconds-start,120) and is_equal_approx(game.survival.needs.harvests.time_check,10),"Journey clocks drifted or ran twice")
	# Live time must finish an order even when its due time falls between polls.
	check(session.production.start("town.arrows").accepted,"Live deadline fixture refused")
	var due:=session.production.next_deadline()
	check(is_finite(due),"Live order did not receive a deadline")
	if not is_finite(due):return
	sim.tick(due-store.clock_seconds-.01)
	check(session.production.status("town.arrows").scheduled,"Production finished before deadline")
	sim.tick(.01)
	check(not session.production.status("town.arrows").scheduled,"Live order waited for a later one-second poll")

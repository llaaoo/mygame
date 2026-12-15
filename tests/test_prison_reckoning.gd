extends "res://tests/support/input_scene_probe.gd"
## Controlled phases and legacy records. The input probe covers the actual walk.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const Prison:=preload("res://gameplay/frontier/prison_reckoning.gd")
var fixture:=Fixture.new(self)

func run() -> void:
	game=await fixture.boot(true,true)
	await fixture.travel("river_prison")
	var guard:=game.session.actor_for_id(Prison.VETERAN) as Enemy
	var post:=guard.position
	var kit:=GrayriverLoot.snapshot(guard)
	check(post==game.stories.objective(Prison.DUTY).position and game.current_data.make_layout().is_point_clear(post,28),"Bad guard post or marker")
	game.player.position=post
	check(not game.stories.act(guard,"damper") and not game.stories.act(guard,"evidence"),"Unproved agreement")
	game.progress.claims["demo.watch.roll"]=true
	check(not game.stories.act(guard,"testimony"),"Partial evidence accepted")
	guard.health_component.hp-=7
	var hp:=guard.health_component.hp
	guard.position=Vector2(80,-450)
	game._save_progress()
	await fixture.close()
	game=await fixture.boot(true,true)
	guard=game.session.actor_for_id(Prison.VETERAN)
	check(guard.position==post and guard.health_component.hp==hp and GrayriverLoot.snapshot(guard)==kit,"Post migration lost HP or gear")
	var lord:=game.session.actor_for_id(Prison.LORD) as Boss
	test_cast(lord,.75)
	game.player.position=guard.position
	game.progress.claims["river.dossier"]=true
	check(game.stories.act(guard,"evidence"),"Single dossier no longer works")
	check(game.stories.act(guard,"damper") and not game.stories.act(guard,"damper"),"Bellows not idempotent")
	game.ui.close_modal()
	test_cast(lord,1.4)
	check(lord.health_component.max_hp==280 and lord.boss_data.resists.fire==.3,"Damper incorrectly cooled wheel")
	game.progress.choices.waterworks_choice="cooling"
	await fixture.travel("camp")
	await fixture.travel("river_prison")
	lord=game.session.actor_for_id(Prison.LORD)
	test_cast(lord,1.4)
	check(lord.health_component.max_hp==210 and lord.boss_data.resists.fire==.1 and load("res://content/bosses/fire_lord.tres").active_skill_windup==.75,"Wheel failed to stack or shared data mutated")
	guard=game.session.actor_for_id(Prison.VETERAN)
	game.player.position=guard.position
	check(GrayriverLoot.snapshot(guard)==kit and game.stories.act(guard,"fight"),"Truce duplicated kit or prevented betrayal")
	check(not game.stories.act(guard,"testimony") and not game.stories.act(guard,"fight"),"Stale button changed conflict")
	guard.take_damage(10000)
	await frames()
	check("停战后" in Prison.duty_record(game) and game.progress.choices[Prison.DUTY]=="evidence","Peace overwritten on death")
	for actor in game.active_enemies.duplicate(): actor.take_damage(10000)
	await frames()
	await fixture.travel("camp",Vector2(-2900,2200))
	var quest:=quest_for_game()
	for fact in quest.required_claims: game.progress.claims[fact]=true
	game.progress.claims["demo.water_restored"]=true
	game.progress.claims["river.mine_settled"]=true
	game.progress.choices["river.mine_settled"]="empty"
	var points:=game.player.stats_component.attribute_points
	check(game.progress_service.claim_quest(quest),"Completed report refused")
	var copy:=report()
	check("停战后" in copy and "扁担" in copy and "还没带回来" in copy and "交不出砂" in copy and not "麦生" in copy,"Report missed unresolved facts or invented testimony")
	await frames()
	await fixture.close()
	game=await fixture.boot(true,true)
	game.progress.claims["demo.bell.receipt"]=true
	check(report()==copy and not game.progress_service.claim_quest(quest_for_game()) and game.player.stats_component.attribute_points==points+2,"Report or payout changed after load")
	# Older incomplete copies lack the method and the pressure branch.
	game.progress.claims.erase("demo.water_restored")
	game.progress.claims.erase(Prison.ENDING)
	game.progress.journal=game.progress.journal.filter(func(r):return r.id!=Prison.ENDING)
	check(Prison.file(game) and "没写水" in report() and not "井梯" in report(),"Unknown decision invented a pressure outcome")
	await fixture.close()
	if failures.is_empty(): print("PASS prison: migration, evidence, cast, cooling, betrayal, unsigned and frozen reports")
	quit(0 if failures.is_empty() else 1)

func test_cast(lord: Boss,expected: float) -> void:
	game.player.position=lord.position+Vector2.LEFT*150
	lord._cast_skill(lord.boss_data.active_skill_id)
	check(lord.attack_preparation.is_preparing() and is_equal_approx(lord.attack_preparation.duration,expected),"Wrong live cast duration "+str(lord.attack_preparation.duration))
	lord.attack_preparation.cancel()

func quest_for_game() -> ExplorationQuestData:
	return game.quests.filter(func(q):return q.id=="river_demo_finale")[0]

func report() -> String:
	for item in game.progress.journal:
		if item.id==Prison.ENDING: return item.text
	return ""

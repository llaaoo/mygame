extends "res://tests/support/input_scene_probe.gd"
## Controlled stock and two stationary real opponents. Combat still settles via the
## executor. Incoming contacts are scheduled explicitly, independent of frame rate.
const Fixture=preload("res://tests/support/grayriver_fixture.gd")
const School=SkillMastery.School

func run() -> void:
	root.size=Vector2i(1152,648)
	var fixture:=Fixture.new(self)
	game=await fixture.boot()
	GameRuntime.instance.set_process(true)
	var player:=game.player
	player.position=Vector2(-4000,800)
	player.get_node("Camera2D").reset_smoothing()
	var manager:=player.mastery_manager
	var store:=game.session.inventory
	var targets: Array[Enemy]=[]
	for enemy in game.active_enemies:
		enemy.process_mode=Node.PROCESS_MODE_INHERIT
		if targets.size()>=2 or not player.actor_context.practice_opponent(enemy): continue
		enemy.set_process(false)
		enemy.set_physics_process(false)
		enemy.state_chart.process_mode=Node.PROCESS_MODE_DISABLED
		enemy.get_node("ActorComponents").process_mode=Node.PROCESS_MODE_DISABLED
		enemy.position=player.position+Vector2(80,16 if targets.is_empty() else -16)
		targets.append(enemy)
	check(targets.size()==2,"Need two reward-eligible opponents")
	if targets.size()!=2:
		await fixture.close()
		quit(1)
		return
	var skills:=player.skill_manager
	skills.known_actions.disperse=true
	check(store.receive_into("player.pocket","paralytic_sprayer",1)==1,"Could not prepare a sprayer")
	var uid:=store.ready_uid("player","paralytic_sprayer")
	var action:=skills.pool.get_skill("disperse")
	check(skills.shortcuts.equip_skill("quick_e",action,{"payload":"paralytic","uid":uid,"modifier":""}),"Cannot bind spray")
	store.receive("player","venom_bottle",1)
	check(skills.shortcuts.bind_item("left","venom_bottle"),"Cannot bind bottle")
	var craft:=manager.get_mastery(School.CRAFTING)
	var magic:=manager.get_mastery(School.DESTRUCTION)
	await frames()
	for direction in [Vector2.LEFT,Vector2.RIGHT]:
		await aim_world(player.position+direction*180)
		var doses:=int(store.item(uid).properties.doses)
		await key(KEY_E,true)
		var end:=Time.get_ticks_msec()+1600
		while int(store.item(uid).properties.doses)==doses and Time.get_ticks_msec()<end: await frames(1)
		await key(KEY_E,false)
		check(int(store.item(uid).properties.doses)==doses-1,"E did not pay exactly one dose")
		check(craft.xp==(0.0 if direction==Vector2.LEFT else 2.0),"Empty spray or multi-target spray awarded wrong practice")
		await create_timer(.6).timeout
	for target in targets:
		check(target.get_node("BuffManager").has_buff("paralysis"),"Spray did not affect both enemies")
	check(manager.recent_practice(School.CRAFTING)=="喷剂生效 +2","Missing spray attribution")
	for target in targets: target.position.x+=90
	await frames()
	var stock:=store.count("player","venom_bottle")
	await key(KEY_Q,true)
	await pointer_button(MOUSE_BUTTON_RIGHT,true)
	await pointer_button(MOUSE_BUTTON_RIGHT,false)
	await key(KEY_Q,false)
	check(store.count("player","venom_bottle")==stock and craft.xp==2,"Cancelled aim spent inventory or awarded practice")
	await aim_world(targets[0].position)
	await key(KEY_Q,true)
	check(player.actor_context.item_actions.aiming,"Q did not begin aim after cancellation")
	await key(KEY_Q,false)
	await create_timer(2.3).timeout
	check(targets[0].get_node("BuffManager").has_buff("poison"),"Paid throw did not poison the target")
	check(store.count("player","venom_bottle")==stock-1 and craft.xp==4 and magic.xp==0 and player.mana_component.mp==0,"Paid throw, delayed contact or poison ticks gave incorrect credit")
	await key(KEY_P,true)
	await key(KEY_P,false)
	await click("制造与整修")
	await click("工具熟习")
	var receipt:=false
	for label in game.ui.modal.find_children("*","Label",true,false):
		if label.is_visible_in_tree() and label.text.contains("最近 · 投瓶生效 +2") and label.text.contains("4 / 15"): receipt=true
	check(receipt and not paused,"Live P page lost the last confirmed dose or total practice")
	await capture("alchemy-practice")
	await key(KEY_P,true)
	await key(KEY_P,false)
	var actions:=player.actor_context.actions
	var defense:=manager.get_mastery(School.DEFENSE)
	var enemy:=targets[0]
	store.receive("player","river_shield",1)
	check(store.equip("player",store.find_owned("player","river_shield")).accepted,"Cannot equip fixture shield")
	await frames(8)
	await key(KEY_SPACE,true)
	await key(KEY_SPACE,false)
	await create_timer(.45).timeout
	check(defense.xp==0,"Rolling in empty space gave practice")
	var press:=InputEventKey.new()
	press.keycode=KEY_SPACE
	press.physical_keycode=KEY_SPACE
	press.pressed=true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	for i in 24:
		await physics_frame
		if actions.mode=="dodge" and actions.elapsed>=.1: break
	check(actions.mode=="dodge" and actions.elapsed<=.22,"Actual Space did not enter evade window")
	for i in 2:
		var hit:=CombatExecutor.report_hit(enemy,player,12,player.global_position,null,["physical"],"evade.%d"%i)
		check(hit.rejection=="dodge","Timed roll did not reject the incoming strike")
	check(defense.xp==1,"One dodge against two strikes did not earn exactly one practice")
	await key(KEY_SPACE,false)
	await create_timer(.4).timeout
	await aim_world(enemy.position)
	await pointer_button(MOUSE_BUTTON_RIGHT,true)
	await frames(3)
	check(actions.guarding,"Right button failed to raise shield")
	for i in 2:
		var guard:=CombatExecutor.report_hit(enemy,player,10,player.position,null,["physical"],"guard.1")
		check(guard.blocked,"Right button did not block a frontal strike")
	await pointer_button(MOUSE_BUTTON_RIGHT,false)
	check(defense.xp==2,"Duplicate guard family credited twice or no practice awarded")
	print("PRACTICE ",JSON.stringify({"craft":craft.xp,"defense":defense.xp,"magic":magic.xp,"last":manager.recent_practice(School.CRAFTING)}))
	await fixture.close()
	if failures.is_empty(): print("PASS practice input: real E/Q, cancelled aim, two opponents, no DOT credit, live P, Space evade and held RMB block")
	quit(0 if failures.is_empty() else 1)

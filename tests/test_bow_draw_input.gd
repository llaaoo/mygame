extends "res://tests/support/input_scene_probe.gd"
## Real pointer edges and physics, controlled wall and supply, distant active enemies.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
var starts: Array[Dictionary]=[]
var releases:=0
var resolved: Array[Dictionary]=[]
func left(pressed: bool) -> void:
	await pointer_button(MOUSE_BUTTON_LEFT,pressed)
func run() -> void:
	root.size=Vector2i(1152,648)
	var fixture:=Fixture.new(self);game=await fixture.boot(true)
	GameRuntime.instance.set_process(true)
	for enemy in game.active_enemies:enemy.process_mode=Node.PROCESS_MODE_INHERIT
	var actor:=game.player;var actions:=actor.actor_context.actions;var store:=game.session.inventory
	actor.position=Vector2(-4000,800);actor.get_node("Camera2D").reset_smoothing()
	store.receive("player","river_bow",1);store.equip("player",store.find_owned("player","river_bow"))
	store.receive_into("player.pocket","arrow",3)
	var weapon_visual: ActorWeaponVisual
	for child in actor.get_node("EquipmentVisual").get_children():
		if child is ActorWeaponVisual:weapon_visual=child
	var stock:=actions.ready_ammunition()
	var strong:=actions.next_attack_profile(true)
	check(stock==3 and strong.projectile_speed>actions.next_attack_profile().projectile_speed,"Missing authored heavy bow or arrows")
	var wall:=StaticBody2D.new();wall.collision_layer=1
	var collision:=CollisionShape2D.new();var shape:=RectangleShape2D.new()
	shape.size=Vector2(16,160);collision.shape=shape;wall.add_child(collision)
	wall.position=actor.position+Vector2(208,0);game.region_root.add_child(wall)
	game.session.facts.committed.connect(func(fact: Dictionary):
		if fact.source!="player":return
		if fact.kind=="physical_action_started":starts.append(fact.data.duplicate(true))
		if fact.kind=="physical_action_released":releases+=1
		if fact.kind=="arrow_resolved":resolved.append(fact.data))
	await frames(8);await aim_world(actor.position+Vector2(320,0))
	var stamina:=actions.stamina.current
	await left(true);await create_timer(.46).timeout
	var partial:=actions.weapon_hold_view()
	var sight:=actions.bow_sight
	check(partial.get("charged",false) and partial.progress<1 and partial.progress>.4,"Hold threshold and full draw were conflated")
	check(sight.contact==&"blocked" and sight.endpoint.distance_to(actor.position+Vector2(200,0))<3,"Sight passed through the first collision")
	await capture("bow-wall")
	await pointer_button(MOUSE_BUTTON_RIGHT,true);await pointer_button(MOUSE_BUTTON_RIGHT,false);await left(false)
	check(starts.is_empty() and releases==0 and actions.ready_ammunition()==stock and actions.stamina.current>=stamina and sight.contact==&"","RMB cancellation charged, fired or kept the sight")
	root.size=Vector2i(960,540);await frames(5)
	await aim_world(actor.position+Vector2(300,0));await left(true);await create_timer(.4).timeout
	await aim_world(actor.position+Vector2(-240,-100));await create_timer(.51).timeout
	var full:=actions.weapon_hold_view()
	check(full.get("progress",0)==1 and sight.contact==&"open" and is_equal_approx(sight.endpoint.distance_to(actor.position),strong.reach),"Full draw failed to re-aim at full reach")
	check(starts.is_empty() and actions.ready_ammunition()==stock and not paused,"Held bow auto-fired or paused the world")
	var pose:=weapon_visual.visual_snapshot()
	check(pose.phase=="draw" and pose.nocked and pose.progress==1 and actions.facing.x<-.8,"Visible bow and nocked arrow did not match the charged pose")
	await capture("bow-full")
	await left(false)
	check(starts.size()==1 and starts[0].charged and is_equal_approx(actions.profile.windup,.08) and strong.windup>.8,"Full draw repeated windup, changed content or missed release")
	var heading:=actions.facing
	for tick in 15:
		if releases==1:break
		await physics_frame
	var shots:=game.region_root.get_children().filter(func(node):return node is WeaponArrow)
	await aim_world(actor.position+Vector2(240,0))
	check(releases==1 and shots.size()==1 and is_instance_valid(shots[0]) and shots[0].direction.dot(heading)>.99 and heading.x<-.8,"Released shot steered or duplicated")
	check(actions.ready_ammunition()==stock-1 and sight.contact==&"" and not weapon_visual.visual_snapshot().nocked,"Release did not clear sight and consume exactly one arrow")
	print("BOW_DRAW ",JSON.stringify({"partial":partial,"full":full,"release_windup":actions.profile.windup,"remaining":actions.ready_ammunition(),"releases":releases}))
	await create_timer(.85).timeout
	await left(true);await create_timer(2.12).timeout;await left(false)
	check(starts.size()==1 and actions.ready_ammunition()==stock-1 and not actions.holding_arrow() and sight.contact==&"","Timed-out hold fired or retained a sight")
	check(resolved.size()==1 and resolved.front().outcome=="landed","Open arrow did not produce exactly one recoverable landing")
	if not resolved.is_empty() and resolved.front().outcome=="landed":
		var pile:=str(resolved.front().ground)
		var point:=store.ground_position(pile)
		var uid:=str(store.entries(pile)[0].uid)
		check(is_equal_approx(point.distance_to(actor.position),strong.reach) and store.count_in(pile,"arrow")==1 and uid!=store.ready_uid("player","arrow"),"Split arrow lost distance, quantity or identity")
		check(not game.inventory_actions.take(pile,uid,1).accepted,"Arrow could be collected at range")
		await key(KEY_F5,true);await key(KEY_F5,false)
		await fixture.close()
		fixture=Fixture.new(self);game=await fixture.boot(true)
		GameRuntime.instance.set_process(true)
		for enemy in game.active_enemies:enemy.process_mode=Node.PROCESS_MODE_INHERIT
		actor=game.player;store=game.session.inventory
		check(store.locate(uid)==pile and store.ground_position(pile).distance_to(point)<.1 and store.count_in("player.pocket","arrow")==2,"Cold load duplicated, removed or relocated the arrow")
		actor.position=point+Vector2(32,0);actor.get_node("Camera2D").reset_smoothing()
		await frames(8);await key(KEY_F,true);await key(KEY_F,false)
		check(is_instance_valid(game.ui.modal) and game.ui.modal.get_meta("quick_ground","")==pile,"F did not open the real arrow pile")
		await capture("recover-arrow")
		await key(KEY_T,true);await key(KEY_T,false)
		check(store.count_in("player.pocket","arrow")==stock and not store.has_container(pile) and not game.inventory_actions.take(pile,uid,1).accepted,"T failed to recover one arrow or duplicated the pickup")
		print("RECOVER_ARROW ",JSON.stringify({"point":[point.x,point.y],"uid":uid,"ground":pile,"after":store.count_in("player.pocket","arrow")}))
	await fixture.close()
	if failures.is_empty():print("PASS bow draw: real aim, wall, full tension, one fixed arrow, RMB and timeout")
	quit(0 if failures.is_empty() else 1)

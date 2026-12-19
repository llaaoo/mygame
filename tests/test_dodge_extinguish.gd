extends "res://tests/support/input_scene_probe.gd"
## Real dodge input and movement, then controlled clocks for exact hit/expiry boundaries.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const Fire:=preload("res://gameplay/abilities/data/burning.tres")
const Toxin:=preload("res://content/spell_operations/statuses/toxin.tres")
const Paralysis:=preload("res://content/spell_operations/statuses/paralysis.tres")
var consumed: Array[Dictionary]=[]

func _changed(event: CombatEvent) -> void:
	if event.target==game.player and event.data.status_id=="burning":
		consumed.append(event.data)

func _dodge_keys(held: bool) -> void:
	for code in [KEY_D,KEY_SPACE]:
		var event:=InputEventKey.new()
		event.keycode=code
		event.physical_keycode=code
		event.pressed=held
		Input.parse_input_event(event)
	Input.flush_buffered_events()

func run() -> void:
	root.content_scale_size=Vector2i(960,540)
	root.size=root.content_scale_size
	var fixture:=Fixture.new(self)
	game=await fixture.boot()
	var actor:=game.player
	var actions:=actor.actor_context.actions
	var buffs:=actor.get_node("BuffManager") as BuffManager
	var surfaces:=SurfaceManager.instance
	CombatEventBus.instance.subscribe(CombatEvent.Type.ON_STATUS_CHANGED,_changed)
	actor.global_position=Vector2(-4000,800)
	await frames(10)
	var origin:=SurfaceManager.cell_at(actor.global_position)
	surfaces.force_set_surface(origin,"burning",8)
	surfaces.apply_surface_to(actor)
	check(buffs.get_stack_count("burning")==1,"Standing on fire did not ignite player")
	var hud:=game.get_node("HUDLayer").buff_ui as BuffStatusUI
	var remap:=InputEventKey.new()
	remap.keycode=KEY_Y
	remap.physical_keycode=KEY_Y
	check(InputBindings.assign("dodge",remap,false).accepted,"Dodge key remap refused")
	for i in range(36):
		if "Y" in hud._response.text and hud._warning.is_visible_in_tree(): break
		await frames(1)
	check(hud._warning.is_visible_in_tree() and "Y" in hud._response.text and "干地" in hud._response.text and root.get_visible_rect().encloses(hud._warning.get_global_rect()),"Burn response ignored current dodge input or exceeded small viewport")
	await capture("dodge-burn-warning")
	actions.stamina.current=0
	actions.stamina.delay=1
	for i in range(36):
		if "体力不足" in hud._response.text: break
		await frames(1)
	check("体力不足" in hud._response.text and "Y" not in hud._response.text,"Exhaustion still advertised a paid dodge")
	await capture("dodge-exhausted")
	remap.keycode=KEY_SPACE
	remap.physical_keycode=KEY_SPACE
	check(InputBindings.assign("dodge",remap,false).accepted,"Could not rebind dodge to Space")
	actions.stamina.current=actions.stamina.maximum
	await frames(12)
	var initial:=actions.stamina.current
	var price:=actions.dodge_cost()
	_dodge_keys(true)
	for i in 8:
		await physics_frame
		if actions.mode=="dodge": break
	_dodge_keys(false)
	check(actions.mode=="dodge" and actions.facing==Vector2.RIGHT and buffs.has_buff("burning"),"D+Space did not begin a directed dodge with fire still active")
	for i in 30:
		if actions.mode!="dodge": break
		await physics_frame
	check(SurfaceManager.cell_at(actor.global_position)!=origin and surfaces.surface_at(actor.global_position).state=="dry","Keyboard dodge never reached dry ground")
	check(is_equal_approx(initial-actions.stamina.current,price) and not buffs.has_buff("burning"),"Space did not pay for a completed one-stack recovery")
	check(surfaces.get_surface(origin).state=="burning" and consumed.size()==1 and consumed[0].amount==1 and consumed[0].stacks==0,"Roll altered the ground or failed to publish exactly one removal")

	actions.set_physics_process(false)
	actions.clear_input()
	var foe:=game.active_enemies[0]
	_check_enemy(foe)
	_check_tick_and_cost(actions,buffs,foe)
	_check_landings(actions,buffs,surfaces)
	_check_interruptions(actions,buffs,foe)
	var before:=consumed.size()
	_start(actions)
	await fixture.travel("river_archive")
	actions.advance(.4)
	check(not actions.busy() and buffs.get_stack_count("burning")==1 and consumed.size()==before,"Region travel finished a stale dodge or removed campaign fire")
	_start(actions)
	actor.health_component.hp=1
	buffs.tick(1)
	actions.advance(.4)
	check(actor.health_component.is_dead and actions.mode!="dodge" and consumed.size()==before,"Fatal burn tick allowed a last-frame recovery")
	CombatEventBus.instance.unsubscribe(CombatEvent.Type.ON_STATUS_CHANGED,_changed)
	await fixture.close()
	if failures.is_empty(): print("PASS dodge extinguish: paid keyboard roll, enemy, live surface, stacked ticks, interruption, travel and death")
	quit(0 if failures.is_empty() else 1)

func _start(actions: ActorActionController) -> void:
	actions.stamina.current=actions.stamina.maximum
	check(actions.try_action(Action.dodge(Vector2.RIGHT,game.player)).accepted,"Dodge setup rejected")

func _check_enemy(foe: Enemy) -> void:
	var actions:=foe.actor_context.actions
	var buffs:=foe.get_node("BuffManager") as BuffManager
	actions.cancel()
	foe.global_position=game.player.global_position+Vector2(0,320)
	buffs.apply_buff(Fire)
	buffs.apply_buff(Fire)
	actions.stamina.current=actions.stamina.maximum
	var before:=actions.stamina.current
	var price:=actions.dodge_cost()
	foe.resolve_action(Action.dodge(Vector2.RIGHT,foe))
	check(actions.mode=="dodge" and buffs.get_stack_count("burning")==2,"Enemy lost fire before finishing its own roll")
	actions.advance(.35)
	check(is_equal_approx(before-actions.stamina.current,price) and buffs.get_stack_count("burning")==1,"Enemy skipped shared cost or one-layer limit")

func _check_tick_and_cost(actions: ActorActionController,buffs: BuffManager,foe: Enemy) -> void:
	var actor:=game.player
	var store:=game.session.inventory
	check(store.receive("player","river_boots",1)==1 and store.equip("player",store.find_owned("player","river_boots")).accepted,"Could not equip real dodge-cost boots")
	var price:=actions.dodge_cost()
	check(is_equal_approx(price,18),"Dodge query ignored equipment")
	for i in 3: buffs.apply_buff(Fire)
	buffs.tick(.9)
	var before:=consumed.size()
	actions.stamina.current=price-1
	check(not actions.try_action(Action.dodge(Vector2.RIGHT,actor)).accepted and actions.stamina.current==price-1 and buffs.get_stack_count("burning")==3,"Rejected dodge spent stamina or consumed fire")
	_start(actions)
	actions.advance(.12)
	var hit:=CombatExecutor.report_hit(foe,actor,10,actor.global_position,null,["melee"],"roll.contact")
	check(hit.rejection=="dodge","Direct contact was not evaded in the existing window")
	var hp:=actor.health_component.hp
	buffs.tick(.15)
	check(hp-actor.health_component.hp==15 and buffs.get_stack_count("burning")==3,"Existing fire did not tick at full stacks inside dodge window")
	buffs.apply_buff(Toxin)
	var prior:=buffs.capture_status("burning")
	actions.advance(.229)
	check(consumed.size()==before and buffs.get_stack_count("burning")==3,"Dodge consumed fire early")
	actions.advance(.001)
	actions.advance(.01)
	var after:=buffs.capture_status("burning")
	check(consumed.size()==before+1 and consumed.back().stacks==2 and buffs.has_buff("poison"),"Completion consumed more than one layer or removed poison")
	check(not after.is_empty() and after.remaining==prior.remaining and after.elapsed==prior.elapsed,"Partial recovery reset burn duration or tick progress")
	check(is_equal_approx(actions.stamina.maximum-actions.stamina.current,price),"Dodge paid a different cost from the query")
	hp=actor.health_component.hp
	buffs.tick(.95)
	check(hp-actor.health_component.hp==10,"Reduced stack did not tick on its original boundary")

func _check_landings(actions: ActorActionController,buffs: BuffManager,surfaces: SurfaceManager) -> void:
	var actor:=game.player
	var before:=consumed.size()
	for state in ["burning","oiled","steam","electrified","poisoned","frozen","wet"]:
		_start(actions)
		var landing:=SurfaceManager.cell_at(actor.global_position)
		surfaces.force_set_surface(landing,state,5)
		actions.advance(.35)
		check(buffs.get_stack_count("burning")==2 and surfaces.get_surface(landing).state==state,"Non-dry landing changed fire or surface: "+state)
		if state=="wet":
			surfaces.apply_surface_to(actor)
			check(not buffs.has_buff("burning") and not buffs.has_buff("poison") and buffs.has_buff("wet"),"Wet surface no longer washes all layers and poison")
		surfaces.force_set_surface(landing,"dry",0)
	check(consumed.size()==before,"A non-dry landing spent a layer")
	buffs.remove_status("wet")

func _check_interruptions(actions: ActorActionController,buffs: BuffManager,foe: Enemy) -> void:
	var actor:=game.player
	var before:=consumed.size()
	_start(actions)
	buffs.apply_buff(Fire)
	actions.advance(.35)
	check(buffs.get_stack_count("burning")==1,"Rolling before ignition erased a new exposure")
	_start(actions)
	buffs.apply_buff(Fire)
	actions.advance(.35)
	check(buffs.get_stack_count("burning")==2,"Mid-roll stack refresh was consumed")
	_start(actions)
	buffs.remove_status("burning")
	buffs.apply_buff(Fire)
	actions.advance(.35)
	check(buffs.get_stack_count("burning")==1,"A replacement status inherited the previous recovery")
	buffs.remove_status("burning")
	var fading:=Fire.duplicate() as Buff
	fading.duration=.2
	buffs.apply_buff(fading)
	_start(actions)
	buffs.tick(.2)
	actions.advance(.35)
	check(not buffs.has_buff("burning") and consumed.size()==before,"An expired status was spent at completion")
	buffs.apply_buff(Fire)
	_start(actions)
	actions.advance(.26)
	actions.stability.current=1
	actions.stability.grace=0
	actor.health_component.invincible=false
	CombatExecutor.report_hit(foe,actor,1,actor.global_position,null,["melee"],"roll.stagger",20)
	check(actions.mode=="stagger","Late impact did not interrupt the roll")
	actions.advance(1)
	_start(actions)
	buffs.apply_buff(Paralysis)
	actions.advance(.35)
	buffs.remove_status("paralysis")
	check(not actions.busy() and buffs.get_stack_count("burning")==1 and consumed.size()==before,"Interrupted roll removed fire")

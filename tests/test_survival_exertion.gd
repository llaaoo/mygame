extends "res://tests/support/input_scene_probe.gd"
## Stop passive simulation after boot. Measure only the player's actual paid actions.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const Paralysis:=preload("res://content/spell_operations/statuses/paralysis.tres")
var actor: Player
var actions: ActorActionController
var needs: SurvivalNeeds
var stamina: StaminaComponent

func _before() -> Dictionary:
	return {"stamina":stamina.current,"hydration":needs.hydration,"nutrition":needs.nutrition,"fatigue":needs.fatigue}

func _cost(start: Dictionary,paid: float,action: String,factor:=1.0,fatigue:=0.0) -> void:
	check(is_equal_approx(stamina.current,start.stamina-paid),action+" stamina mismatch")
	check(is_equal_approx(needs.nutrition,start.nutrition-paid*.01*factor),action+" nutrition mismatch")
	check(is_equal_approx(needs.hydration,start.hydration-paid*.03*factor),action+" hydration mismatch")
	check(is_equal_approx(needs.fatigue,start.fatigue+fatigue),action+" fatigue mismatch")

func run() -> void:
	var fixture:=Fixture.new(self)
	game=await fixture.boot()
	actor=game.player
	actions=actor.actor_context.actions
	needs=game.survival.needs
	stamina=actions.stamina
	actor.position=Vector2(-4000,800)
	await frames(3)
	needs.hydration=80
	needs.nutrition=80
	needs.fatigue=0
	var origin:=actor.position
	var start:=_before()
	await key(KEY_ALT,true)
	_cost(start,0,"stationary sprint")
	await key(KEY_D,true)
	await key(KEY_D,false)
	await key(KEY_ALT,false)
	var spent:=float(start.stamina)-stamina.current
	check(spent>0 and actor.position.x>origin.x,"Alt+D did not run and spend stamina")
	_cost(start,spent,"keyboard sprint")
	actions.set_physics_process(false)
	actions.cancel()
	_sprint_boundaries()
	_attacks()
	_defense(game.active_enemies[0])
	_nonphysical_transaction()
	_perks_and_food()
	await fixture.close()
	if failures.is_empty(): print("PASS survival exertion: tactical stamina, actual sprint movement, controlled/rejected actions, food, equipment and shared defense")
	quit(0 if failures.is_empty() else 1)

func _sprint_boundaries() -> void:
	var run_action:=Action.new()
	run_action.action_type=Action.ActionType.SPRINT
	run_action.params["held"]=true
	actions.try_action(run_action)
	actions.try_action(Action.move(Vector2.RIGHT,actor))
	for steps in [1,10]:
		stamina.current=stamina.maximum
		var start:=_before()
		for i in steps: actions.advance(.25/steps)
		_cost(start,2,"sprint in %d steps"%steps)
	var before:=_before()
	var gesture:=Action.melee(actor)
	gesture.params["weapon_gesture"]="begin"
	check(actions.try_action(gesture).accepted,"Could not start weapon hold")
	actions.advance(.2)
	gesture.params.weapon_gesture="cancel"
	actions.try_action(gesture)
	_cost(before,0,"cancelled hold while sprint was held")
	var buffs:=actor.get_node("BuffManager") as BuffManager
	check(buffs.apply_buff(Paralysis),"Paralysis setup failed")
	actions.advance(.2)
	check(not actions.try_action(Action.dodge(Vector2.UP,actor)).accepted,"Controlled dodge accepted")
	_cost(before,0,"paralyzed sprint")
	buffs.remove_status("paralysis")
	actions.cancel()

func _attacks() -> void:
	var attack:=Action.melee(actor)
	attack.direction=Vector2.RIGHT
	stamina.current=1
	var start:=_before()
	check(not actions.try_action(attack).accepted and not actions.try_action(Action.dodge(Vector2.RIGHT,actor)).accepted,"Exhausted action accepted")
	_cost(start,0,"exhausted attack and dodge")
	stamina.current=stamina.maximum
	start=_before()
	var notifications: Array[Dictionary]=[]
	var observe:=func(fact: Dictionary) -> void:
		if fact.kind=="physical_action_started" and fact.source=="player":
			notifications.append(_before())
	game.session.facts.committed.connect(observe)
	check(actions.try_action(attack).accepted,"Tactical attack rejected")
	_cost(start,12,"accepted attack",1,.2)
	check(notifications==[_before()],"Attack observers saw uncommitted needs")
	game.session.facts.committed.disconnect(observe)
	start=_before()
	check(actions.try_action(attack).reason=="buffered","Premature attack was not buffered")
	check(actions.try_action(Action.dodge(Vector2.UP,actor)).reason=="committed_attack","Dodge bypassed a committed windup")
	actions.interrupt(.5)
	actions.advance(.5)
	_cost(start,0,"interrupted action spent twice or refunded")
	actions.cancel()

func _defense(foe: Enemy) -> void:
	var store:=game.session.inventory
	check(store.receive("player","river_shield",1)==1 and store.equip("player",store.find_owned("player","river_shield")).accepted,"Failed to equip shield")
	foe.position=actor.position+Vector2(42,0)
	var guard:=Action.new()
	guard.action_type=Action.ActionType.GUARD
	guard.params["held"]=true
	guard.direction=Vector2.RIGHT
	var start:=_before()
	actions.try_action(guard)
	_cost(start,0,"held guard")
	actor.health_component.invincible=false
	var hit:=CombatExecutor.report_hit(foe,actor,10,actor.position,null,["melee"],"exertion.guard",20)
	check(hit.blocked,"Shield did not block a frontal hit")
	_cost(start,8,"successful block")
	stamina.current=1
	start=_before()
	actor.health_component.invincible=false
	hit=CombatExecutor.report_hit(foe,actor,10,actor.position,null,["melee"],"exertion.break",40)
	check(hit.guard_broken and stamina.current==0 and needs.hydration==start.hydration and needs.nutrition==start.nutrition,"Broken guard counted as a paid block")
	actions.cancel()
	stamina.current=stamina.maximum
	var other:=foe.actor_context.actions
	other.cancel()
	other.stamina.current=other.stamina.maximum
	var hydration:=other.needs.hydration
	var price:=other.dodge_cost()
	var endurance: int=foe.get_node("StatsComponent").effective_stat("endurance")
	var factor:=clampf(1-maxi(0,endurance-10)*.02,.7,1)
	foe.resolve_action(Action.dodge(Vector2.UP,foe))
	check(other.mode=="dodge" and is_equal_approx(other.needs.hydration,hydration-price*.03*factor),"Enemy did not pay its own exertion")
	check(needs.hydration==start.hydration,"Enemy exertion charged the player")

func _nonphysical_transaction() -> void:
	var use:=actor.actor_context.item_actions as ItemActionController
	var store:=game.session.inventory
	check(store.receive("player","venom_bottle",1)==1,"Missing throwable fixture")
	var before:=needs.serialize()
	var budget:=stamina.current
	check(use.begin("venom_bottle",false,Vector2.UP),"Throw rejected")
	use.advance(.5)
	check(stamina.current==budget-8 and needs.serialize()==before,"Item CastTransaction was mistaken for physical exertion")
	actions.cancel()

func _perks_and_food() -> void:
	var store:=game.session.inventory
	check(store.receive("player","river_boots",1)==1 and store.equip("player",store.find_owned("player","river_boots")).accepted,"Failed to equip boots")
	CombatExecutor.report_exp_bonus(actor,100)
	check(actor.mastery_manager.unlock_perk("field_lore"),"Could not learn field lore")
	check(store.receive("player","ration",1)==1,"Missing ration")
	game.survival.begin_eating("ration")
	actor.field_work.tick(2)
	actor.field_work.close_panel()
	var remaining:=needs.meal_remaining
	check(remaining>0 and actor.stats_component.effective_stat("endurance")==12,"Ration did not raise effective endurance")
	needs.hydration=20.1
	var start:=_before()
	check(actions.try_action(Action.dodge(Vector2.RIGHT,actor)).accepted,"Fed dodge refused")
	_cost(start,18,"boots, ration and field lore",.96*.85,.5*.96)
	check(needs.meal_remaining==remaining and is_equal_approx(ActorProgression.stamina_values(actor).needs_multiplier,.35),"Dodge renewed the meal or failed to cross the thirst threshold")
	actions.cancel()
	needs.hydration=.01
	needs.nutrition=.01
	check(actions.try_action(Action.dodge(Vector2.RIGHT,actor)).accepted and needs.hydration==0 and needs.nutrition==0,"Scarcity blocked a paid dodge or underflowed needs")

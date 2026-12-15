extends "res://tests/support/expedition_input_probe.gd"
## Stage two approaches only. No movement writes, AI commands or quiver changes after release.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const FRONT:="river.enemy.river_watch.2"
const EAST:="river.enemy.river_watch.3"
const WEST:="river.enemy.river_watch.1"
const FIRST:="river.enemy.river_archive.river_archive.1"
var fixture:=Fixture.new(self)
var alerts: Array[String]=[]
var shots:=0

func enter(region: String,point: Vector2,shield:=false) -> void:
	game=await fixture.boot()
	await fixture.travel(region)
	game.player.position=point
	if shield:
		var store:=game.session.inventory
		store.receive("player","river_shield",1)
		check(store.equip("player",store.find_owned("player","river_shield")).accepted,"No test shield")
	game.player.get_node("Camera2D").reset_smoothing()
	alerts.clear()
	game.session.facts.committed.connect(func(fact: Dictionary):
		if fact.kind=="territory_alarm":alerts.append(fact.source)
		if fact.kind=="physical_action_released" and fact.source==EAST:shots+=1)
	GameRuntime.instance.set_process(true)
	for foe in game.active_enemies:foe.process_mode=Node.PROCESS_MODE_INHERIT
	await frames(3)

func run() -> void:
	root.size=Vector2i(1152,648)
	await archive()
	await court()
	if failures.is_empty():print("PASS support lines: distant warning, peaceful withdrawal, lost sight, east post, paid volleys and break")
	quit(0 if failures.is_empty() else 1)

func archive() -> void:
	await enter("river_archive",Vector2(-440,450))
	var guard:=game.session.actor_for_id(FIRST) as Enemy
	var state:=guard.actor_context.awareness
	await move_axis(KEY_D,-175)
	await create_timer(.3).timeout
	var label:=game.ui._compass
	check(state and state.phase=="warning" and label.visible and label.text.contains("退开") and guard.position.distance_to(game.player.position)>260,"No distant warning before aggro")
	await capture("warning")
	await move_axis(KEY_A,-445)
	await create_timer(.32).timeout
	check(state.phase=="quiet" and label.text==ExpeditionUI.CARDINALS and alerts.is_empty(),"Early retreat failed to end warning")
	print("LINES archive withdrawal at ",game.player.position," hp=",game.player.health_component.hp," alarms=",alerts)
	await move_axis(KEY_D,-168)
	await create_timer(2.38).timeout
	check(alerts==[FIRST] and state.visible_target()==game.player,"Shelf approach alarmed hidden sentries or failed to provoke")
	await move_axis(KEY_A,-495)
	await move_axis(KEY_W,120)
	await create_timer(.35).timeout
	check(state.phase=="search" and not guard.can_see(game.player) and state.visible_target()==null,"Guard tracked player behind shelf")
	var seen:=state.last_seen
	await move_axis(KEY_W,-64)
	check(seen==state.last_seen,"Search inferred a new hidden waypoint")
	await capture("search")
	await create_timer(4.3).timeout
	check(state.phase=="quiet" and not state.last_seen.is_finite() and alerts==[FIRST],"Search did not expire locally")
	print("LINES archive search last=",seen," player=",game.player.position," guard=",guard.position," alarms=",alerts," hp=",game.player.health_component.hp)
	await fixture.close()

func court() -> void:
	await enter("river_watch",Vector2(320,-680),true)
	var shield:=game.session.actor_for_id(FRONT) as Enemy
	var archer:=game.session.actor_for_id(EAST) as Enemy
	var store:=game.session.inventory
	var arrows:=store.count(EAST,"arrow")
	await aim_world(archer.position)
	await pointer_button(MOUSE_BUTTON_RIGHT,true)
	var cue: Label
	for child in shield.get_children():
		if child.get_script()==preload("res://entities/enemy/enemy_character_status.gd"):
			cue=child.get("_label") as Label
	var formed:=false
	var held_at:=Vector2.INF
	var deadline:=Time.get_ticks_msec()+32000
	while Time.get_ticks_msec()<deadline and not game.player.health_component.is_dead and store.count(EAST,"arrow")>0:
		if not formed and cue and cue.visible and cue.text.contains("侧翼掩护") and shield.actor_context.actions.guarding and archer.character_brain.shot_lane_clear(game.player):
			formed=true
			held_at=shield.position
			await capture("support")
		await physics_frame
	check(formed,"No observable guard stance beside a clear line")
	check(arrows==8 and shots==8 and store.count(EAST,"arrow")==0 and store.count(WEST,"arrow")==8,"Volley or ammunition accounting diverged: "+str(shots))
	check(alerts==[FRONT] and not game.session.encounters.cover_position(shield.actor_context,game.player).is_finite(),"False or distant support after quiver emptied")
	# Once released from covering the archer, the guard may first use his
	# carried rag. Wait for the paid preparation and subsequent approach.
	var uid:=str(store.equipped(FRONT)[str(EquipmentData.SlotType.RIGHT_HAND)])
	var approach_deadline:=Time.get_ticks_msec()+6500
	while Time.get_ticks_msec()<approach_deadline and shield.position.distance_to(game.player.position)>=held_at.distance_to(game.player.position)-45:
		await physics_frame
	check(store.count(FRONT,"poison_rag")==0 and store.coating(uid)!=null,"Guard skipped or fabricated the carried coating")
	check(not shield.actor_context.actions.guarding and shield.position.distance_to(game.player.position)<held_at.distance_to(game.player.position)-40,"Guard did not resume pressure after last arrow")
	check(not game.player.health_component.is_dead and archer.health_component.hp==archer.health_component.max_hp and shield.health_component.hp==shield.health_component.max_hp,"Post or player died, or volley hit the guard")
	print("LINES watch held=",held_at," after=",shield.position," arrows=",arrows,"->",store.count(EAST,"arrow")," shots=",shots," hp=",game.player.health_component.hp," rag=",store.count(FRONT,"poison_rag")," alarms=",alerts)
	await capture("empty")
	await pointer_button(MOUSE_BUTTON_RIGHT,false)
	await fixture.close()

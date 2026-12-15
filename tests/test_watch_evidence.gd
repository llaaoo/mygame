extends SceneTree
## Controlled contracts. The separate watch_signal_input probe walks both approaches with AI.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const COURT:="river_watch"
const WEST:="river.enemy.river_watch.1"
const GUARD:="river.enemy.river_watch.2"
const EAST:="river.enemy.river_watch.3"
const PATROL:="river.enemy.river_watch.4"
var failures: Array[String]=[]

func _init() -> void: call_deferred("run")

func check(ok: bool,message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func run() -> void:
	var fixture:=Fixture.new(self)
	var game:=await fixture.boot(true,true)
	await fixture.travel(COURT)
	var store:=game.session.inventory
	var guard:=game.session.actor_for_id(GUARD) as Enemy
	var archer:=game.session.actor_for_id(EAST) as Enemy
	var west:=game.session.actor_for_id(WEST) as Enemy
	var patrol:=game.session.actor_for_id(PATROL) as Enemy
	game.player.position=Vector2(228,-680)
	for tick in 3:await physics_frame
	guard.actor_context.awareness.provoke(game.player.position)
	check(archer.actor_context.awareness.phase=="search" and west.actor_context.awareness.phase=="quiet","East alarm did not stay within the post")
	check(game.session.encounters.cover_position(guard.actor_context,game.player).is_finite(),"Armed east archer not covered")
	check(store.pay(EAST,{"arrow":8},true) and not game.session.encounters.cover_position(guard.actor_context,game.player).is_finite(),"Empty quiver still provides ranged support")

	var quest: ExplorationQuestData=game.quests.filter(func(q):return q.id=="river_bell_inquiry")[0]
	var roll:=game.catalog.fact("demo.watch.roll").definition as ExplorationDiscoveryData
	game.player.position=roll.pos
	check(not game.progress_service.discover(roll) and not quest.available(game.progress),"Guarded roll granted evidence")
	# Save the corpse and a separate pile where a new wall now stands.
	var east_wall:=Vector2(925,-525)
	var south_wall:=Vector2(-596,524)
	patrol.position=south_wall
	patrol.take_damage(1000)
	check(game.progress_service.discover(roll) and not game.progress_service.discover(roll),"Roll missing or duplicated")
	check(quest.stage(game.progress)==ExplorationQuestData.Stage.ACTIVE and not game.progress.claims.has("demo.watch.signal") and not game.progress.cleared.has(COURT),"Roll fabricated a completion")
	check(store.count("player","coin")==4,"Wrong roll reward")
	check(store.receive_into("player.pocket","cloth",1)==1,"Missing test cloth")
	var uid:=store.ready_uid("player","cloth")
	check(store.drop_item("player",uid,1,COURT,east_wall).accepted and store.drop_pack("player",COURT,south_wall+Vector2(100,0)),"Could not stage old drops")
	var pile:=store.locate(uid)
	guard.position=east_wall
	guard.health_component.hp-=5
	var hp:=guard.health_component.hp
	var west_pos:=west.position
	game.player.position=east_wall
	game._save_progress()
	await fixture.close()

	game=await fixture.boot(true,true)
	store=game.session.inventory
	var layout:=game.current_data.make_layout()
	guard=game.session.actor_for_id(GUARD) as Enemy
	check(game.region_id==COURT and game.player.position==layout.entry_offset,"Buried player not restored to safe entrance")
	check(guard and layout.is_walkable(guard.position) and guard.health_component.hp==hp and store.count(EAST,"arrow")==0,"Guard remained stuck or post refilled")
	check(game.session.actor_for_id(WEST).position==west_pos and not game.session.actor_for_id(PATROL),"Intact guard moved or dead patrol respawned")
	check(game.progress.claims.has(roll.id) and store.count("player","coin")==4 and not game.progress.claims.has("demo.watch.signal"),"Lead or payout changed on load")
	var corpse:=game.loot.corpses[PATROL] as GrayriverLootCorpse
	var points: Array[Vector2]=[corpse.position,store.ground_position(pile),store.dropped_pack_position("player.pack")]
	for point in points:
		check(layout.is_walkable(point),"Lost items inside wall at "+str(point))
	check(points[0].distance_to(south_wall)<80 and points[1].distance_to(east_wall)<80 and points[2].distance_to(south_wall+Vector2(100,0))<80,"Drop moved away from original site")
	game.player.position=points[0]
	check(game.loot.available(PATROL),"Uncovered corpse inaccessible")
	game.player.position=points[1]
	check(game.session.ground_available(game.player,pile) and store.locate(uid)==pile and store.item(uid).quantity==1,"Pile contents or interaction lost")
	game._save_progress()
	await fixture.close()
	game=await fixture.boot(true,true)
	store=game.session.inventory
	check(store.locate(uid)==pile and store.ground_position(pile)==points[1] and store.dropped_pack_position("player.pack")==points[2] and game.loot.corpses[PATROL].position==points[0],"Second load shifted recovered drops")
	await fixture.close()
	if failures.is_empty(): print("PASS watch evidence: local defense, optional lead, blocked old positions, stable drops and reentry")
	quit(0 if failures.is_empty() else 1)

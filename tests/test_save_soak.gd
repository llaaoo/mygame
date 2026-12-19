extends SceneTree
## The runner owns the isolated directory. Each invocation uses a new engine.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const EXPECTED:="user://soak_expected.dat"
const MERCHANT:=TownServices.MERCHANT
const ORDER:="town.fire_stone"
const STEP:=2.5
var game: GrayriverGame
var state: Dictionary={}
var failed:=false

func _init() -> void:call_deferred("run")

func check(ok: bool,message: String) -> void:
	if not ok:
		failed=true
		push_error(message)

func setup() -> void:
	var store:=game.session.inventory
	check(store.receive_into("player.pack","river_sabre",1)==1,"Missing weapon")
	var blade: String=store.entries("player.pack").back().uid
	check(store.set_properties(blade,{"coating":{"id":"fire_rag","expires_at":store.clock_seconds+45.0}}),"Missing coating")
	check(store.receive_into("player.pocket","venom_bottle",1)==1,"Missing throwable")
	store.receive("player","resin_sprayer",1)
	var bottle:=store.find_owned("player","resin_sprayer")
	check(store.spend_instance("player",bottle,"doses",1) and game.inventory_actions.drop(bottle,1).accepted,"Could not leave partial bottle")
	check(game.session.drop_pack("player"),"Could not drop pack")
	check(game.session.production.start(ORDER).accepted,"Failed to start real production")
	state={"changes":0,"start":store.clock_seconds,"point":game.player.position,"blade":blade,
		"bottle":bottle,"ground":store.locate(bottle),"pocket":store.entries("player.pocket"),
		"charcoal":store.count(MERCHANT,"charcoal"),"crystal":store.count(MERCHANT,"crystal"),
		"output":store.count(MERCHANT,"fire_stone"),"subscriptions":{}}

func verify(cycle: int,destination: String) -> void:
	var store:=game.session.inventory
	var ctx:=game.player.actor_context
	var home:=destination=="camp"
	check(game.session.region.id==destination,"Wrong region after travel or boot")
	check(not ctx.item_actions.busy() and ctx.actions.mode=="idle" and not ctx.spray.active and not game.player.skill_manager.combinations.is_busy(),"Transient preparation survived")
	check(game.session._ground_nodes.has(state.ground)==home and game.session._pack_nodes.has("player.pack")==home,"Wrong ground nodes mounted")
	check(store.entries("player.pocket")==state.pocket,"Throwable or pocket identity changed")
	check(store.locate(state.bottle)==state.ground and store.item(state.bottle).properties.doses==2,"Partial bottle moved or refilled")
	check(store.locate(state.blade)=="player.pack" and not store.is_attached("player.pack"),"Dropped weapon or pack lost")
	var elapsed:=cycle*STEP
	check(is_equal_approx(store.clock_seconds,state.start+elapsed),"Clock changed during save or travel")
	check((store.coating(state.blade)!=null)==(elapsed<45.0),"Coating expired early or refreshed")
	if elapsed<45.0:
		check(store.item(state.blade).properties.coating.expires_at==state.start+45.0,"Changed coating deadline")
	var done:=int(elapsed>=60.0)
	check(game.session.production.status(ORDER).scheduled==(done==0),"Wrong production deadline")
	check(store.count(MERCHANT,"charcoal")==state.charcoal-2*done and store.count(MERCHANT,"crystal")==state.crystal-done and store.count(MERCHANT,"fire_stone")==state.output+done,"Order lost or duplicated")
	# Travel freezes enemies before their first process frame. Give their
	# presentation controllers the same initial binding pass as on boot.
	for enemy in game.active_enemies:
		var visual:=enemy.get_node_or_null("EquipmentVisual") as ActorEquipmentVisual
		if visual and visual.animator:visual.animator.render(0.0)
	var runtime:=GameRuntime.instance
	var counts:=[runtime.get_simulation_runtime().entity_ticker_count(),runtime.combat_event_bus.get_listener_count(),game.session.facts.committed.get_connections().size()]
	if not state.subscriptions.has(destination):state.subscriptions[destination]=counts
	check(counts==state.subscriptions[destination],"Subscription drift in %s: %s vs %s"%[destination,counts,state.subscriptions[destination]])

func run() -> void:
	var args:=OS.get_cmdline_user_args()
	if OS.get_environment("GRAYRIVER_SAVE_SOAK")!="1" or args.size()!=1 or not args[0].is_valid_int():
		push_error("Use tools/run_tests.py --tests save_soak with an isolated slot")
		quit(1)
		return
	var cycle:=int(args[0])
	if cycle>0:
		var previous:=FileAccess.open(EXPECTED,FileAccess.READ)
		if previous:state=previous.get_var(false)
		if state.get("cycle",-1)!=cycle-1:
			push_error("Missing predecessor sample")
			quit(1)
			return
	var fixture:=Fixture.new(self)
	var start:=Time.get_ticks_usec()
	game=await fixture.boot(true,true)
	var sample:={"cycle":cycle,"boot_ms":(Time.get_ticks_usec()-start)/1000.0,"travel_ms":[]}
	if cycle==0:setup()
	else:check(SaveManager.instance.last_read.status==SaveRepository.Status.VALID,"Boot fell back or missed the main file")
	verify(maxi(0,cycle-1),"camp")
	if cycle>0:
		GameRuntime.instance.get_simulation_runtime().tick(STEP)
		verify(cycle,"camp")
		if cycle<=25:
			for destination in ["river_inn","camp","river_inn","camp"]:
				var previous_root: WeakRef=weakref(game.region_root)
				start=Time.get_ticks_usec()
				await fixture.travel(destination,state.point if destination=="camp" else Vector2.INF)
				sample.travel_ms.append((Time.get_ticks_usec()-start)/1000.0)
				check(previous_root.get_ref()==null,"Previous region still alive")
				verify(cycle,destination)
				state.changes+=1
	var actions:=game.player.actor_context.item_actions
	if cycle<30:
		game.ui.close_modal()
		check(actions.begin("venom_bottle",true,Vector2.RIGHT) and actions.aiming,"Could not save mid-aim: "+actions.last_reason)
	else:
		check(game.session.recover_pack("player","player.pack"),"Could not recover original pack")
		check(game.inventory_actions.take(state.ground,state.bottle,1).accepted and game.session.inventory.item(state.bottle).properties.doses==2,"Could not take original partial bottle")
	start=Time.get_ticks_usec()
	check(SaveManager.instance.save_game(3),"Save rejected")
	sample.save_ms=(Time.get_ticks_usec()-start)/1000.0
	start=Time.get_ticks_usec()
	check(SaveManager.instance.read_slot(3).status==SaveRepository.Status.VALID,"Fresh primary rejected")
	sample.read_ms=(Time.get_ticks_usec()-start)/1000.0
	sample.bytes=FileAccess.get_file_as_bytes("user://save_3.sav").size()
	sample.nodes=get_node_count()
	sample.memory_bytes=OS.get_static_memory_usage()
	sample.changes=state.changes
	sample.subscriptions=state.subscriptions
	state.cycle=cycle
	var expected:=FileAccess.open(EXPECTED,FileAccess.WRITE)
	expected.store_var(state)
	expected.close()
	await fixture.close()
	if not failed:print("SAVE_SAMPLE "+JSON.stringify(sample))
	quit(1 if failed else 0)

extends SceneTree
## Controlled stock, positions and clock. Use the mounted Grayriver stations,
## actual work submission, physical inventory and campaign save on both boots.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const SOUP_REST:="sleep:1:broth"
var failures: Array[String]=[]
var game: GrayriverGame
var store: InventoryService
var work: PlayerFieldWork

func _init() -> void: call_deferred("run")

func check(ok: bool,message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func station(id: String) -> ExplorationInteractable:
	for node in game.region_root.get_children():
		if node.has_meta("survival_station") and node.get_meta("survival_station").id==id: return node
		if node.get_meta("survival_field_rest","")==id: return node
		if id=="campfire" and node.get_meta("survival_rest",false): return node
	check(false,"Missing station: "+id)
	return null

func select_method(site: ExplorationInteractable,id: String) -> bool:
	if not site: return false
	work.close_panel()
	game.player.global_position=site.global_position
	site.callback.call()
	for i in work.methods.size():
		if work.methods[i].id==id:
			work.selected=i
			return true
	check(false,"Missing field work method: "+id)
	return false

func begin(site: ExplorationInteractable,id: String,costs: Dictionary) -> bool:
	if not select_method(site,id): return false
	var method:=work.methods[work.selected]
	check(method.material_costs==costs,"Wrong quote for %s: %s"%[id,method.material_costs])
	var reason:=work.reason_for(method)
	var started:=work.start_selected()
	check(started,"Could not start %s: %s"%[id,reason])
	return started

func amount(id: String) -> int:
	return store.count("player",id)

func check_stove(stove: ExplorationInteractable) -> void:
	# A partial stack survives a two-loaf batch. Only using the entire stack
	# can make room for the output. Fill actual slots without altering capacity.
	store.receive("player","grain",3)
	store.receive("player","charcoal",8)
	for bag in store.actor_containers("player"):
		store.receive_into(bag,"water_sprayer",store.space(bag,"water_sprayer"))
	var before:=store.snapshot_owners(["player"])
	if select_method(stove,"cook:ration:2"):
		check(not work.reason_for(work.methods[work.selected]).is_empty() and not work.start_selected(),"No room for both loaves but preview allowed the work")
		check(before==store.snapshot_owners(["player"]),"Blocked batch mutated inventory or UID counter")
	check(store.pay("player",{"grain":1}),"Could not set up exact two-grain stack")
	if begin(stove,"cook:ration:2",{"grain":2}):
		var uid:=store.find_owned("player","grain")
		check(store.pay("player",{"grain":2}) and store.receive("player","grain",2)==2 and uid!=store.find_owned("player","grain"),"Grain replacement fixture failed")
		before=store.snapshot_owners(["player"])
		work.tick(10)
		check(not work.is_busy() and before==store.snapshot_owners(["player"]),"Batch substituted a different grain stack or charged on rejection")
	if begin(stove,"cook:ration:2",{"grain":2}):
		work.tick(10)
		check(amount("grain")==0 and amount("ration")==2 and amount("charcoal")==8,"Lit stove failed to reuse the spent grain slot for two loaves")
	for bag in store.actor_containers("player"):
		store.remove_from(bag,"water_sprayer",store.count_in(bag,"water_sprayer"))

func build_outpost() -> ExplorationInteractable:
	for note in game.current_data.discoveries:
		if note.id=="survival.drain_recipe":
			game.player.position=note.pos
			check(game.progress_service.discover(note),"Could not learn the field soup recipe")
	for enemy in game.active_enemies.duplicate():
		if enemy.get_meta("frontier_group","")=="road":
			enemy.rewards_enabled=false
			enemy.take_damage(1000)
	var post:=station("river.outpost")
	if begin(post,"build_outpost",{"charcoal":2,"grain":2}): work.tick(10)
	check(game.progress.claims.has("river.outpost"),"Actual construction did not open field cooking and rest")
	return post

func check_pot(pot: ExplorationInteractable) -> void:
	if not pot: return
	store.receive("player","grain",4)
	store.receive("player","dirty_water",4)
	var fuel:=amount("charcoal")
	var bread:=amount("ration")
	if begin(pot,"cook:ration:2",{"grain":2,"charcoal":1}):
		work.tick(10)
		check(amount("ration")==bread+2 and amount("grain")==2 and amount("charcoal")==fuel-1,"Cold batch did not share exactly one fuel")
	if begin(pot,"cook:purify:2",{"dirty_water":2,"charcoal":3}):
		work.tick(10)
		check(amount("dirty_water")==2 and amount("clean_water")==2 and amount("charcoal")==fuel-4,"Two filters and one fuel were not charged at a cold pot")
	var spec: SurvivalStationData=pot.get_meta("survival_station")
	var heat:=SurfaceManager.cell_at(pot.global_position+spec.heat_offset)
	var surfaces:=SurfaceManager.instance
	surfaces.apply_tags(heat,["fire"],"ignite kindling")
	if begin(pot,"cook:ration:2",{"grain":2}):
		var before:=store.snapshot_owners(["player"])
		surfaces.apply_tags(heat,["water"],"quench")
		work.tick(10)
		check(not work.is_busy() and before==store.snapshot_owners(["player"]),"Lost fire charged ingredients or extra fuel")
	surfaces.force_set_surface(heat,"burning",20)
	if begin(pot,"cook:ration:2",{"grain":2}):
		work.tick(10)
		check(amount("ration")==bread+4 and amount("grain")==0 and amount("charcoal")==fuel-4,"Live fire did not replace fuel for the whole batch")
	if begin(pot,"cook:purify:2",{"dirty_water":2,"charcoal":2}):
		work.tick(10)
		check(amount("dirty_water")==0 and amount("clean_water")==4 and amount("charcoal")==fuel-6,"Borrowed heat waived filters or charged extra fuel")
	surfaces.apply_tags(heat,["water"],"quench")

func check_rest(camp: ExplorationInteractable,post: ExplorationInteractable) -> void:
	var needs:=game.survival.needs
	var buffs:=game.player.get_node("BuffManager") as BuffManager
	var bread:=amount("ration")
	var water:=amount("clean_water")
	var clock:=store.clock_seconds
	var hour:=game.session.production.seconds_per_hour
	var endurance:=game.player.stats_component.effective_stat("endurance")
	var uid:=store.find_owned("player","broth")
	needs.nutrition=0
	needs.hydration=0
	needs.fatigue=70
	var cell:=SurfaceManager.cell_at(camp.global_position)
	var surfaces:=SurfaceManager.instance
	surfaces.force_set_surface(cell,"poisoned",180)
	if select_method(camp,SOUP_REST):
		check(not work.start_selected() and "地面" in work.reason_for(work.methods[work.selected]),"Unsafe ground allowed time skip before the first tick of poison")
	surfaces.force_set_surface(cell,"dry",0)
	buffs.apply_buff(load("res://gameplay/abilities/data/poison.tres"))
	if select_method(camp,SOUP_REST): check(not work.start_selected(),"Poisoned player could sleep with soup")
	buffs.remove_status("poison")
	if begin(camp,SOUP_REST,{"broth":1}):
		work.tick(.5)
		game.player.position+=Vector2(20,0)
		work.tick(10)
		check(not work.is_busy() and store.clock_seconds==clock and amount("broth")==2 and needs.meal.is_empty(),"Interrupted rest advanced time, consumed soup or granted its effects")
	if begin(camp,SOUP_REST,{"broth":1}):
		work.tick(10)
		check(is_equal_approx(store.clock_seconds-clock,hour) and amount("broth")==1 and store.find_owned("player","broth")==uid,"Town soup rest failed to spend one bowl and one hour")
		check(is_equal_approx(needs.nutrition,35) and is_equal_approx(needs.hydration,20) and is_equal_approx(needs.fatigue,47),"Soup did not provide its actual nutrition, water and extra fatigue reduction after rest")
		check(needs.meal=="broth" and is_equal_approx(needs.meal_remaining,240) and game.player.stats_component.effective_stat("endurance")==endurance+3,"Town rest aged or omitted the soup buff")
	if begin(post,SOUP_REST,{"broth":1}):
		var guard:=game.active_enemies[0] as Enemy
		var origin:=guard.position
		guard.position=post.position+Vector2(50,0)
		check(game.has_hostiles_near(post.position),"No hostile present in interruption fixture")
		work.tick(10)
		guard.position=origin
		check(not work.is_busy() and is_equal_approx(store.clock_seconds-clock,hour) and amount("broth")==1,"Nearby enemy did not stop the outpost rest")
	if begin(post,SOUP_REST,{"broth":1}):
		work.tick(10)
		check(is_equal_approx(store.clock_seconds-clock,2*hour) and amount("broth")==0 and store.item(uid)==null,"Outpost short rest did not consume the remaining physical bowl")
		check(is_equal_approx(needs.meal_remaining,240) and game.player.stats_component.effective_stat("endurance")==endurance+3,"Outpost meal stacked or expired during time skip")
	check(amount("ration")==bread and amount("clean_water")==water,"Soup rest silently charged bread or water")

func _interrupt_on_time_advance(fact: Dictionary) -> void:
	if fact.kind=="time_advanced": game.player.take_damage(10000)
	if fact.kind=="field_work_completed": check(false,"Reported successful rest after defeat")

func run() -> void:
	var fixture:=Fixture.new(self)
	game=await fixture.boot(true,true)
	store=game.session.inventory
	work=game.player.field_work
	var stove:=station("river.stove")
	check_stove(stove)
	var post:=build_outpost()
	check_pot(station("river.outpost_pot"))
	for i in 2:
		if begin(stove,"cook:broth",{"ration":1,"herb":1,"clean_water":1}): work.tick(10)
	check(amount("broth")==2,"Could not turn field provisions into soup at the town stove")
	check_rest(station("campfire"),post)
	GameRuntime.instance.get_simulation_runtime().tick(17)
	var remaining:=game.survival.needs.meal_remaining
	var bread:=store.find_owned("player","ration")
	check(is_equal_approx(remaining,223),"Soup clock did not advance after waking")
	game._save_progress()
	await fixture.close()
	fixture=Fixture.new(self)
	game=await fixture.boot(true,true)
	store=game.session.inventory
	var needs:=game.survival.needs
	check(needs.meal=="broth" and is_equal_approx(needs.meal_remaining,remaining),"Cold reentry lost or refreshed the meal")
	check(store.find_owned("player","ration")==bread and amount("broth")==0 and amount("clean_water")==2 and amount("ration")==4,"Cold reentry refunded soup or changed provisions")
	check(not game.player.field_work.is_busy() and game.progress.claims.has("river.outpost") and station("river.outpost_pot")!=null,"Reentry lost the real outpost or resumed transient work")
	work=game.player.field_work
	store.receive("player","broth",1)
	var clock:=store.clock_seconds
	if begin(station("campfire"),SOUP_REST,{"broth":1}):
		game.session.facts.committed.connect(_interrupt_on_time_advance)
		work.tick(10)
		game.session.facts.committed.disconnect(_interrupt_on_time_advance)
		check(game.player.health_component.is_dead and game.player.health_component.hp==0 and needs.meal_remaining<remaining,"Defeat during a time skip still granted wake-up benefits")
		check(not work.is_busy() and amount("broth")==0 and store.clock_seconds>clock,"Defeat refunded the completed time skip")
	await fixture.close()
	if failures.is_empty(): print("PASS survival fieldcraft: physical batches, fuel, filters, source loss, full bags, safe soup rest and cold reentry")
	quit(0 if failures.is_empty() else 1)

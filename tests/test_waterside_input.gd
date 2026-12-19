extends "res://tests/support/input_scene_probe.gd"
## Actual station inputs. Control position, surface changes and work time independently.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
var completed: Array[String]=[]

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func _record(fact: Dictionary) -> void:
	if fact.kind=="field_work_completed" and fact.data.get("site")=="river.well":
		completed.append(fact.data.method)

func _selected(id: String) -> bool:
	var work:=game.player.field_work
	return work.panel.visible and work.selected<work.methods.size() and work.methods[work.selected].id==id

func _station(id: String) -> ExplorationInteractable:
	for node in game.region_root.get_children():
		if id=="campfire" and node.get_meta("survival_rest",false): return node
		if node.has_meta("survival_station") and node.get_meta("survival_station").id==id:
			return node
	return null

func _kitchen_and_rest() -> void:
	var actor:=game.player
	var store:=game.session.inventory
	var work:=actor.field_work
	var panel:=work.panel
	var stove:=_station("river.stove")
	var fire:=_station("campfire")
	if not stove or not fire:
		check(false,"Missing stove or campfire")
		return
	check(store.receive("player","grain",2)==2,"No space for cooking fixture")
	actor.global_position=stove.global_position+Vector2(0,45)
	actor.get_node("Camera2D").reset_smoothing()
	await frames(8)
	await tap(KEY_F)
	for i in 3: await tap(KEY_C)
	check(_selected("cook:broth") and panel.start_button.disabled and "下游湿地" in panel._reason.text,"Locked recipe did not point to the Grayriver discovery")
	await tap(KEY_C)
	check(_selected("cook:ration:2") and "×2" in panel._summary.text and not panel.start_button.disabled,"Double batch was not selectable")
	await capture("batch-cooking")
	await point_click(panel.start_button.get_global_rect().get_center())
	work.tick(6)
	check(store.count("player","ration")==2 and store.count("player","grain")==0,"Clicking batch did not actually bake two loaves")
	check(store.receive("player","broth",1)==1,"No space for soup fixture")
	actor.global_position=fire.global_position+Vector2(0,45)
	actor.get_node("Camera2D").reset_smoothing()
	await frames(8)
	await tap(KEY_F)
	await point_click(panel.previous_button.get_global_rect().get_center())
	check(_selected("sleep:1:broth") and not panel.start_button.disabled and "炖汤" in panel._cost.text,"Previous method did not select soup rest")
	await capture("soup-rest")
	await tap(KEY_F)
	work.tick(4)
	await frames()
	check(store.count("player","broth")==0 and store.count("player","ration")==2 and game.survival.needs.meal=="broth","F failed to rest on soup alone")

func run() -> void:
	root.content_scale_size=Vector2i(960,540)
	root.size=root.content_scale_size
	var fixture:=Fixture.new(self)
	game=await fixture.boot()
	game.session.set_process(false)
	var well:=_station("river.well")
	if not well:
		check(false,"Missing town well")
		await fixture.close()
		quit(1)
		return
	var actor:=game.player
	var store:=game.session.inventory
	var work:=actor.field_work
	var panel:=work.panel
	var needs:=game.survival.needs
	var buffs:=actor.get_node("BuffManager") as BuffManager
	var surfaces:=SurfaceManager.instance
	var cell:=SurfaceManager.cell_at(well.global_position)
	actor.global_position=well.global_position+Vector2(0,60)
	actor.get_node("Camera2D").reset_smoothing()
	await frames(8)
	check(SurfaceManager.cell_at(actor.global_position)!=cell,"Standing in the test water would confound drinking with surface contact")
	check(store.receive_into("player.pack","dirty_water",1)==1,"Missing packed water fixture")
	var packed:=store.entries("player.pack")
	needs.hydration=10
	var practice:=float(game.session.proficiency.get("crafting",0))
	game.session.facts.committed.connect(_record)

	await tap(KEY_F)
	check(_selected("fill:clean_water:3"),"F did not offer the actual remaining water capacity first")
	await point_click(panel.selector.get_global_rect().get_center())
	check(_selected("drink:clean_water") and "就地饮水" in panel._summary.text,"Mouse next did not show the clean drink")
	check(root.get_visible_rect().encloses(panel._panel.get_global_rect()) and panel._panel.get_global_rect().encloses(panel.start_button.get_global_rect()),"Small window clipped the drink or its start button")
	await capture("waterside-drink")
	await point_click(panel.start_button.get_global_rect().get_center())
	work.tick(.4)
	check(ActorPresentationSnapshot.capture(actor).state=="use","Drinking did not show the item-use animation")
	check(work.is_busy() and needs.hydration==10 and needs.water_remaining==0,"Drink applied before preparation ended")
	await tap(KEY_ESCAPE)
	check(not work.is_busy() and not panel.visible and needs.hydration==10 and completed.is_empty(),"Esc completed the drink")

	# A fresh drink cannot become a dirty drink or a carried item during preparation.
	for state in ["frozen","poisoned"]:
		await tap(KEY_F)
		await tap(KEY_C)
		await tap(KEY_F)
		check(work.is_busy() and _selected("drink:clean_water"),"Could not begin drinking before "+state)
		surfaces.force_set_surface(cell,state,20)
		work.tick(2)
		check(not work.is_busy() and needs.hydration==10 and needs.water_remaining==0 and not buffs.has_buff("poison"),"Invalidated well still applied a drink after "+state)
		check(completed.is_empty() and store.entries("player.pack")==packed and store.count("player","clean_water")==0,"Interrupted drink changed supplies or emitted success")
		if panel.visible: await tap(KEY_ESCAPE)
		surfaces.force_set_surface(cell,"dry",0)

	await tap(KEY_F)
	await tap(KEY_C)
	await tap(KEY_C)
	check(_selected("fill_one:clean_water:3") and not panel.start_button.disabled,"Single-serving fill missing")
	await tap(KEY_F)
	check(ActorPresentationSnapshot.capture(actor).state=="work_gather","Single fill did not show gathering")
	work.tick(2)
	check(store.count("player","clean_water")==1 and store.entries("player.pack")==packed and needs.hydration==10,"Single fill drank, replaced or filled extra water")
	var uid:=store.clean_pocket_uid("player","clean_water")
	await tap(KEY_F)
	check(_selected("fill:clean_water:2"),"Refill ignored partial stock")
	await tap(KEY_F)
	work.tick(2)
	check(store.count("player","clean_water")==3 and store.item(uid)!=null and store.entries("player.pack")==packed,"Refill lost an existing stack or exceeded shared capacity")
	var full:=store.snapshot_owners(["player"])

	await tap(KEY_F)
	check(panel.start_button.disabled,"Full waterskin still allowed filling")
	await tap(KEY_C)
	check(_selected("drink:clean_water") and not panel.start_button.disabled,"Full waterskin blocked drinking")
	await tap(KEY_F)
	work.tick(2)
	check(needs.hydration==50 and is_equal_approx(needs.water_remaining,120) and not buffs.has_buff("poison"),"Clean well did not give the normal water effect")
	check(store.snapshot_owners(["player"])==full,"Direct drink consumed or generated inventory water")

	buffs.tick(10)
	var remaining:=needs.water_remaining
	surfaces.force_set_surface(cell,"poisoned",20)
	await tap(KEY_F)
	await tap(KEY_C)
	check(_selected("drink:dirty_water") and "中毒" in panel._summary.text and not panel.start_button.disabled,"Contaminated drink hid the poison risk")
	await capture("waterside-poison")
	await tap(KEY_F)
	work.tick(2)
	check(needs.hydration==75 and buffs.has_buff("poison") and is_equal_approx(needs.water_remaining,remaining),"Dirty water skipped poison, gave clean recovery or failed to hydrate")
	check(store.snapshot_owners(["player"])==full and completed==["fill_one:clean_water:3","fill:clean_water:2","drink:clean_water","drink:dirty_water"],"Wrong well costs or duplicate/missing completion")
	game.session.facts.committed.disconnect(_record)
	check(game.session.proficiency.get("crafting",0)==practice,"Free water access gave crafting practice")
	surfaces.force_set_surface(cell,"dry",0)
	buffs.remove_status("poison")
	await _kitchen_and_rest()
	await fixture.close()
	if failures.is_empty():print("PASS waterside input: actual F/C, mouse and Esc at the well, small viewport, single fill, full mixed bag, frozen or contaminated source, clean recovery and poison")
	quit(0 if failures.is_empty() else 1)

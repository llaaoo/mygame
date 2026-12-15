extends "res://tests/support/input_scene_probe.gd"
## Two identical blades, a nearly full pack, one supplied fang and real input.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const SHOP:=TownServices.MERCHANT
var receipts: Array[Dictionary]=[]

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func action(id: String,uid: String,path: String="") -> Dictionary:
	var target:={"ui_action":id,"item_uid":uid,"actor_id":SHOP}
	if not path.is_empty():target.refit_path=path
	return target

func run() -> void:
	root.content_scale_size=Vector2i(960,540)
	root.size=root.content_scale_size
	var fixture:=Fixture.new(self)
	game=await fixture.boot(true)
	var store:=game.session.inventory
	store.receive("player","river_sabre",2)
	var blades:=store.entries("player.pack").filter(func(row):return row.definition=="river_sabre")
	var worn: String=blades[0].uid
	var spare: String=blades[1].uid
	store.receive("player","coin",18)
	store.receive("player","metal_scrap",1)
	store.receive(SHOP,"beast_fang",1)
	var expiry:=store.clock_seconds+180
	store.set_properties(worn,{"coating":{"id":"fire_rag","expires_at":expiry}})
	var purse:=store.count(SHOP,"coin")
	var scrap:=store.count(SHOP,"metal_scrap")
	var actor:=game.player
	actor.position=game.session.actor_for_id(SHOP).position+Vector2(-35,0)
	actor.get_node("Camera2D").reset_smoothing()
	GameRuntime.instance.set_process(true)
	for enemy in game.active_enemies:enemy.process_mode=Node.PROCESS_MODE_INHERIT
	game.session.facts.committed.connect(func(fact: Dictionary):
		if fact.kind=="equipment_upgraded":
			receipts.append(fact.data)
			check(store.count(SHOP,"beast_fang")==0 and store.count(SHOP,"coin")==purse+4 and store.locate(worn)=="player.gear","Observer saw partial refit"))
	await frames(8)
	await tap(KEY_F)
	await click("交易与整修")
	await click_identity(action("market_item",worn))
	await click_identity(action("equip",worn))
	check(store.locate(worn)=="player.gear","Equipped wrong blade")
	await click_identity(action("market_item",spare))
	await click_identity(action("dismantle",spare))
	await capture("salvage")
	await click_identity(action("cancel_refit",spare))
	check(store.locate(spare)=="player.pack" and store.count("player","metal_scrap")==1,"Cancel destroyed the spare")
	await click_identity(action("dismantle",spare))
	await click_identity(action("confirm_refit",spare))
	check(not store.item(spare) and store.count("player","metal_scrap")==3,"Salvage did not pay out exactly once")
	store.receive("player","river_coat",40)
	await create_timer(.4).timeout
	await click_identity(action("market_item",worn))
	check(button_by_identity(action("unequip",worn)).disabled,"Full pack advertised unequip")
	var screen:=game.town_services._screen
	var counter=screen.get_meta("refits")
	var first: Dictionary=counter.quote(worn,"control")
	check(first.buy=={"beast_fang":1} and first.own=={"metal_scrap":2} and first.total==9,"Incorrect supplement quote")
	await click_identity(action("refit",worn,"control"))
	var confirm:=button_by_identity(action("confirm_refit",worn))
	check(confirm and (screen.detail.get_parent() as Control).get_global_rect().encloses(confirm.get_global_rect()),"Narrow screen clipped confirmation")
	await capture("control")
	await click_identity(action("cancel_refit",worn))
	check(store.count("player","coin")==18 and store.count(SHOP,"beast_fang")==1 and receipts.is_empty(),"Cancelled job charged materials")
	await click_identity(action("refit",worn,"control"))
	store.pay(SHOP,{"beast_fang":1})
	var before:=store.snapshot()
	check(not counter.commit(first).accepted and store.snapshot()==before,"Stale job bought a missing fang")
	await create_timer(.4).timeout
	check(button_by_identity(action("refit",worn,"control")).disabled,"Missing stock remained active")
	store.receive(SHOP,"beast_fang",1)
	await create_timer(.4).timeout
	check(not counter.commit(first).accepted,"Identical replacement revived stale quote")
	var current: Dictionary=counter.quote(worn,"control")
	var clock:=store.clock_seconds
	await click_identity(action("refit",worn,"control"))
	await click_identity(action("confirm_refit",worn))
	check(clock<store.clock_seconds and not paused and receipts.size()==1 and receipts[0].purchase==4,"Lost receipt or simulation")
	check(store.count("player","coin")==9 and store.count("player","metal_scrap")==1 and store.count(SHOP,"metal_scrap")==scrap and store.count(SHOP,"coin")==purse+4,"Bill diverged from consumed amounts")
	check(store.item(worn).properties.coating.expires_at==expiry and store.locate(worn)=="player.gear","Refit reset coating or removed equipped blade")
	check(game.player.actor_context.actions.equipment_value("impact_bonus")==6 and is_equal_approx(game.player.actor_context.actions.equipment_value("weapon_stamina_cost"),.04),"Equipped refit failed to update combat")
	check(not counter.commit(current).accepted and receipts.size()==1,"Duplicate confirmation consumed another level")
	await tap(KEY_ESCAPE)
	await tap(KEY_F5)
	await fixture.close()
	game=await fixture.boot(true)
	store=game.session.inventory
	check(store.locate(worn)=="player.gear" and store.item(worn).properties.upgrade_path=="control" and store.item(worn).properties.coating.expires_at==expiry and not store.item(spare),"Reload changed coating or restored dismantled blade")
	check(store.count("player","coin")==9 and store.count(SHOP,"coin")==purse+4 and store.count(SHOP,"beast_fang")==0,"Reload restored shop inputs")
	await fixture.close()
	if failures.is_empty():print("PASS refit: cancel and dismantle, full pack, stale and replaced supplies, 5 fee + 4 stock, live combat, coating and reentry")
	quit(0 if failures.is_empty() else 1)

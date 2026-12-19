extends "res://tests/support/input_scene_probe.gd"
## Isolated shop stock and controlled clock, actual keyboard and pointer events.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const SHOP:=TownServices.MERCHANT
const ORDER:="town.hide_bindings"
var fixture:=Fixture.new(self)

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func talk(topic: String) -> void:
	var npc:=game.session.actor_for_id(SHOP) as ServiceNPC
	game.player.position=npc.position+Vector2.LEFT*35
	await frames()
	await tap(KEY_F)
	await click_identity({"ui_action":"npc_topic","actor_id":SHOP,"topic":topic})

func shown(text: String) -> bool:
	for node in root.find_children("*","Label",true,false):
		if node.is_visible_in_tree() and text in node.text:return true
	return false

func run() -> void:
	root.size=Vector2i(960,600)
	game=await fixture.boot(true)
	var store:=game.session.inventory
	var domain:=game.session.conversations
	var production:=game.session.production
	var profile:=domain.catalog.profile(SHOP)
	var copy:=profile.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as NpcProfile
	check(copy.validation_errors().is_empty(),"Invalid baseline merchant")
	for id in ["unknown","town.arrows"]:
		copy.topic("hides").supply_order_id=id
		check(not copy.validation_errors().is_empty(),"Invalid or unrelated order accepted: "+id)
	check(profile.topic("hides").supply_order_id==ORDER,"Shared definition mutated")
	game.session.fieldcraft.learn("player","skinning")
	game.session.fieldcraft.learn("player","gland_work")
	check(store.receive("player","beast_hide",1)==1 and store.receive_into("player.pack","ash",1)==1,"Missing hunt stock")
	check(store.pay(SHOP,{"cloth":store.count(SHOP,"cloth")}),"Could not exhaust shelf")
	var coins:=store.count("player","coin")
	var purse:=store.count(SHOP,"coin")
	var before:=store.snapshot()
	await talk("glands")
	check(shown("店制浓缩毒剂 ×1") and shown("苦叶 ×1"),"Gland order did not show live recipe")
	await click_identity({"ui_action":"favor_production","order_id":"town.gland_venom"})
	check(shown("浓缩毒剂    /") and not production.status("town.gland_venom").scheduled,"Inspecting gland order picked another row or scheduled it")
	var toggle:=button_by_identity({"ui_action":"toggle_order","order_id":"town.gland_venom"})
	var list:=toggle.find_parent("List") as ScrollContainer
	check(list.get_global_rect().encloses(toggle.get_global_rect()),"Deep-linked job button outside visible viewport")
	await tap(KEY_ESCAPE)
	check(not is_instance_valid(game.ui.modal),"Escape did not close the workshop")
	await talk("hides")
	check(shown("店制布料 ×2") and shown("完整兽皮 ×1") and store.snapshot()==before,"Preview mutated stock")
	var npc:=game.session.actor_for_id(SHOP) as ServiceNPC
	var clock:=npc.hour_query
	npc.hour_query=func():return 2.0
	await create_timer(.45).timeout
	var link:=button_by_identity({"ui_action":"favor_production","order_id":ORDER})
	check(link.disabled and not link.tooltip_text.is_empty(),"Off-duty merchant offered production")
	await _click_button(link)
	check(not production.status(ORDER).scheduled and is_instance_valid(link),"Disabled link left conversation")
	npc.hour_query=clock
	await create_timer(.45).timeout
	check(not link.disabled,"Service failed to reopen after shift resumed")
	await click("接受委托")
	await click("交付物资并领取报酬")
	check(domain.favor_state(SHOP,"hides")=="waiting" and store.count("player","coin")==coins+6 and store.count(SHOP,"coin")==purse-6,"Wrong first delivery budget")
	check(store.count("player","beast_hide")==0 and store.count(SHOP,"beast_hide")==1 and shown("店缺铭刻灰 ×1"),"Delivery failed to update the exact shortage")
	var guide:=game.guidance.journey
	check("铭刻灰" in guide._cloth_market().title and guide._cloth_market().navigate,"Held ash missing from resupply guidance")
	check(game.session.drop_pack("player"),"Could not set down pack")
	check(store.find_owned("player","ash").is_empty() and not guide._cloth_market().navigate,"Detached pack counted as available ash")
	check(game.session.recover_pack("player","player.pack"),"Could not recover supplies")
	var journal:=domain.favor_entries()
	check(journal.size()==1 and "等待下批" in journal[0].subtitle and "店缺铭刻灰" in journal[0].text,"Journal lost order or confused the two clocks")
	await tap(KEY_TAB)
	var focus:=root.gui_get_focus_owner()
	await create_timer(.4).timeout
	check(is_instance_valid(focus) and focus==root.gui_get_focus_owner(),"Conversation refresh lost keyboard focus")
	await capture("01-favor-shortage")
	await click_identity({"ui_action":"favor_production","order_id":ORDER})
	check(shown("布料    /") and not production.status(ORDER).scheduled,"Cooldown blocked workshop or inspecting started it")
	await click_identity({"ui_action":"toggle_order","order_id":ORDER})
	check(production.status(ORDER).blocked and not production.status("town.frost_salt").scheduled,"Wrong job or free ingredients")
	store.clock_seconds+=125
	production.advance()
	check(store.count(SHOP,"cloth")==0 and store.count(SHOP,"beast_hide")==1,"Missed material still credited time")
	await click("前往出售 · 铭刻灰")
	var ash:=store.find_owned("player","ash")
	var proceeds:=game.town_services.price(ash,false)
	await click_identity({"ui_action":"sell_item","item_uid":ash})
	check(store.count(SHOP,"ash")==1 and store.count("player","ash")==0 and is_equal_approx(production.status(ORDER).remaining,120.0),"Ash sale credited blocked time")
	check("游戏分钟" in guide._cloth_market().title and not guide._cloth_market().navigate,"Unfinished work advertised a purchase")
	await tap(KEY_ESCAPE)
	store.clock_seconds+=45
	var due:=store.clock_seconds+float(production.status(ORDER).remaining)
	game._save_progress()
	await fixture.close()
	game=await fixture.boot(true)
	store=game.session.inventory
	production=game.session.production
	var remaining: float=production.status(ORDER).remaining
	check(remaining>0 and remaining<=75.01 and is_equal_approx(store.clock_seconds+remaining,due) and game.session.conversations.favor_state(SHOP,"hides")=="waiting","Reboot reset work or the separate favor cooldown: "+str(remaining))
	await talk("hides")
	check(shown("还需%d游戏分钟"%ceili(remaining)) and shown("下一批"),"Wrong reloaded countdown")
	await click_identity({"ui_action":"favor_production","order_id":ORDER})
	store.clock_seconds=due
	production.advance()
	await create_timer(1.2).timeout
	check(store.count(SHOP,"ash")==0 and store.count(SHOP,"beast_hide")==0 and store.count(SHOP,"cloth")==2 and store.count("player","cloth")==0,"Production did not debit once into the shop")
	check("买布" in game.guidance.journey._cloth_market().title,"Finished cloth did not reach guide")
	await click("查看货架 · 布料 ×2")
	var cloth:=store.find_owned(SHOP,"cloth")
	var price:=game.town_services.price(cloth,true)
	await click_identity({"ui_action":"buy_item","item_uid":cloth})
	check(store.count("player","cloth")==1 and store.count(SHOP,"cloth")==1,"Wrong shelf quantity after purchase")
	check(store.count("player","coin")==coins+6+proceeds-price and store.count(SHOP,"coin")==purse-6-proceeds+price,"Money not conserved")
	await tap(KEY_ESCAPE)
	game._save_progress()
	await fixture.close()
	game=await fixture.boot(true)
	store=game.session.inventory
	check(store.count("player","cloth")==1 and store.count(SHOP,"cloth")==1 and store.count(SHOP,"beast_hide")==0 and not game.session.production.status(ORDER).scheduled,"Reload duplicated work or restocked the shop")
	check(store.count("player","coin")==coins+6+proceeds-price and store.count(SHOP,"coin")==purse-6-proceeds+price,"Reload changed money")
	print("HIDE_SUPPLY delivery=6 ash_sale=%d cloth_price=%d player_delta=%d merchant_delta=%d"%[proceeds,price,store.count("player","coin")-coins,store.count(SHOP,"coin")-purse])
	await fixture.close()
	if failures.is_empty():print("PASS live favor links, two clocks, seller stock, single cloth buyback and save/reboot")
	quit(1 if failures else 0)

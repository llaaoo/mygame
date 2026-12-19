extends "res://tests/support/input_scene_probe.gd"
## Controlled positions, depleted inn pantry and explicit game time.
## All player decisions use key and pointer events in the actual inn.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const INN:="river.innkeeper"
const ORDER:="inn.ration"
const FAVOR:="grain_errand"
var fixture:=Fixture.new(self)

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func talk(topic: String) -> void:
	var keeper:=game.session.actor_for_id(INN) as ServiceNPC
	check(is_instance_valid(keeper),"Missing innkeeper")
	if not keeper: return
	game.player.position=keeper.position+Vector2.DOWN*42
	await frames()
	await tap(KEY_F)
	await click_identity({"ui_action":"npc_topic","actor_id":INN,"topic":topic})

func shown(text: String) -> bool:
	for node in root.find_children("*","Label",true,false):
		if node.is_visible_in_tree() and text in node.text: return true
	return false

func reopen() -> void:
	await tap(KEY_F5)
	await fixture.close()
	game=await fixture.boot(true)
	check(game.region_id=="river_inn","Reload moved the player out of the inn")

func run() -> void:
	root.size=Vector2i(960,600)
	game=await fixture.boot(true)
	game.player.position=Vector2(-3850,2300)
	await frames()
	await tap(KEY_F)
	await click("记入日志，继续探索")
	check(game.progress.claims.has("river.pack"),"Could not claim actual supplies")
	await fixture.travel("river_inn")
	var store:=game.session.inventory
	var domain:=game.session.conversations
	var production:=game.session.production
	var profile:=domain.catalog.profile(INN)
	var order:=production.catalog.definition(ORDER)
	check(profile.validation_errors().is_empty() and profile.topic(FAVOR).supply_order_id==ORDER,"Inn favor does not link to its production service")
	check(order and order.valid() and order.actor_id==INN and order.inputs()=={"grain":1} and order.outputs()=={"ration":1},"Wrong baker or recipe")
	# Exhaust the original stock so buying one loaf requires actual production.
	check(store.pay(INN,{"grain":store.count(INN,"grain"),"ration":store.count(INN,"ration")}),"Could not exhaust inn shelf")
	var purse:=store.count(INN,"coin")
	var coins:=store.count("player","coin")
	var grain:=store.count("player","grain")
	var bread:=store.count("player","ration")
	var water:=store.count("player","clean_water")
	var hour:=production.seconds_per_hour
	var before:=store.snapshot_owners([INN,"player"])
	await talk("production")
	check(shown("烤饼    /") and shown("苇娘") and not production.status(ORDER).scheduled,"Opening the inn schedule selected another producer or started a job")
	await click_identity({"ui_action":"toggle_order","order_id":ORDER})
	check(production.status(ORDER).blocked,"A hungry oven started without grain")
	store.clock_seconds+=2*hour
	production.advance()
	check(production.status(ORDER).blocked and store.snapshot_owners([INN,"player"])==before,"Waiting without grain consumed supplies or produced a loaf")
	await click_identity({"ui_action":"toggle_order","order_id":ORDER})
	check(not production.status(ORDER).scheduled,"Could not cancel a blocked order")
	await tap(KEY_ESCAPE)

	await talk(FAVOR)
	check(shown("店制烤饼 ×1") and shown("店缺谷粮 ×1"),"Conversation hid the missing ingredient")
	await click("接受委托")
	await click("交付物资并领取报酬")
	check(domain.favor_state(INN,FAVOR)=="completed" and store.count(INN,"grain")==1 and store.count("player","grain")==grain-1,"Grain did not change hands once")
	check(store.count(INN,"coin")==purse-2 and store.count("player","coin")==coins+2,"Payment did not come from the innkeeper")
	await click_identity({"ui_action":"favor_production","order_id":ORDER})
	check(not production.status(ORDER).scheduled and shown("谷粮 ×1（店存1）"),"Favor or preview started baking without a choice")
	# Start between clock ticks where subtracting the start from the deadline
	# leaves slightly more than 60.0 due to floating-point rounding.
	store.clock_seconds=120.3
	await click_identity({"ui_action":"toggle_order","order_id":ORDER})
	var state:=production.status(ORDER)
	check(state.scheduled and not state.blocked and is_equal_approx(state.remaining,hour) and store.count(INN,"grain")==1,"Order charged early or credited blocked time")
	check(shown("还需1时00分") and "还需60游戏分钟" in domain.supply_summary(INN,profile.topic(FAVOR)),"Conversation and workshop disagree on one hour of work")
	await capture("inn-baking-order")
	await tap(KEY_ESCAPE)
	store.clock_seconds+=hour/4
	var due:=store.clock_seconds+float(production.status(ORDER).remaining)
	await reopen()
	store=game.session.inventory
	production=game.session.production
	state=production.status(ORDER)
	check(state.scheduled and state.remaining>0 and is_equal_approx(store.clock_seconds+float(state.remaining),due),"Reload restarted the oven timer")
	check(game.session.conversations.favor_state(INN,FAVOR)=="completed" and store.count(INN,"grain")==1 and store.count(INN,"ration")==0,"Reload repeated the favor or refilled the pantry")

	game.player.position=Vector2(-450,-100)
	await frames()
	await tap(KEY_F)
	await tap(KEY_F)
	check(game.player.field_work.is_busy(),"Bed rest did not start")
	game.player.field_work.tick(5)
	await frames()
	check(not production.status(ORDER).scheduled and store.count(INN,"grain")==0 and store.count(INN,"ration")==1,"Hour rest did not complete one store-owned loaf")
	check(store.count("player","ration")==bread-1 and store.count("player","clean_water")==water-1,"Bed payment or ownership of baked goods was wrong")
	check(game.progress.journal.any(func(row: Dictionary): return row.id=="service.production."+ORDER and "灰苇客栈" in row.text and not "整修铺" in row.text),"Baking receipt sent the player to another shop")
	await talk(FAVOR)
	check(shown("已交付") and shown("店存1"),"Completed favor lost the live shelf or offered delivery again")
	await click_identity({"ui_action":"favor_production","order_id":ORDER})
	await click("查看货架 · 烤饼 ×1")
	var uid:=store.find_owned(INN,"ration")
	var price:=game.residents.adapter_for(INN).price(uid,true)
	check(price>0 and price<=coins+2,"Baked loaf was free or unaffordable")
	await click_identity({"ui_action":"buy_item","item_uid":uid,"actor_id":INN})
	check(store.count(INN,"ration")==0 and store.count("player","ration")==bread,"Purchase did not move only the actual loaf")
	check(store.count(INN,"coin")==purse-2+price and store.count("player","coin")==coins+2-price,"Buyback did not conserve both purses")
	await tap(KEY_ESCAPE)
	await reopen()
	store=game.session.inventory
	check(not game.session.production.status(ORDER).scheduled and store.count(INN,"grain")==0 and store.count(INN,"ration")==0,"Reboot refilled or replayed baking")
	check(store.count("player","ration")==bread and store.count("player","grain")==grain-1 and store.count("player","coin")==coins+2-price and store.count(INN,"coin")==purse-2+price,"Reboot changed food or money")
	await fixture.close()
	if failures.is_empty(): print("PASS inn baking: depleted stock, one-off grain favor, explicit order, saved deadline, bed rest, finite shelf and buyback")
	quit(1 if failures else 0)

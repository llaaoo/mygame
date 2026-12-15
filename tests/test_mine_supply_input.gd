extends "res://tests/support/input_scene_probe.gd"
## Keyboard and pointer route. Positions, hostile AI and the production clock are controlled.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const SHOP:=TownServices.MERCHANT
const MINER:="river.enemy.river_mine.quartermaster"
const ORDER:="town.frost_salt"
var fixture:=Fixture.new(self)

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func merchant(topic: String) -> void:
	var npc:=game.session.actor_for_id(SHOP) as ServiceNPC
	game.player.position=npc.position+Vector2.LEFT*35
	await frames()
	await tap(KEY_F)
	await click_identity({"ui_action":"npc_topic","actor_id":SHOP,"topic":topic})

func label_visible(part: String) -> bool:
	for label in root.find_children("*","Label",true,false):
		if label.is_visible_in_tree() and part in label.text: return true
	return false

func run() -> void:
	root.size=Vector2i(960,600)
	await test_competing_orders()
	await test_empty_receipt()
	game=await fixture.boot(true)
	game.session.set_process(false)
	var store:=game.session.inventory
	var production:=game.session.production
	var tracking:=game.progress.tracked_quest
	var sand:=store.count("player","crystal")
	await merchant("ore_ledger")
	check(game.hub.entries().any(func(entry):return entry.id=="river_quartermaster") and not game.progress.claims.has("river.quartermaster_note") and tracking==game.progress.tracked_quest,"Shop rumor failed to open the journal or forged progress")
	await capture("salt-pot")
	await click("商量店内排产")
	check(label_visible("还缺 2") and not paused,"Workshop missed initial shortfall or paused")
	await click("安排一批 · 霜盐")
	check(production.status(ORDER).blocked and production.status(ORDER).missing=={"crystal":2},"Understocked job started a timer")
	await capture("shortage")
	await fixture.travel("river_mine")
	game.player.position=Vector2(-820,250)
	await frames()
	await tap(KEY_F)
	await click("记入日志，继续探索")
	var miner:=game.stories.actors[MINER] as Enemy
	game.player.position=miner.position+Vector2.DOWN*45
	store.receive("player","ration",2)
	var food:=store.count("player","ration")
	await frames()
	await tap(KEY_F)
	await click("出示欠货账，确认剩余欠货")
	check(store.count(MINER,"crystal")==1 and store.count("player","crystal")==sand+1 and not game.stories.act(miner,"evidence"),"Evidence did not transfer exactly once")
	await click("两份烤饼换一份晶砂")
	check(store.count(MINER,"crystal")==0 and store.count("player","crystal")==sand+2 and store.count("player","ration")==food-2,"Trade failed to exhaust actual miner stock")
	await fixture.travel("camp")
	await merchant("ore_recovered")
	check(game.session.conversations.seen(SHOP,"ore_recovered") and store.count("player","crystal")==sand+2 and store.count(SHOP,"crystal")==4,"Acknowledgment confiscated goods or lost story")
	await click("商量店内排产")
	await click("前往出售 · 晶砂")
	var money:=store.count("player","coin")
	var purse:=store.count(SHOP,"coin")
	var uid:=store.find_owned("player","crystal")
	check(game.town_services._selected_uid==uid,"Supply link selected unrelated stock")
	await click_identity({"ui_action":"sell_item","item_uid":uid})
	store.clock_seconds+=119
	production.advance()
	check(production.status(ORDER).blocked and production.status(ORDER).missing=={"crystal":1},"Partial supply credited working time")
	await click_identity({"ui_action":"sell_item","item_uid":uid})
	check(store.count("player","coin")==money+6 and store.count(SHOP,"coin")==purse-6 and store.count("player","crystal")==sand,"Wrong premium or currency imbalance")
	check(is_equal_approx(production.status(ORDER).remaining,120.0) and not production.status(ORDER).blocked,"Late supply banked missing time: "+str(production.status(ORDER)))
	await click("店内排产")
	check(label_visible("已备齐"),"Ready batch still advertised shortage")
	await capture("working")
	await tap(KEY_ESCAPE)
	store.clock_seconds+=45
	game._save_progress()
	await fixture.close()
	game=await fixture.boot(true)
	game.session.set_process(false)
	store=game.session.inventory
	production=game.session.production
	check(production.status(ORDER).remaining>72 and production.status(ORDER).remaining<=75 and store.count(SHOP,"crystal")==6 and game.stories.story_stage("mine_supply")=="recovered","Reload reset work, ore or receipt")
	await merchant("production")
	var retained:=button_by_identity({"ui_action":"inspect_order","order_id":ORDER})
	store.clock_seconds+=76
	production.advance()
	await create_timer(1.2).timeout
	check(is_instance_valid(retained) and store.count(SHOP,"frost_salt")==3 and store.count(SHOP,"crystal")==0 and not production.status(ORDER).scheduled,"Workshop did not render the exact completed batch")
	check(game.progress.journal.any(func(e):return e.id=="service.production."+ORDER and "霜盐 ×3" in e.text),"Completion receipt used single run quantity")
	await capture("shelf")
	await click("查看货架 · 霜盐 ×3")
	uid=store.find_owned(SHOP,"frost_salt")
	check(game.town_services._selected_uid==uid,"Shelf link selected unrelated item")
	var salt:=store.count("player","frost_salt")
	await click_identity({"ui_action":"buy_item","item_uid":uid})
	check(store.count("player","frost_salt")==salt+1 and store.count("player","coin")==money and store.count(SHOP,"coin")==purse,"Purchase failed to consume actual proceeds")
	check(button_by_identity({"ui_action":"buy_stack","item_uid":uid}).disabled,"Unaffordable stack allowed")
	store.receive("player","coin",12)
	await create_timer(.45).timeout
	await click_identity({"ui_action":"buy_stack","item_uid":uid})
	await click("店内排产")
	check(label_visible("已售罄") and store.count(SHOP,"frost_salt")==0,"Empty shelf still promised stock")
	await tap(KEY_ESCAPE)
	await fixture.close()
	game=await fixture.boot(true)
	check(game.session.inventory.count(SHOP,"crystal")==0 and game.session.inventory.count(SHOP,"frost_salt")==0 and game.session.inventory.count("player","frost_salt")==salt+3,"Reload generated a second batch or lost purchases")
	await fixture.close()
	if failures.is_empty(): print("PASS mine supply: rumor, proof, exchange, two partial sales, late start, reload, live shelf, buyout and shared input deadlines")
	quit(0 if failures.is_empty() else 1)

func test_competing_orders() -> void:
	for steps in [1,2]:
		game=await fixture.boot()
		game.session.set_process(false)
		var store:=game.session.inventory
		var production:=game.session.production
		var definition:=production.catalog.definition(ORDER)
		var bad:=definition.duplicate() as ProductionDefinition
		bad.recipe_runs=0
		check(not bad.valid() and definition.recipe.inputs=={"crystal":2} and definition.recipe.output_count==1,"Batch mutated shared crafting data or accepted zero runs")
		store.receive(SHOP,"crystal",2)
		check(production.start(ORDER).accepted and production.start("town.fire_stone").accepted,"Overlapping jobs rejected")
		for i in steps:
			game.session.advance_rest_time(120.0/steps)
		check(store.count(SHOP,"fire_stone")==1 and store.count(SHOP,"crystal")==5 and production.status(ORDER).blocked and store.count(SHOP,"frost_salt")==0,"Long rest changed which batch got the shared crystal")
		store.receive(SHOP,"crystal",1)
		production.advance()
		check(is_equal_approx(production.status(ORDER).remaining,120.0) and production.cancel(ORDER) and store.count(SHOP,"crystal")==6,"Restart or cancel stole stock")
		await fixture.close()

func test_empty_receipt() -> void:
	game=await fixture.boot()
	await fixture.travel("river_mine")
	var miner:=game.stories.actors[MINER] as Enemy
	var store:=game.session.inventory
	game.player.position=miner.position+Vector2.DOWN*45
	store.receive("player","ration",4)
	check(game.stories.act(miner,"trade") and game.stories.act(miner,"trade"),"Could not exhaust stock before reading")
	game.ui.close_modal()
	game.player.position=Vector2(-820,260)
	check(game.progress_service.discover(game.catalog.fact("river.quartermaster_note").definition),"Could not read ledger after buying stock")
	game.ui.close_modal()
	game.player.position=miner.position+Vector2.DOWN*45
	var before:=store.count("player","crystal")
	check(game.stories.act(miner,"evidence") and store.count("player","crystal")==before and game.stories.story_stage("mine_supply")=="empty","Signing an empty ledger fabricated goods or the wrong dialogue")
	game.progress.choices.erase("river.mine_settled")
	check(game.stories.story_stage("mine_supply")=="closed","Legacy settlement inferred a delivery from player possessions")
	await fixture.close()

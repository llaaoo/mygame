extends "res://tests/support/input_scene_probe.gd"
## Controlled locations/AI to test all outcomes. Normal AI route is run separately.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const KEEPER:=GrayriverStories.KEEPER
const BRIDGE:=GrayriverStories.BRIDGE
const INN:="river.innkeeper"
const PAPER:="river.caravan_manifest"
var fixture:=Fixture.new(self)
var observed:=0

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func visit_inn() -> void:
	await fixture.travel("river_inn")
	var host:=game.session.actor_for_id(INN) as ServiceNPC
	game.player.position=host.position+Vector2.DOWN*42
	await frames()
	await tap(KEY_F)

func talk(topic: String) -> void:
	await click_identity({"ui_action":"npc_topic","actor_id":INN,"topic":topic})
	check(game.session.conversations.seen(INN,topic),"Unheard topic "+topic)

func road_topics() -> Array:
	var conversations:=game.session.conversations
	return conversations.catalog.profile(INN).topics.filter(func(t):return t.story_thread=="road_grain" and conversations.topic_current(t)).map(func(t):return t.id)

func observe(fact: Dictionary) -> void:
	if fact.kind!="trade_committed" or fact.source!="player":return
	observed+=1
	check(game.progress.choices.get(BRIDGE)=="food" and game.progress.claims.has(BRIDGE),"Transfer preceded the settlement receipt")
	var keeper:=game.stories.actors[KEEPER] as Enemy
	check(keeper.story_truce and not keeper in game.active_enemies and not game.stories.act(keeper,"food"),"Reentrant handoff")

func run() -> void:
	root.size=Vector2i(960,600)
	await check_document_and_legacy()
	observed=0
	game=await fixture.boot(true)
	var store:=game.session.inventory
	var profile:=game.session.conversations.catalog.profile(INN)
	check(profile.validation_errors().is_empty(),"Bad inn topic data")
	var bad:=profile.duplicate(true) as NpcProfile
	bad.topic("road_food").story_stage="waiting"
	check(not bad.validation_errors().is_empty(),"Ambiguous story topics passed validation")
	game.guidance.pin(FirstExpeditionGuide.QUEST)
	var tracked:=game.progress.tracked_quest
	check(not tracked.is_empty(),"Missing prior tracking")
	await visit_inn()
	check(road_topics()==["late_cart"],"Premature outcome in the inn")
	await talk("late_cart")
	var session:=game.session
	var token:=session.conversations.begin(INN)
	check(token.accepted and not session.conversations.choose(token.token,"road_food").accepted,"Reading the rumor enabled a forged handoff")
	check(not game.progress.claims.has(PAPER) and not game.progress.claims.has(BRIDGE) and tracked==game.progress.tracked_quest,"A rumor granted evidence, settled the road or replaced tracking")
	var old: Dictionary=game.progress.journal.filter(func(row):return row.id=="npc.topic.river.innkeeper.late_cart").front()
	var original:=game.record_text(old)
	await fixture.travel("camp")
	var keeper:=game.stories.actors[KEEPER] as Enemy
	game.player.position=keeper.position+Vector2.DOWN*48
	var paid:=store.count("player","ration")
	if paid>0:store.pay("player",{"ration":paid})
	check(not game.stories.act(keeper,"food") and not game.stories.act(keeper,"evidence") and not game.progress.choices.has(BRIDGE),"Missing proof or food accepted")
	store.receive("player","ration",2)
	var stock:=store.count(KEEPER,"ration")
	var gear:=store.equipped(KEEPER).duplicate()
	await tap(KEY_F)
	await capture("offer")
	game.session.facts.committed.connect(observe)
	await click("交出一份烤饼")
	game.session.facts.committed.disconnect(observe)
	check(observed==1 and store.count("player","ration")==1 and store.count(KEEPER,"ration")==stock+1 and store.equipped(KEEPER)==gear,"Food or equipment not conserved")
	check(not game.progress.claims.has(PAPER) and not game.progress.claims.has("river.bridge_fixed") and not game.progress.claims.has("river.outpost"),"Settlement impersonated other objectives")
	check(game.record_text(old)==original and "运料单" in game.stories.road_record(),"Journal silently rewrote history or lost missing evidence")
	await tap(KEY_ESCAPE)
	await visit_inn()
	check(road_topics()==["road_food"],"Payment did not reach inn")
	await talk("road_food")
	await talk("road_food")
	check(session.relations.disposition(INN,"player")==10,"Trust missing or farmed")
	await capture("food")
	await tap(KEY_ESCAPE)
	await tap(KEY_F5)
	await fixture.close()
	game=await fixture.boot(true)
	store=game.session.inventory
	check(game.region_id=="river_inn" and game.progress.choices.get(BRIDGE)=="food" and road_topics()==["road_food"],"Food receipt did not survive reentry")
	check(store.count("player","ration")==1 and store.count(KEEPER,"ration")==stock+1 and store.equipped(KEEPER)==gear,"Reload changed a payment or gear")
	var host:=game.session.actor_for_id(INN) as ServiceNPC
	game.player.position=host.position+Vector2.DOWN*42
	var domain:=game.session.conversations
	token=domain.begin(INN)
	check(token.accepted and domain.choose(token.token,"road_food").accepted and game.session.relations.disposition(INN,"player")==10,"Reload granted repeat trust")
	await fixture.travel("camp")
	keeper=game.stories.actors[KEEPER]
	game.player.position=keeper.position+Vector2.DOWN*48
	check(game.stories.act(keeper,"fight") and road_topics()==["road_conflict"],"Broken truce still reported peace")
	keeper.take_damage(9999)
	await frames()
	check(game.progress.choices.get(BRIDGE)=="food" and game.progress.loot_records[KEEPER].materials.ration==stock+1,"Death erased first settlement or actual food")
	await visit_inn()
	check(road_topics()==["road_death"],"Fallen keeper still alive in inn")
	await talk("road_death")
	check(game.session.relations.disposition(INN,"player")==10,"Death awarded fresh recognition")
	await fixture.close()
	if failures.is_empty():print("PASS inn and road: physical toll, truce, later death, evidence, legacy, journal, input and reentry")
	quit(0 if failures.is_empty() else 1)

func check_document_and_legacy() -> void:
	game=await fixture.boot()
	var keeper:=game.stories.actors[KEEPER] as Enemy
	var store:=game.session.inventory
	var note:=game.catalog.fact(PAPER).definition as ExplorationDiscoveryData
	game.player.position=note.pos
	check(game.progress_service.discover(note) and "运料单在手" in game.stories.road_record(),"Real manifest unreadable or still suggested as missing")
	game.player.position=keeper.position+Vector2.DOWN*48
	var before:=store.snapshot_owners(["player",KEEPER])
	game.session.facts.committed.connect(observe)
	await tap(KEY_F)
	await click("出示翻车运料单")
	game.session.facts.committed.disconnect(observe)
	check(game.progress.choices.get(BRIDGE)=="evidence" and observed==0 and before==store.snapshot_owners(["player",KEEPER]),"Paper traded stock or emitted a payment")
	check(game.progress.claims.has(PAPER) and not game.stories.act(keeper,"food"),"Settlement lost proof or allowed a second resolution")
	game.ui.close_modal()
	var hunter:=game.session.actor_for_id("river.enemy.camp.road.1") as Enemy
	check(hunter.position.distance_to(keeper.position)>hunter.detect_range+PlayerInputController.INTERACT_RANGE,"Hunter covers the conversation")
	CombatExecutor.report_hit(hunter,keeper,2,keeper.position,null,["physical"])
	game.stories.sync()
	check(game.session.relations.attitude(KEEPER,"player")=="friendly" and game.session.relations.attitude(KEEPER,hunter.actor_context.id)=="hostile" and road_topics()==["road_evidence"],"Third-party combat falsely blamed the player")
	await visit_inn()
	await talk("road_evidence")
	check(game.session.relations.disposition(INN,"player")==10,"Manifest not recognized")
	await fixture.close()
	game=await fixture.boot()
	game.progress.claims["river.bridge_fixed"]=true
	check(road_topics()==["late_cart"],"Repair settled the dispute")
	game.progress.claims[BRIDGE]=true
	game.progress.claims[PAPER]=true
	await visit_inn()
	check(road_topics()==["road_unknown"],"Legacy resolution inferred from later evidence")
	await talk("road_unknown")
	check(game.session.relations.disposition(INN,"player")==0,"Legacy outcome fabricated trust")
	game.progress.choices[BRIDGE]="future_method"
	check(road_topics()==["road_unknown"],"Unknown method misreported")
	await fixture.close()
	game=await fixture.boot()
	keeper=game.stories.actors[KEEPER]
	game.player.position=keeper.position+Vector2.DOWN*48
	store=game.session.inventory
	store.receive("player","ration",1)
	var count:=store.count("player","ration")
	await tap(KEY_F)
	await click("结束停战，准备交战")
	check(not game.stories.act(keeper,"food") and not game.progress.claims.has(BRIDGE) and store.count("player","ration")==count,"Stale truce bought a settlement in combat")
	keeper.take_damage(9999)
	await frames()
	check(game.progress.choices.get(BRIDGE)=="combat" and road_topics()==["road_death"],"Combat resolution missing")
	await fixture.close()

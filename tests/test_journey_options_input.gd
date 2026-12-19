extends "res://tests/support/input_scene_probe.gd"
## Real menu, method and work inputs with a controlled location, stock and clock.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const SITE:=Vector2(-2800,-1800)
var receipts: Array[Dictionary]=[]
var recoveries:=0

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func _observe(fact: Dictionary) -> void:
	if fact.kind=="journey_completed": receipts.append(fact.duplicate(true))
	if fact.kind=="pack_recovered" and fact.data.container=="player.pack": recoveries+=1

func _open() -> void:
	await tap(KEY_ESCAPE)
	await click("现场撤回河谷镇")
	await frames(12)
	check(game.player.field_work.panel.visible,"Return planning did not open")

func run() -> void:
	root.content_scale_size=Vector2i(960,540)
	root.size=root.content_scale_size
	var fixture:=Fixture.new(self)
	game=await fixture.boot(true)
	game.session.set_process(false)
	var actor:=game.player
	var store:=game.session.inventory
	var work:=actor.field_work
	var panel:=work.panel
	actor.position=SITE
	actor.get_node("Camera2D").reset_smoothing()
	game.session.facts.committed.connect(_observe)
	check(store.receive_into("player.pocket","clean_water",1)==1,"Pocket water rejected")
	var disputed:=store.clean_pocket_uid("player","clean_water")
	check(store.set_properties(disputed,{"stolen_from":TownServices.MERCHANT}),"Disputed water fixture refused")
	check(store.receive_into("player.pack","clean_water",1)==1,"Pack water rejected")
	var uid: String=store.entries("player.pack").filter(func(row):return row.definition=="clean_water")[0].uid
	var time:=store.clock_seconds
	await frames(8)
	await _open()
	check(work.methods.size()==3 and panel.start_button.disabled and "携水" in panel._reason.text,"Missing ration did not offer a legal water route")
	check("1 / 3" in panel.method_indicator.text and "C" in panel.method_indicator.text,"Missing current method/key hint")
	check(root.get_visible_rect().encloses(panel._panel.get_global_rect()),"Return choice overflowed small viewport")
	await point_click(panel.selector.get_global_rect().get_center())
	check(panel.visible and work.selected==1 and "携水赶路" in panel._summary.text and not panel.start_button.disabled,"Mouse next closed the form or failed to show water")
	check("可用1" in panel._cost.text and "可用2" not in panel._cost.text,"Disputed water included in the quote")
	var hours: float=game.retreat._quote.hours*1.5
	check(str(hours)+"小时" in panel._summary.text,"The panel rounded the actual trip time")
	await capture("water-return")
	await point_click(panel.details_toggle.get_global_rect().get_center())
	await frames(6)
	check(panel.text.visible and root.get_visible_rect().encloses(panel._panel.get_global_rect()) and panel._panel.get_global_rect().encloses(panel.start_button.get_global_rect()),"Expanded rules displaced small-window controls")
	await point_click(panel.details_toggle.get_global_rect().get_center())
	await point_click(panel.previous_button.get_global_rect().get_center())
	check(work.selected==0 and not work.is_busy(),"Previous method started work")
	await tap(KEY_C)
	await tap(KEY_C)
	check(work.selected==2 and "徒步" in panel._summary.text and not panel.start_button.disabled,"Keyboard cycling lost the no-stock escape")
	await point_click(panel.selector.get_global_rect().get_center())
	check(work.selected==0 and actor.actor_context.actions.mode=="idle","Wrapping the list attacked or changed the starting route")
	var remap:=InputEventKey.new()
	remap.keycode=KEY_Y
	remap.physical_keycode=KEY_Y
	check(InputBindings.assign("field_method",remap,false).accepted,"Field method rebind refused")
	await tap(KEY_C)
	check(work.selected==0,"Stale default key still selected a route")
	await tap(KEY_Y)
	check(work.selected==1 and "Y" in panel.method_indicator.text,"Remapped key or indicator failed")
	await point_click(panel.start_button.get_global_rect().get_center())
	await tap(KEY_Y)
	check(work.is_busy() and work.selected==1 and not panel.selector.is_visible_in_tree(),"Work switched route during preparation")
	await tap(KEY_ESCAPE)
	check(not work.is_busy() and not panel.visible and not game.is_at_base() and store.item(uid)!=null and store.clock_seconds==time,"Esc spent provisions or departed")
	check(store.drop_pack("player",game.region_id,actor.position),"Could not detach carried water")
	await _open()
	await tap(KEY_Y)
	check(panel.start_button.disabled and "可用0" in panel._cost.text and "徒步" in panel._reason.text,"Dropped pack or disputed water funded the journey")
	await tap(KEY_ESCAPE)
	check(store.recover_pack("player","player.pack"),"Could not reattach water fixture")
	await _open()
	await tap(KEY_Y)
	await tap(KEY_F)
	check(work.is_busy(),"Actual F did not start water route")
	check(store.pay("player",{"clean_water":1}) and store.receive_into("player.pack","clean_water",1)==1,"Replacement setup failed")
	var replacement: String=store.entries("player.pack").filter(func(row):return row.definition=="clean_water")[0].uid
	check(replacement!=uid,"Replacement did not change physical stack")
	game.retreat.begin()
	check(work.is_busy() and work.selected==1 and "重新规划" in work.reason_for(work.methods[1]),"Reentrant planning replaced the active supply quote")
	work.tick(6)
	check(not work.is_busy() and store.item(replacement)!=null and receipts.is_empty() and store.clock_seconds==time,"Return consumed replacement stock, time or emitted completion")
	check(panel.start_button.disabled and "重新规划" in panel._reason.text,"Stale plan remained available")
	await tap(KEY_ESCAPE)
	await _open()
	await tap(KEY_Y)
	var needs:=game.survival.needs
	needs.nutrition=50
	needs.hydration=40
	needs.fatigue=10
	var expected:=SurvivalNeeds.new()
	expected.nutrition=50
	expected.hydration=40
	expected.fatigue=10
	var seconds:=hours*game.session.production.seconds_per_hour
	expected.tick(seconds,actor.stats_component.effective_stat("endurance"),false,1+ActorProgression.modifier(actor,"survival.needs"))
	await tap(KEY_F)
	check(work.is_busy(),"Refreshed route did not start")
	work.tick(6)
	await frames(12)
	check(game.is_at_base() and receipts.size()==1 and is_equal_approx(store.clock_seconds-time,seconds),"Wrong location, elapsed hours or completion count")
	if receipts.size()==1:
		var receipt: Dictionary=receipts[0].data
		check(receipt.mode=="journey:water" and receipt.costs=={"clean_water":1} and receipt.fatigue==15 and is_equal_approx(receipt.hours,hours),"Receipt disagrees with the actual trip")
	check(not store.item(replacement) and store.item(disputed)!=null and store.count("player","clean_water")==1,"Water route consumed wrong bottle or refilled it")
	check(absf(needs.nutrition-expected.nutrition)<.01 and absf(needs.hydration-(expected.hydration+30))<.01 and absf(needs.fatigue-(expected.fatigue+15))<.01,"Water route gave food or misapplied drink/fatigue")
	game.session.facts.committed.disconnect(_observe)
	# Remove only the test ownership annotation before the normal campaign save.
	check(store.set_properties(disputed,{}),"Failed to restore fixture ownership")
	await tap(KEY_F5)
	var saved_time:=store.clock_seconds
	await fixture.close()
	fixture=Fixture.new(self)
	game=await fixture.boot(true)
	store=game.session.inventory
	check(game.is_at_base() and store.item(disputed)!=null and not store.item(replacement) and absf(store.clock_seconds-saved_time)<2,"Reentry lost inventory or charged the trip again")
	check(not game.player.field_work.is_busy() and not game.player.field_work.panel.visible,"Reentry restored the transient quote")
	if failures.is_empty(): await _pack_after_refill(fixture,disputed)
	else: await fixture.close()
	if failures.is_empty():print("PASS journey options: mouse, keyboard, real rebind, small viewport, source replacement, time, fatigue, return and dropped-pack water capacity across reload")
	quit(0 if failures.is_empty() else 1)

func _pack_after_refill(fixture: Fixture,pocket_uid: String) -> void:
	var site:=Vector2(-4000,800)
	game.session.set_process(false)
	game.session.facts.committed.connect(_observe)
	var store:=game.session.inventory
	game.player.position=site
	check(store.receive_into("player.pack","dirty_water",1)==1,"Could not pack untreated water")
	var packed:=store.entries("player.pack")
	check(game.session.drop_pack("player"),"Failed to leave the pack at the original site")
	game.player.position=Vector2(-3700,1860)
	await frames(8)
	await tap(KEY_F)
	var work:=game.player.field_work
	check(work.panel.visible and work.methods.size()>0 and work.methods[0].id=="fill:clean_water:3","Well counted unreachable pack contents")
	await tap(KEY_F)
	work.tick(2)
	check(store.count_in("player.pocket","clean_water")==4 and store.locate(pocket_uid)=="player.pocket","Detached refill lost the original pocket stack")
	game.player.position=site
	await frames(6)
	var before:=store.snapshot_owners(["player"])
	await tap(KEY_F)
	check("饮用或丢弃" in game.ui.message.text and "腾出1份" in game.ui.message.text,"Refused recovery did not explain how much pocket water to remove")
	check(recoveries==0 and store.snapshot_owners(["player"])==before and not store.is_attached("player.pack"),"Refused recovery changed the dropped pack, UID, revision or inventory")
	await tap(KEY_F5)
	await fixture.close()
	fixture=Fixture.new(self)
	game=await fixture.boot(true)
	game.session.set_process(false)
	game.session.facts.committed.connect(_observe)
	store=game.session.inventory
	check(not store.is_attached("player.pack") and store.dropped_pack_position("player.pack")==site and store.entries("player.pack")==packed,"Reentry moved or replaced the inaccessible pack")
	check(store.locate(pocket_uid)=="player.pocket" and store.count("player","clean_water")==4 and not store.recover_pack("player","player.pack"),"Reentry lost water or bypassed the inventory limit")
	game.player.position=site
	check(game.survival.begin_eating("clean_water",pocket_uid),"Could not drink from the exact carried stack")
	game.player.field_work.tick(2)
	await frames(6)
	await tap(KEY_F)
	check(recoveries==1 and store.is_attached("player.pack") and store.entries("player.pack")==packed and not game.session.recover_pack("player","player.pack"),"Retry lost or duplicated pack contents")
	check(store.count("player","dirty_water")==1 and store.count("player","clean_water")==3 and store.locate(pocket_uid)=="player.pocket","Drinking and reattaching did not yield exactly four mixed servings")
	# An older save can have an oversized pack. It must remain retrievable with an empty pocket.
	check(store.pay("player",{"clean_water":3}) and store.receive_into("player.pack","dirty_water",4,true)==4,"Legacy stock fixture failed")
	var legacy:=store.entries("player.pack")
	check(game.session.drop_pack("player") and game.session.recover_pack("player","player.pack") and store.entries("player.pack")==legacy and store.receive("player","clean_water",1)==0,"Legacy overflow blocked recovery, changed identity or admitted additional water")
	game.player.position=SITE
	game.player.health_component.invincible=false
	game.player.take_damage(10000)
	await frames()
	check(game.session.expedition.pending_rescue and game.ui.modal_locked,"Defeat did not open the rescue prompt")
	var start:=store.clock_seconds
	var cost:=game.rules.expedition.rescue_hours*game.session.production.seconds_per_hour
	await tap(KEY_F9)
	await frames(10)
	check(game.is_at_base() and not game.session.expedition.pending_rescue and is_equal_approx(store.clock_seconds-start,cost),"F9 bypassed rescue or left the charge for next launch")
	var paid:=store.clock_seconds
	await fixture.close()
	fixture=Fixture.new(self)
	game=await fixture.boot(true,true)
	check(not game.session.expedition.pending_rescue and absf(game.session.inventory.clock_seconds-paid)<2,"Death reload charged rescue again")
	await fixture.close()

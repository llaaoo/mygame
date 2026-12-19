extends "res://tests/support/input_scene_probe.gd"
## Real menu, method and work inputs with a controlled location, stock and clock.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const SITE:=Vector2(-2800,-1800)
var receipts: Array[Dictionary]=[]

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func _observe(fact: Dictionary) -> void:
	if fact.kind=="journey_completed": receipts.append(fact.duplicate(true))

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
	await fixture.close()
	if failures.is_empty():print("PASS journey options: mouse, keyboard, real rebind, small viewport, source replacement, clean water only, time, fatigue, no free food or duplicate return")
	quit(0 if failures.is_empty() else 1)

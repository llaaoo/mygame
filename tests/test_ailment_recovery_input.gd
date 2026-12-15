extends "res://tests/support/input_scene_probe.gd"
## Explicit supplies/status clocks at a quiet location. Actual keys, shared hit path,
## real UID costs. The unrestricted native expedition is measured separately.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const Toxin:=preload("res://content/spell_operations/statuses/toxin.tres")
func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func run() -> void:
	var fixture:=Fixture.new(self)
	game=await fixture.boot()
	root.content_scale_size=Vector2i(960,540)
	root.size=root.content_scale_size
	GameUIStyle.set_text_scale(1.25,root)
	var actor:=game.player
	var manager:=actor.get_node("BuffManager") as BuffManager
	var store:=game.session.inventory
	var work:=actor.field_work
	var health:=actor.health_component
	var items:=actor.actor_context.item_actions as ItemActionController
	var ui:=game.get_node("HUDLayer").buff_ui as BuffStatusUI
	var shortcuts:=actor.skill_manager.shortcuts
	for id in ["ration","tea","clear_tonic","fire_rag"]:
		check(store.receive_into("player.pocket",id,2)==2,"Missing pocket supply "+id)
	shortcuts.bind_item("item_0","ration")
	shortcuts.bind_item("item_2","tea")
	shortcuts.bind_item("quick_e","clear_tonic")
	actor.position=Vector2(-4000,800)
	actor.get_node("Camera2D").reset_smoothing()
	var source:=game.active_enemies[0]
	var tea_uid:=store.ready_uid("player","tea")
	var tonic_uid:=store.ready_uid("player","clear_tonic")
	check(store.commit(store.preview("player.pocket","player.pack",tea_uid,2)).accepted,"Tea packing failed")
	check(store.commit(store.preview("player.pocket","player.pack",tonic_uid,2)).accepted,"Tonic packing failed")
	check("移入口袋" in StatusPresentation.remedy_hint(actor,"poison"),"Packed remedy promised an immediate shortcut")
	check(store.commit(store.preview("player.pack","player.pocket",tea_uid,2)).accepted,"Tea unpack failed")
	check("9" in StatusPresentation.remedy_hint(actor,"poison"),"Ready shortcut ignored")
	shortcuts.bind_item("item_2","tea","item.gone")
	check("9" not in StatusPresentation.remedy_hint(actor,"poison"),"Missing bound UID silently substituted")
	shortcuts.bind_item("item_2","tea")
	check(store.commit(store.preview("player.pack","player.pocket",tonic_uid,2)).accepted,"Tonic unpack failed")
	var original:=store.snapshot_owners(["player"])
	health.hp=14
	health.health_changed.emit(14,health.max_hp)
	manager.apply_buff(Toxin,source)
	manager.tick(.6)
	var saved:=manager.campaign_state()
	var forecast:=manager.damage_forecast()
	check(forecast.size()==1 and forecast[0].count==5 and forecast[0].damage==3 and is_equal_approx(forecast[0].next,.4),"Initial hazard lost tick progress or expiry endpoint")
	manager.restore_campaign_state(saved)
	check(manager.damage_forecast()==forecast and store.snapshot_owners(["player"])==original,"Forecast changed restored clock or carried inventory")
	await frames(7)
	check(ui._warning.is_visible_in_tree() and "致命" in ui._response.text and "中毒" in ui._forecast.text,"Low health did not expose lethal risk")
	check(root.get_visible_rect().encloses(ui._warning.get_global_rect()),"Hazard warning left small viewport")
	await capture("poison-warning")
	await tap(KEY_7)
	check(work.is_busy() and work.panel.visible and work.panel._consuming,"Actual ration key did not begin compact preparation")
	manager.tick(.41)
	check(health.hp==11 and work.is_busy() and store.count("player","ration")==2,"Tick was waived, interrupted food or spent early")
	work.tick(.3)
	await frames(9)
	check("余 4 次" in ui._forecast.text,"After damage the HUD reported the previous tick")
	var panel_rect:=work.panel._panel.get_global_rect()
	check(panel_rect.size.y<150 and root.get_visible_rect().encloses(panel_rect),"Meal still covers the full field-work area")
	await capture("eating-under-pressure")
	work.tick(2)
	check(not work.is_busy() and store.count("player","ration")==1 and manager.has_buff("poison") and manager.has_buff("meal_fortitude"),"Ration did not commit once or incorrectly cured poison")
	check(manager.damage_forecast()[0].count==4,"Forecast did not count down")
	# Give the next tick virtually no slack. A full second potion still works.
	manager.tick(.9)
	await tap(KEY_E)
	check(items.busy(),"Actual potion binding refused")
	var before_tick:=health.hp
	manager.tick(.1)
	check(health.hp==before_tick-3 and items.busy() and not manager.is_immune("poison"),"Potion granted early protection or broke on a tick")
	items.advance(1.1)
	await frames()
	check(not items.busy() and not manager.has_buff("poison") and manager.is_immune("poison") and store.count("player","clear_tonic")==1,"Potion failed to cleanse and spend once")
	check(not ui._warning.visible and not manager.apply_buff(Toxin,source),"Stale warning or ineffective immunity")
	manager.remove_status("clear_tonic")
	health.hp=90
	manager.apply_buff(Toxin,source)
	manager.tick(.95)
	await tap(KEY_9)
	manager.tick(.1)
	work.tick(1)
	check(not manager.has_buff("poison") and not manager.is_immune("poison") and store.count("player","tea")==1,"Tea failed or granted tonic immunity")
	# Direct accepted damage still cancels even when the same frame heals it.
	await tap(KEY_7)
	health.invincible=false
	CombatExecutor.report_hit(source,actor,1,actor.position,null,["physical"])
	actor.heal(1)
	check(not work.is_busy() and not work.panel.visible and store.count("player","ration")==1,"Direct hit left a stale F prompt or consumed food")
	await tap(KEY_E)
	health.invincible=false
	CombatExecutor.report_hit(source,actor,1,actor.position,null,["physical"])
	actor.heal(1)
	check(not items.busy() and store.count("player","clear_tonic")==1,"Direct hit did not cancel unpaid medicine")
	await tap(KEY_7)
	await tap(KEY_ESCAPE)
	check(not work.is_busy() and not work.panel.visible and store.count("player","ration")==1,"Esc consumed cancelled food")
	await tap(KEY_7)
	await click("Esc 取消")
	check(not work.is_busy() and not work.panel.visible and store.count("player","ration")==1,"Pointer failed to cancel food")
	# Losing a temporary endurance bonus changes HP, but is not incoming damage.
	await tap(KEY_E)
	var prior_hp:=health.hp
	manager.remove_status("meal_fortitude")
	items.advance(.01)
	check(health.hp<prior_hp and items.busy(),"Losing bonus HP cancelled medicine")
	items.cancel()
	# Multiple DOTs and a fractional tail with no tick.
	manager.apply_buff(Toxin)
	manager.apply_buff(load("res://gameplay/abilities/data/burning.tres"))
	check(manager.damage_forecast().size()==2,"Simultaneous effects lost")
	manager.apply_buff(load("res://gameplay/abilities/data/burning.tres"))
	var projected:=0
	for risk in manager.damage_forecast(): projected+=risk.damage
	var before_both:=health.hp
	manager.tick(1)
	check(projected==13 and before_both-health.hp==projected,"Stacked burn and poison prediction disagreed with hits")
	manager.remove_status("burning")
	var tail:=Toxin.duplicate() as Buff
	tail.duration=.5
	manager.apply_buff(tail)
	check(manager.has_buff("poison") and manager.damage_forecast().is_empty(),"Harmless fractional tail reported as damage")
	manager.remove_status("poison")
	var sword:=store.receive("player","river_sabre",1)
	check(sword==1 and store.equip("player",store.find_owned("player","river_sabre")).accepted,"No test weapon")
	manager.apply_buff(Toxin)
	check(items.begin("fire_rag"),"Could not start coating")
	manager.tick(1)
	check(not items.busy() and store.count("player","fire_rag")==2,"Periodic damage let interrupted coating commit")
	# Fatal ticks must never allow a last-frame payment or a delayed cure.
	health.hp=1
	await tap(KEY_7)
	check(work.is_busy(),"Last meal did not start")
	manager.tick(1)
	work.tick(2)
	check(not work.is_busy() and store.count("player","ration")==1 and not manager.has_buff("meal_fortitude"),"Fatal tick spent or completed a meal")
	await fixture.close()
	if failures.is_empty():print("PASS ailment recovery: timed forecasts, 960x540 HUD, keys, food and antidotes under ticks, real direct-hit/escape cancellation, unpaid coating")
	quit(0 if failures.is_empty() else 1)

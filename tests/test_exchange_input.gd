extends "res://tests/test_ui_vertical_input.gd"
## Stage the three earned caches and merchant position, then use real menus.
const Exchange:=preload("res://gameplay/frontier/expedition_exchange.gd")
const SHOP:=TownServices.MERCHANT
var hand:=str(EquipmentData.SlotType.RIGHT_HAND)

func row(id: String) -> Dictionary:
 for entry in game.guidance.journey.rows():
  if entry.id==id: return entry
 return {}

func setup_cache() -> void:
 for id in ["river.handbook","river.pack",FirstExpeditionGuide.BUNDLE]:
  var item:=game.catalog.fact(id).definition as ExplorationDiscoveryData
  game.player.position=item.pos
  check(game.progress_service.discover(item),"Missing starter cache "+id)
 game.player.position=game.session.actor_for_id(SHOP).position+Vector2.LEFT*36
 game.player.get_node("Camera2D").reset_smoothing()
 await frames()

func run() -> void:
 var fixture:=Fixture.new(self)
 game=await fixture.boot()
 await setup_cache()
 await check_boundaries()
 await fixture.close()
 root.content_scale_size=Vector2i(960,540)
 root.size=root.content_scale_size
 game=await fixture.boot(true)
 GameRuntime.instance.set_process(true)
 for enemy in game.active_enemies: enemy.process_mode=Node.PROCESS_MODE_INHERIT
 await setup_cache()
 var store:=game.session.inventory
 var blade:=store.find_owned("player","river_sabre")
 var bow:=store.find_owned(SHOP,"river_bow")
 await tap(KEY_I)
 await select_item(blade)
 await click("装备这件")
 await tap(KEY_ESCAPE)
 await tap(KEY_F)
 await click("交易与整修")
 await click("旧械换领")
 await capture("full")
 check(button_by_identity({"ui_action":"preview_exchange","definition_id":"river_bow"}).disabled,"Offered arrows with full pockets")
 await click("将口袋里的布移入背包")
 check(row("cloth").done and store.count_in("player.pack","cloth")==4,"Cloth no longer available for press")
 var snapshot:=store.snapshot()
 await click("查看猎人短矛")
 await click("再看看")
 check(snapshot==store.snapshot() and not game.progress.claims.has(Exchange.RECEIPT),"Browsing spent the issue")
 await click("查看河谷猎弓")
 await capture("confirm")
 await click("确认换领并穿戴")
 check(store.equipped("player").get(hand)==bow and store.locate(blade)==SHOP+".pack" and store.count(SHOP,"arrow")==16 and store.count_in("player.pocket","arrow")==8,"Trade did not conserve stock")
 check(not game.player.actor_context.actions.can_guard() and "无法格挡" in row("weapon").detail and "蓄力穿射" in row("training").title,"Misleading bow advice")
 check(game.progress.claims.has(Exchange.RECEIPT) and store.count("player","coin")==0,"Receipt or coin error")
 await frames()
 var hud:=game.get_node("HUDLayer")._actor_status as ActorStatusView
 check(hud.ammo_label.is_visible_in_tree() and hud.ammo_label.text=="箭 8","Missing ready ammo in compact HUD")
 await tap(KEY_F5)
 await fixture.close()
 game=await fixture.boot(true)
 store=game.session.inventory
 check(store.equipped("player").get(hand)==bow and store.locate(blade)==SHOP+".pack" and store.count(SHOP,"arrow")==16 and not Exchange.new(game.town_services).available(),"Cold load repeated exchange")
 var arrows:=store.ready_uid("player","arrow")
 check(game.inventory_actions.transfer(arrows,"player.pack",8).accepted,"Failed to stow ammo")
 await frames()
 hud=game.get_node("HUDLayer")._actor_status as ActorStatusView
 check(hud.ammo_label.text=="箭 0","HUD counted packed ammunition")
 check(not row("weapon").done and "移至口袋" in game.guidance.journey.town_goal().title,"Packed ammunition counted as ready")
 await tap(KEY_I)
 await select_item(arrows)
 await click("移至口袋")
 await tap(KEY_ESCAPE)
 check(row("weapon").done and store.count_in("player.pocket","arrow")==1,"Quick action did not respect selected quantity")
 check("工作台制6支" in row("weapon").detail,"Last shots omitted known replenishment recipe")
 check(store.pay("player",{"arrow":1},true) and store.drop_pack("player",game.region_id,game.player.position),"Detached fixture failed")
 check(not row("weapon").done and "取回" in row("weapon").detail,"Detached pack advertised usable arrows")
 check(store.recover_pack("player","player.pack"),"Could not restore carried pack")
 check(store.receive_into("player.pocket","cloth",1)==1,"Could not reproduce a filled pocket")
 var cloth:=store.ready_uid("player","cloth")
 check("整叠换位" in game.guidance.journey.town_goal().title,"Full pocket sent to an impossible transfer")
 var stale:=store.preview("player.pack","player.pocket",arrows,7)
 store.receive_into("player.pack","river_coat",40)
 snapshot=store.snapshot()
 check(not game.inventory_actions.ready_stack(stale,cloth).accepted and snapshot==store.snapshot(),"Committed a stale exchange")
 var plan:=store.preview("player.pack","player.pocket",arrows,7)
 check(not game.inventory_actions.ready_stack(plan,bow).accepted and store.snapshot()==snapshot,"Moved equipped item into pack")
 check(store.occupied_slots("player.pocket")==game.rules.pocket_capacity and store.occupied_slots("player.pack")==game.rules.pack_capacity,"Fixture needs two full containers")
 await tap(KEY_I)
 await select_item(arrows)
 await click("整叠换位")
 await tap(KEY_ESCAPE)
 check(game.inventory_screen.visible and store.snapshot()==snapshot,"Escape committed or closed both panels")
 await click("整叠换位")
 await capture("picker")
 await click_identity({"ui_action":"stow_for_swap","item_uid":cloth})
 await tap(KEY_ESCAPE)
 check(store.locate(cloth)=="player.pack" and store.locate(arrows)=="player.pocket" and store.item(arrows).quantity==7 and store.count("player","cloth")==5 and row("weapon").done,"Stack swap lost UID or merged amounts")
 check(not game.inventory_actions.ready_stack(plan,cloth).accepted,"Allowed stale double submission")
 await tap(KEY_F5)
 await fixture.close()
 game=await fixture.boot(true)
 store=game.session.inventory
 check(store.locate(cloth)=="player.pack" and store.locate(arrows)=="player.pocket" and store.count("player","arrow")==7,"Reentry lost the ready stack")
 check(store.pay("player",{"arrow":7},true) and store.receive_into("player.pocket","metal_scrap",1)==1,"Could not stage craftable ammunition")
 check(game.guidance.journey.town_goal().get("position")==GrayriverGame.WORKBENCH,"Missing real workbench direction")
 check(store.receive_into("player.pocket","metal_scrap",1)==1 and "腾出" in game.guidance.journey.town_goal().title,"Suggested crafting into two full containers without freed slots")
 await fixture.close()
 if failures.is_empty(): print("PASS issue: live stock, cancellation, shortages, ready ammunition, equipment and cold load")
 quit(0 if failures.is_empty() else 1)

func check_boundaries() -> void:
 var service:=game.town_services
 var issue:=Exchange.new(service)
 var store:=game.session.inventory
 var blade:=store.find_owned("player","river_sabre")
 var spear:=store.find_owned(SHOP,"river_spear")
 var staff:=store.find_owned(SHOP,"river_staff")
 var bow:=store.find_owned(SHOP,"river_bow")
 check(store.equip("player",blade).accepted,"No starter blade")
 var before:=store.snapshot()
 check(not issue.exchange(blade,bow,true).accepted and before==store.snapshot() and issue.available(),"Full pocket consumed bow or registration")
 check(issue.exchange(blade,spear,false).accepted and before==store.snapshot(),"Preview wrote state")
 var start:=game.player.position
 game.player.position+=Vector2.UP*260
 check(not issue.exchange(blade,spear,true).accepted and before==store.snapshot(),"Remote exchange")
 game.player.position=start
 game.progress.claims[FirstExpeditionGuide.REPORT]=true
 check(not issue.exchange(blade,spear,true).accepted,"Reopened after hand-in")
 game.progress.claims.erase(FirstExpeditionGuide.REPORT)
 for props in [{"stolen_from":"river.aida"},{"upgrade_level":1},{"coating":{"id":"fire_rag","expires_at":store.clock_seconds+60}}]:
  store.set_properties(blade,props)
  check(not issue.exchange(blade,spear,true).accepted,"Handed in protected equipment")
 store.set_properties(blade,{})
 store.remove_from(SHOP+".pack","river_staff",1)
 store.receive_into(SHOP+".pack","river_staff",1)
 before=store.snapshot()
 check(not issue.exchange(blade,staff,true).accepted and issue.available() and store.snapshot()==before,"Stale quote substituted an identical staff")
 store.remove_from("player.pocket","cloth",4)
 store.remove_from(SHOP+".pocket","arrow",19)
 before=store.snapshot()
 check(not issue.exchange(blade,bow,true).accepted and store.snapshot()==before,"Short stock partially issued arrows")
 store.receive_into("player.pack","river_coat",99)
 var committed: Array[bool]=[]
 game.session.facts.committed.connect(func(fact: Dictionary):
  if fact.kind=="trade_committed" and fact.source=="player": committed.append(game.progress.claims.has(Exchange.RECEIPT) and store.equipped("player").get(hand)==spear))
 check(issue.exchange(blade,spear,true).accepted and committed==[true],"Full pack blocked direct exchange or early fact")
 check("贯步刺武技书" in row("training").detail and row("training").action=="inventory","Ignored carried manual")
 check(not issue.exchange(spear,bow,true).accepted and store.locate(spear)=="player.gear","Duplicate exchange")

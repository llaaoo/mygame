extends "res://tests/support/input_scene_probe.gd"
## Controlled stock and work clock. Inventory selection and shortcuts use actual input events.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func select_stack(uid: String) -> void:
	await click_identity({"ui_action":"inventory_item","item_uid":uid})

func visible_button(label: String) -> Button:
	for button in root.find_children("*","Button",true,false):
		if button.is_visible_in_tree() and button.text==label: return button
	return null

func run() -> void:
	root.size=Vector2i(960,600)
	var fixture:=Fixture.new(self)
	game=await fixture.boot(true)
	var store:=game.session.inventory
	var actor:=game.player
	var work:=actor.field_work
	var needs:=game.survival.needs
	check(store.receive_into("player.pocket","ration",3)==3,"Pocket fixture rejected")
	check(store.receive_into("player.pack","ration",1)==1,"Pack fixture rejected")
	var first:=store.clean_pocket_uid("player","ration")
	var packed: String=store.entries("player.pack").filter(func(row):return row.definition=="ration")[0].uid
	var second: String=store.split_stack("player",first,1).item_uids[0]
	await tap(KEY_N)
	await select_stack(first)
	check("体力回复" in game.inventory_screen._needs_label.text and "基础×" in game.inventory_screen._needs_label.text,"N did not show the effective stamina rate")
	check("体力回复" in game.inventory_screen._state_label.text and "耐力+2" in game.inventory_screen._state_label.text,"Ration hid its stamina and endurance benefits")
	await capture("provisions-recovery")
	await click("恢复与休整")
	check(not game.inventory_screen.visible and is_instance_valid(game.ui.modal) and game.ui.modal.visible,"Inventory obscured rest rules")
	await click("返回补给")
	await frames()
	check(game.inventory_screen.visible and game.inventory_screen.mode=="supplies","Rest rules did not return to supplies")
	await tap(KEY_ESCAPE)
	await tap(KEY_N)
	await select_stack(first)
	await click("背包")
	await frames(8)
	check(game.inventory_screen.selected==first and visible_button("使用一份")==null,"Filtering lost selection or left an invisible pocket action available")
	await click("全部来源")
	await frames(8)
	check(game.inventory_screen.selected==first and visible_button("使用一份")!=null,"Clearing filters did not restore the same stack")
	await click("背包")
	await frames(8)
	await select_stack(packed)
	check(visible_button("使用一份")==null and visible_button("移至口袋")!=null,"Packed food offered to eat a different pocket stack")
	await capture("provision-packed")
	await click("全部来源")
	await frames(8)
	await select_stack(second)
	await click("使用一份")
	check(work.is_busy() and store.item(second)!=null and needs.meal.is_empty(),"Selection did not start timed work or charged early")
	work.tick(2)
	check(store.item(second)==null and store.item(first).quantity==2 and store.item(packed).quantity==1 and needs.meal=="ration","Did not consume just the selected second stack")
	await frames()
	await fixture.close()
	fixture=Fixture.new(self)
	game=await fixture.boot(true)
	store=game.session.inventory
	actor=game.player
	work=actor.field_work
	var shortcuts:=actor.skill_manager.shortcuts
	needs=game.survival.needs
	check(store.item(second)==null and store.item(first).quantity==2 and store.item(packed).quantity==1 and needs.meal=="ration" and not work.is_busy(),"Reload lost exact payment, meal or completion")

	check(store.receive_into("player.pocket","clean_water",3)==3,"Water fixture rejected")
	var water:=store.clean_pocket_uid("player","clean_water")
	var spare: String=store.split_stack("player",water,1).item_uids[0]
	shortcuts.bind_item("slot_0","clean_water")
	await tap(KEY_1)
	check(work.is_busy(),"Food type shortcut did not start")
	check(store.commit(store.preview("player.pocket","player.pack",water,2)).accepted,"Failed to invalidate source")
	work.tick(2)
	check(not work.is_busy() and store.item(spare)!=null and store.item(water).quantity==2 and needs.water_remaining==0,"Interrupted use took spare water or gave recovery")
	work.close_panel()
	shortcuts.bind_item("slot_0","clean_water",water)
	var view:=QuickslotView.item_state(actor,shortcuts.binding("slot_0"))
	check(not view.ready and view.count==0,"Bound water was ready outside the pocket")
	await tap(KEY_1)
	check(not work.is_busy() and store.item(spare)!=null,"Packed shortcut started on another stack")
	check(store.set_properties(spare,{"stolen_from":"river.enemy.service.trainer"}),"Could not mark disputed unit")
	shortcuts.bind_item("slot_0","clean_water")
	view=QuickslotView.item_state(actor,shortcuts.binding("slot_0"))
	check(not view.ready and view.count==0,"Disputed water counted as available")
	await tap(KEY_1)
	check(not work.is_busy(),"Disputed food entered work")
	await tap(KEY_N)
	await select_stack(spare)
	var button:=visible_button("使用一份")
	check(button!=null and button.disabled,"Disputed food was clickable")
	await tap(KEY_ESCAPE)
	check(store.commit(store.preview("player.pack","player.pocket",water,2)).accepted,"Could not return clean water")
	view=QuickslotView.item_state(actor,shortcuts.binding("slot_0"))
	check(view.ready and view.count==2,"Mixed stacks overstated available water")
	check(store.set_properties(spare,{}),"Could not clear test dispute")
	shortcuts.bind_item("slot_0","clean_water",water)
	await tap(KEY_1)
	check(work.is_busy(),"Valid UID shortcut refused")
	work.tick(2)
	check(store.item(spare)!=null and store.item(water).quantity==1 and needs.water_remaining>0,"Bound UID lost to earlier identical stack")

	var npc_id:="river.enemy.service.trainer"
	var npc:=game.session.actor_for_id(npc_id) as ServiceNPC
	npc.actor_context.actions.cancel("test")
	check(store.receive_into(npc_id+".pocket","clean_water",2)==2,"NPC stock unavailable")
	var original:=store.clean_pocket_uid(npc_id,"clean_water")
	var npc_spare: String=store.split_stack(npc_id,original,1).item_uids[0]
	var drink:=Action.new()
	drink.action_type=Action.ActionType.USE_ITEM
	drink.skill_id="clean_water"
	check(npc.actor_context.actions.try_action(drink).accepted and npc.actor_context.actions.busy(),"NPC could not start drinking")
	var task:=npc.get_child(npc.get_child_count()-1) as ActorItemUse
	check(store.pay_pocket_unit(npc_id,"clean_water",original),"Failed to invalidate NPC source")
	task._physics_process(.02)
	check(task.is_queued_for_deletion() and not npc.actor_context.actions.busy() and store.item(npc_spare)!=null and npc.actor_context.actions.needs.water_remaining==0,"NPC substituted spare water or remained locked")
	await fixture.close()
	if failures.is_empty(): print("PASS provision source input: selected stack, pack, ownership, reload, player and NPC interruption, bound shortcut")
	quit(0 if failures.is_empty() else 1)

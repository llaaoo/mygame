extends RefCounted
## One open counter. Quotes are ephemeral. No stock is held while the player decides.
const W:=preload("res://gameplay/foundation/ui/widgets.gd")
var service: TownServices
var screen: ExpeditionScreen
var store: InventoryService
var supplier: String

func _init(host: TownServices,view: ExpeditionScreen) -> void:
	service=host
	screen=view
	store=service.game.session.inventory
	supplier=service.market.actor_id

func quote(uid: String,path: String,keep_ammo:=false) -> Dictionary:
	var offer: Dictionary={"uid":uid,"path":path,"revisions":service._revisions(),"prices":{},"own":{},"buy":{},"missing":{},"extra":0,"fee":0,"total":0,"error":"","reserve":{},"ammo":"","keep_ammo":keep_ammo}
	if path=="dismantle":
		var preview:=store.dismantle_instance("player",uid,false)
		offer.scrap=preview.moved
		offer.error=preview.reason
		return offer
	var pack:=store.refit_materials("player",uid,path,{})
	var recipe:=_ammo_recipe(pack.own)
	if recipe:
		var supplies:=service.game.survival.supplies
		offer.ammo="%d支%s"%[supplies.craft_output(recipe),supplies.title(recipe.output_id)]
		if keep_ammo:
			offer.reserve=recipe.inputs.duplicate()
			pack=store.refit_materials("player",uid,path,offer.reserve)
	elif keep_ammo:
		offer.error="已无法留出这批原料。"
		return offer
	offer.fee=pack.costs.coin
	offer.own=pack.own
	offer.buy=pack.buy
	for key: String in offer.buy:
		var need:=int(offer.buy[key])
		var stock:=store.clean_count(supplier,key)
		if stock<need:offer.missing[key]=need-stock
		var price:=service.catalogue_price(store.definitions[key],true)
		offer.prices[key]=price
		offer.extra+=price*need
	offer.total=offer.fee+offer.extra
	var preview:=store.refit_instance("player",uid,path,supplier,offer.prices,false,offer.reserve)
	offer.error=preview.reason
	return offer

func _ammo_recipe(own: Dictionary) -> CraftingRecipe:
	var hand: String=store.equipped("player").get(str(EquipmentData.SlotType.RIGHT_HAND),"")
	var weapon:=store.equipment_definition(hand)
	if not weapon or not weapon.opener():return null
	var ammo:=weapon.opener().ammo_id
	if ammo.is_empty() or store.count("player",ammo)>0:return null
	var recipe:=service.game.survival.supplies.known_recipe_for(ammo)
	if not recipe or not recipe.ammunition or not store.can_pay("player",recipe.inputs):return null
	for key in recipe.inputs:
		if store.clean_count("player",key)-int(own.get(key,0))<int(recipe.inputs[key]):return recipe
	return null

func commit(offer: Dictionary) -> OperationResult:
	var reason:=service.reason()
	if not reason.is_empty():return OperationResult.reject(reason)
	if not service.market.equipment_services or service.market.actor_id!=supplier:return OperationResult.reject("此处不能整修。")
	reason=service.game.equipment_service.change_reason()
	if not reason.is_empty():return OperationResult.reject(reason)
	if offer!=quote(offer.uid,offer.path,offer.keep_ammo):return OperationResult.reject("报价已变，请再核对一次。")
	if not offer.error.is_empty():return OperationResult.reject(offer.error)
	if offer.path=="dismantle":return store.dismantle_instance("player",offer.uid)
	var result:=store.refit_instance("player",offer.uid,offer.path,supplier,offer.prices,true,offer.reserve)
	if result.accepted and offer.extra>0 and service.market.production_services:service.game.session.production.advance()
	return result

func _materials(amounts: Dictionary) -> String:
	var parts: PackedStringArray=[]
	for key in amounts:parts.append("%s ×%d"%[store.definitions[key].display_name,amounts[key]])
	return "、".join(parts)

func _change(uid: String,path: String) -> String:
	var changes: PackedStringArray=[]
	for row in EquipmentStatView.rows(store.equipment_definition(uid),store.next_refit(uid,path)):
		if not is_zero_approx(row.delta):
			changes.append("%s %s → %s"%[row.title,EquipmentStatView.number(row.key,row.before),EquipmentStatView.number(row.key,row.after)])
	return "   ·   ".join(changes)

func _hunt_hint(skill: String) -> String:
	var knowledge:=service.game.session.fieldcraft
	if not knowledge.knows("player","skinning"):
		return "整修作坊藏有剥取小刀和剥皮入门书。"+("之后向训练师学习取牙。" if skill=="fang_work" else "")
	if not knowledge.knows("player",skill):return "向镇中训练师学习取牙。"
	if store.find_owned("player","field_knife").is_empty():return "先带上剥取小刀。"
	return "可在西林猎犬遗骸上"+FieldcraftCatalog.default_catalog().skill(skill).title+"。"

func _bill(offer: Dictionary) -> String:
	var text:="工费 %d币"%offer.fee
	if not offer.own.is_empty():text+=" · 自备 "+_materials(offer.own)
	if not offer.buy.is_empty():
		text+="\n店补 "+_materials(offer.buy)+" · %d币"%offer.extra
	if not offer.missing.is_empty():
		text+="\n店内还缺 "+_materials(offer.missing)
		if offer.missing.has("beast_fang"):text+=" · "+_hunt_hint("fang_work")
		if offer.missing.has("beast_hide"):text+=" · "+_hunt_hint("skinning")
		if offer.missing.has("metal_scrap"):text+=" · 可拆解多余装备。"
	elif offer.error=="materials":text+=" · 还差 %d币"%(offer.total-store.clean_count("player","coin"))
	elif not offer.error.is_empty():text+=" · "+str(TownServices.ERRORS.get(offer.error,offer.error))
	return text

func show_options(uid: String,worn: bool) -> void:
	var current:=store.item(uid)
	var level:=int(current.properties.get("upgrade_level",0))
	if not worn:
		var salvage:=quote(uid,"dismantle")
		var caption:="拆解 · 获得%d金属碎料"%store.dismantle_yield("player",uid)
		screen.detail.add_child(service._item_button(caption,_confirm.bind(salvage),"dismantle",uid,not salvage.error.is_empty()))
		if not salvage.error.is_empty():screen.detail.add_child(W.label(str(TownServices.ERRORS.get(salvage.error,salvage.error)),13,true))
	if level>=3:
		screen.detail.add_child(W.label("已整修至最高阶。",14,true))
		return
	screen.detail.add_child(W.label("整修至 +%d · "%(level+1)+("首次整修后固定方向" if level==0 else "沿用原方向"),15))
	for path in EquipmentRefit.IDS:
		if not store.next_refit(uid,path):continue
		var offer:=quote(uid,path)
		var definition:=EquipmentRefit.definition(path)
		var card:=W.card(screen.detail,definition.title,_change(uid,path))
		card.add_child(W.label(_bill(offer),14))
		var text:="查看整修单 · %s · %d币"%[definition.title,offer.total]
		if not offer.missing.is_empty():text=definition.title+" · 店内缺料"
		var button:=service._item_button(text,_confirm.bind(offer),"upgrade" if path=="balanced" else "refit",uid,not offer.error.is_empty())
		button.set_meta("refit_path",path)
		card.add_child(button)

func _valid(offer: Dictionary) -> bool:
	return is_instance_valid(screen) and screen==service._screen and screen.is_visible_in_tree() and service._selected_uid==offer.uid and service._selling

func _confirm(offer: Dictionary) -> void:
	if not _valid(offer):return
	if offer!=quote(offer.uid,offer.path,offer.keep_ammo):
		service._rows(screen.search.text)
		service.game.ui.notify("报价已变，请再核对一次。")
		return
	W.clear(screen.detail)
	(screen.detail.get_parent() as ScrollContainer).scroll_vertical=0
	var item:=store.equipment_definition(offer.uid)
	var dismantle: bool=offer.path=="dismantle"
	var heading: String="拆解" if dismantle else EquipmentRefit.definition(offer.path).title
	var card:=W.card(screen.detail,heading+" · "+item.display_name)
	var caption: String
	if dismantle:
		card.add_child(W.label("拆解会永久销毁这件装备及其涂层，无法从店里买回。",14))
		card.add_child(W.label("也可按 %d币出售。"%service.price(offer.uid,false) if service.preview_trade(offer.uid,true,1).accepted else "目前无法出售。",13,true))
		caption="确认拆解 · 取回%d金属碎料"%offer.scrap
	else:
		card.add_child(W.label(_change(offer.uid,offer.path),14))
		card.add_child(W.label(_bill(offer),14))
		if not offer.ammo.is_empty():
			if offer.keep_ammo:
				card.add_child(W.label("将留出制作%s的原料，仍需到工作台加工。"%offer.ammo,14))
			else:
				card.add_child(W.label("口袋与背包都没箭。用掉这批原料后，暂时制不了%s。"%offer.ammo,14))
				var alternate:=quote(offer.uid,offer.path,true)
				if alternate.error.is_empty():
					card.add_child(service._item_button("改为留料制箭 · 共%d币"%alternate.total,_confirm.bind(alternate),"reserve_ammo",offer.uid))
		card.add_child(W.label("付款后余 %d币 · 此件今后沿用该方向。"%(store.clean_count("player","coin")-offer.total),14,true))
		caption="确认整修 · 支付%d币"%offer.total
	var back:=service._item_button("返回比较",_back.bind(offer),"cancel_refit",offer.uid)
	var actions:=HBoxContainer.new()
	card.add_child(actions)
	back.clip_text=true
	back.size_flags_stretch_ratio=.72
	actions.add_child(back)
	var accept:=service._item_button(caption,_finish.bind(offer),"confirm_refit",offer.uid)
	accept.clip_text=true
	actions.add_child(accept)
	back.grab_focus()

func _back(offer: Dictionary) -> void:
	if not _valid(offer):return
	service._detail(offer.uid)
	for button in screen.detail.find_children("*","Button",true,false):
		if button.get_meta("refit_path","")==offer.path or offer.path=="dismantle" and button.get_meta("ui_action","")=="dismantle":
			button.grab_focus()
			break

func _finish(offer: Dictionary) -> void:
	if not _valid(offer):return
	var result:=commit(offer)
	service._rows(screen.search.text)
	if not result.accepted:
		service.game.ui.notify(str(TownServices.ERRORS.get(result.reason,result.reason)))
		return
	service.game._save_progress()
	var message:="收回金属碎料 ×%d"%result.moved if offer.path=="dismantle" else "%s · 已付%d币"%[store.equipment_definition(offer.uid).display_name,offer.total]
	service.game.ui.notify(message)
	screen.status.text=message+" · "+screen.status.text

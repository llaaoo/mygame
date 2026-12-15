extends RefCounted
## One concession on an ordinary town market. Never detach an equipped item
## while showing a quote. The store commits both UIDs and the pocket load.
const RECEIPT:="river.first_exchange"
const HAND:=EquipmentData.SlotType.RIGHT_HAND
var service: TownServices
var game: GrayriverGame
var market: MarketDefinition
var store: InventoryService

func _init(host: TownServices) -> void:
	service=host
	game=host.game
	store=game.session.inventory
	market=host.market

func available() -> bool:
	return market and not market.replacements.is_empty() and game.progress.claims.has("river.pack") and not game.progress.claims.has(FirstExpeditionGuide.REPORT) and not game.progress.claims.has(RECEIPT)

func _hand() -> String:
	return str(store.equipped("player").get(str(HAND),""))

func _issue_reason(uid: String) -> String:
	if not available(): return "本次换领已经结束。"
	var reason:=service.reason()
	if not reason.is_empty(): return reason
	reason=game.equipment_service.change_reason()
	if not reason.is_empty(): return reason
	var weapon:=store.item(uid)
	if not weapon or uid!=_hand() or weapon.definition_id!=market.issue_weapon:
		return InputBindings.menu_help("先按 O 将%s穿入主手。"%store.definitions[market.issue_weapon].display_name)
	if not _plain(uid): return "只收来路清白、未强化且没有涂层的旧械。"
	return ""

func _plain(uid: String) -> bool:
	var entry:=store.item(uid)
	return entry and not entry.properties.has("stolen_from") and not entry.properties.has("upgrade_level") and not store.coating(uid)

func _stock(id: String) -> String:
	for row in store.entries(market.actor_id+".pack"):
		if row.definition==id and _plain(row.uid): return row.uid
	return ""

func exchange(worn: String,stock: String,apply: bool) -> OperationResult:
	var reason:=_issue_reason(worn)
	if not reason.is_empty(): return OperationResult.reject(reason)
	var weapon:=store.equipment_definition(stock)
	if not weapon or weapon.id not in market.replacements or not _plain(stock): return OperationResult.reject("没有这件原装旧械。")
	var amount:=0 if weapon.opener().ammo_id.is_empty() else market.ammunition_count
	if apply: store.begin_batch()
	var result:=store.trade_worn("player",market.actor_id,worn,stock,amount,apply)
	if apply:
		if result.accepted:
			var note:="萨芙收下%s，替你换上%s。"%[store.equipment_definition(worn).display_name,weapon.display_name]
			if amount>0: note+=" 另从店里领了%d支箭，已经收入口袋。"%amount
			game.progress.claim(RECEIPT,"整修铺 · 旧械换领",note,[],[])
		store.end_batch()
		if result.accepted: game._save_progress()
	return result

func show() -> void:
	var worn:=_hand()
	var reason:=_issue_reason(worn)
	var text:="「头一趟去林下，镇里肯替你补一次差价。交卷前把原装短刀带来。趁手就留着，不必换。」"
	var buttons: Array[Dictionary]=[]
	var full:=false
	for id in market.replacements:
		var uid:=_stock(id)
		var gear:=store.definitions[id] as EquipmentData
		var opening:=gear.opener()
		text+="\n\n%s　起手距离 %.0f · 基础体力 %.0f\n%s"%[gear.display_name,opening.reach,opening.stamina_cost,gear.moveset.description]
		var blocked:=reason
		if uid.is_empty(): blocked="已售罄"
		elif blocked.is_empty():
			var result:=exchange(worn,uid,false)
			if not result.accepted: blocked=result.reason
		if blocked=="capacity":
			full=true
			blocked="口袋要留出箭位"
		if not opening.ammo_id.is_empty(): text+=" 随弓领%d支箭。"%market.ammunition_count
		if not blocked.is_empty() and blocked!=reason: text+="\n"+blocked
		buttons.append({"title":"查看"+gear.display_name,"disabled":not blocked.is_empty(),"callback":_confirm.bind(worn,uid),"identity":{"ui_action":"preview_exchange","definition_id":id}})
	if not reason.is_empty(): text+="\n\n"+reason
	if full:
		var cloth:=store.ready_uid("player","cloth")
		if not cloth.is_empty() and store.is_attached("player.pack") and store.space("player.pack","cloth",store.item(cloth).properties)>=store.item(cloth).quantity:
			buttons.append({"title":"将口袋里的布移入背包","callback":_stow.bind(cloth)})
		else: text+=InputBindings.menu_help("\n\n按 I 整理口袋，给箭腾出一格。")
	buttons.append({"title":"回到整修铺","callback":service.show,"focused":true})
	game.ui.show_panel("萨芙 · 旧械换领",text,buttons)
	game.ui.modal.set_meta("exchange",self)

func _stow(uid: String) -> void:
	var item:=store.item(uid)
	if not item or item.definition_id!="cloth" or store.locate(uid)!="player.pocket" or not _issue_reason(_hand()).is_empty(): return
	var result:=game.inventory_actions.transfer(uid,"player.pack",item.quantity)
	show()
	if not result.accepted: game.ui.notify("布料未移动，请检查背包和整备条件。")

func _confirm(worn: String,stock: String) -> void:
	if not exchange(worn,stock,false).accepted:
		show()
		return
	var gear:=store.equipment_definition(stock)
	var text:="交出主手的%s，立即换上%s。无需付币，此次换领用完后只能按铺里的价钱买卖。"%[store.equipment_definition(worn).display_name,gear.display_name]
	if not gear.opener().ammo_id.is_empty(): text+="\n另领%d支箭，放入口袋。"%market.ammunition_count
	game.ui.show_panel("换领 · "+gear.display_name,text+"\n\n"+gear.moveset.describe(),[
		{"title":"确认换领并穿戴","callback":_accept.bind(worn,stock)},
		{"title":"再看看","callback":show,"focused":true}])
	game.ui.modal.set_meta("exchange",self)

func _accept(worn: String,stock: String) -> void:
	var result:=exchange(worn,stock,true)
	if not result.accepted:
		show()
		game.ui.notify("换领未完成，原物保留。"+str(TownServices.ERRORS.get(result.reason,result.reason)))
		return
	game.ui.close_modal()
	game.ui.notify("已换上"+store.equipment_definition(stock).display_name+InputBindings.menu_help(" · Tab 查看出发清单"))

class_name ExpeditionRetreat
extends RefCounted
var game: CampaignGame
var distance_query: Callable
var _quote: Dictionary={}
var _quoted_region := ""
var _quoted_point:=Vector2.INF
var _rescue_death := -1
func _init(owner_game: CampaignGame) -> void: game = owner_game
func begin() -> void:
	# Do not replace the active quote before inspect() rejects a second request.
	if game.player.field_work.is_busy():return
	game.ui.close_modal()
	if not reason().is_empty():
		game.ui.notify(reason())
		return
	if game.rules.expedition:
		_show_journey();return
	var option := FieldWorkMethod.new()
	option.id = "retreat"
	option.title = "撤回营地"
	option.duration = 3
	var methods: Array[FieldWorkMethod] = [option]
	game.player.field_work.inspect(game.player, "现场撤离", methods, func(_m): return reason(), _complete, "站定3秒，受伤、移动、施法或攻击会打断；交互键或Esc取消。不收材料，生命法力保持。")
	game.player.field_work.start_selected()
func reason() -> String:
	if game._switching or not game.ready_for_play or game.is_at_base() or game.player.health_component.is_dead: return "当前无需或无法撤离"
	return ""
func _complete(_method: FieldWorkMethod) -> bool:
	if not reason().is_empty(): return false
	game.request_travel("camp")
	return true

func _show_journey() -> void:
	var rules:=game.rules.expedition
	var distance:=float(distance_query.call()) if distance_query.is_valid() else game.player.position.distance_to(rules.base_point)
	_quote=rules.quote(distance,game.region_id!=game.rules.base_region);_quoted_region=game.region_id
	_quoted_point=game.player.position
	var methods: Array[FieldWorkMethod]=[]
	_quote.options={}
	for option: Dictionary in rules.return_options(_quote):
		var method:=FieldWorkMethod.new()
		method.id=option.id
		method.title="%s · %s小时 · 额外疲劳+%d"%[option.name,str(option.hours),option.fatigue]
		method.duration=option.seconds
		method.material_costs=option.costs.duplicate()
		option.sources=_provisions(option.costs)
		option.fingerprint=method.fingerprint()
		_quote.options[method.id]=option
		methods.append(method)
	game.player.field_work.inspect(game.player,"规划返程",methods,_journey_reason,_journey_complete,"备粮最快。没有烤饼可携水赶路，只补饮水。徒步求援无需物资。途中饱食和饮水下降，疲劳自然累积，抵达时每份饼补30饱食，每份清水补30饮水，再加行程疲劳。工期和临时效果照常推进。")

## Only the relevant clean stacks participate in this quote. A changed source
## requires a fresh choice, even if a replacement makes the totals identical.
func _provisions(costs: Dictionary) -> Array[Dictionary]:
	var sources: Array[Dictionary]=[]
	if costs.is_empty():return sources
	var store:=game.session.inventory
	for container in store.actor_containers("player"):
		for row in store.entries(container):
			if costs.has(row.definition) and not row.properties.has("stolen_from"):
				sources.append({"container":container,"item":row})
	return sources

func _journey_reason(method: FieldWorkMethod) -> String:
	if not game.session.can_advance_time():return "当前无法推进时间"
	var refused:=reason()
	if not refused.is_empty():return refused
	if _quote.is_empty() or _quoted_region!=game.region_id or not _quote.options.has(method.id):return "返程路线已变化，请重新规划"
	if game.player.position.distance_to(_quoted_point)>12:return "出发位置已变化，请关闭面板重新规划返程"
	if game.has_hostiles_near(game.player.position):return "附近仍有敌人，先脱离危险再安排返程"
	for status in game.player.get_node("BuffManager").get_active_buff_entries():
		if status.category in [Buff.Category.DEBUFF,Buff.Category.DOT,Buff.Category.CONTROL]:return "先处理有害状态再返程"
	var option: Dictionary=_quote.options[method.id]
	if method.fingerprint()!=option.fingerprint:return "返程方案已变化，请重新规划"
	if _provisions(option.costs)!=option.sources:return "随身补给已变化，请关闭面板重新规划"
	var store:=game.session.inventory
	if store.can_pay("player",option.costs):return ""
	if method.id=="journey:prepared" and store.can_pay("player",_quote.options["journey:water"].costs):
		return "烤饼不足，可改选携水赶路"
	return "清水不足，可改选徒步求援"
func _journey_complete(method: FieldWorkMethod) -> bool:
	if not _journey_reason(method).is_empty():return false
	var quote:=_quote.duplicate(true);_quote.clear()
	var supplies:=game.survival.supplies
	supplies.begin_transaction()
	if not supplies.pay(method.material_costs):
		supplies.finish_transaction(false)
		_quote=quote
		return false
	var option: Dictionary=quote.options[method.id]
	var hours:=float(option.hours)
	var food:=int(option.costs.get("ration",0))
	var water:=int(option.costs.get("clean_water",0))
	if not game.survival.advance_journey(hours,food,option.fatigue,water):
		supplies.finish_transaction(false)
		_quote=quote
		return false
	var notify:=supplies.finish_transaction(true)
	if notify.is_valid():notify.call()
	game.progress_service.record_service_result("journey.return.%d"%int(game.session.inventory.clock_seconds),"返抵河谷镇","%s，行程%s小时。消耗烤饼%d、清水%d，额外疲劳+%d。"%[option.name,str(hours),food,water,option.fatigue])
	game.session.facts.publish("journey_completed","player",{"hours":hours,"mode":method.id,"costs":option.costs.duplicate(),"fatigue":option.fatigue})
	game.request_travel("camp")
	return true
func on_defeat() -> void:
	if not game.rules.expedition or game.is_at_base():return
	game.session.expedition.pending_rescue=true
	var store:=game.session.inventory
	if game.rules.expedition.lose_pack_on_defeat and store.is_attached("player.pack") and not store.entries("player.pack").is_empty():
		if game.session.drop_pack("player"):
			game.progress_service.record_service_result("journey.recover_pack","遗失的旅行背包","背包留在"+game.current_data.title+"的败退地点。口袋与穿戴保留；M显示回收位置，亲自靠近F拾回，物品UID与余量不变。")
func rescue() -> bool:
	if game._switching or not game.player.health_component.is_dead or _rescue_death==game.progress.deaths:return false
	if game.session.expedition.pending_rescue and not resume_pending_rescue():return false
	_rescue_death=game.progress.deaths
	game.ui.close_modal();game.request_travel("camp")
	return true

func resume_pending_rescue() -> bool:
	if not game.rules.expedition or not game.session.expedition.pending_rescue:return false
	game.session.expedition.pending_rescue=false
	if not game.survival.advance_journey(game.rules.expedition.rescue_hours,0,10):
		game.session.expedition.pending_rescue=true
		return false
	return true

class_name SurvivalService
extends Node
## Scene adapter for provisions, live work and the single persistent needs model.
var game: CampaignGame
var needs := SurvivalNeeds.new()
var _loaded_vitals: Dictionary = {}
var _awaiting_vitals := false
var _notice_tier := ""
var _advancing_rest := false
var _ui_time := 0.0
var _save_time := 0.0
var supplies: CastingSupplies:
	get: return game.player.skill_manager.combinations.supplies

func _ready() -> void:
	set_process(false)
	RuntimeRegistration.register_ticker(self)
	game.player.skill_manager.cast_committed.connect(_on_cast)
	game.player.combat_component.melee_started.connect(func(): exert(.12))

func restore(data: Dictionary) -> void:
	needs.restore(data)
	_loaded_vitals = data.duplicate(true)
	_awaiting_vitals = true
	apply_recovery()

func serialize() -> Dictionary:
	var data := needs.serialize()
	data["hp"] = game.player.health_component.hp
	data["mp"] = game.player.mana_component.mp
	return data

func tick(delta: float) -> void:
	if not game.ready_for_play or game._switching or game.get_tree().paused or game.player.health_component.is_dead: return
	needs.tick(delta, game.player.stats_component.effective_stat("endurance"), game.is_at_base(),1+ActorProgression.modifier(game.player,"survival.needs"))
	apply_recovery()
	if _advancing_rest:return
	_ui_time += delta
	_save_time += delta
	if _ui_time >= .25:
		_ui_time = 0
		game.ui.set_survival_status(status_line() + ("\n" + timers_line() if not timers_line().is_empty() else ""))
		var tier := str(needs.nutrition <= 20) + str(needs.hydration <= 20) + str(needs.fatigue >= 60) + str(needs.fatigue >= 85)
		if tier != _notice_tier:
			if not _notice_tier.is_empty(): game.ui.notify(status_line() + "\nN查看补给、恢复变化和休整。")
			_notice_tier = tier
	if _save_time >= 30:
		_save_time = 0
		game._queue_save()

func apply_recovery() -> void:
	NeedsRecovery.apply(game.player,needs)

func exert(amount: float) -> void:
	needs.exert(amount, game.player.stats_component.effective_stat("endurance"))
	apply_recovery()

func _on_cast(plan: CastPlan) -> void:
	exert(plan.cost * .06)

func camp_arrival(hp: int, mp: int, was_dead: bool) -> void:
	if _awaiting_vitals:
		hp = int(_loaded_vitals.get("hp", game.player.health_component.max_hp))
		mp = int(_loaded_vitals.get("mp", game.player.mana_component.max_mp))
		was_dead = hp <= 0
		_loaded_vitals.clear()
		_awaiting_vitals = false
	if was_dead:
		needs.nutrition = maxf(needs.nutrition, 35)
		needs.hydration = maxf(needs.hydration, 35)
		needs.fatigue = minf(needs.fatigue, 60)
		needs.meal_remaining = 0
		needs.meal = ""
		needs.water_remaining = 0
		needs.tea_remaining = 0
		hp = maxi(1, game.player.health_component.max_hp / 2)
		mp = game.player.mana_component.max_mp / 2
	game.player.health_component.hp = clampi(hp, 1, game.player.health_component.max_hp)
	game.player.mana_component.mp = clampi(mp, 0, game.player.mana_component.max_mp)
	game.player.health_component.health_changed.emit(game.player.health_component.hp, game.player.health_component.max_hp)
	game.player.mana_component.notify_changed()
	apply_recovery()
	game.ui.set_survival_status(status_line() + ("\n" + timers_line() if not timers_line().is_empty() else ""))

func timers_line() -> String:
	var parts: Array[String] = []
	if needs.meal_remaining > 0: parts.append("食物%.0fs" % needs.meal_remaining)
	if needs.water_remaining > 0: parts.append("饮水%.0fs" % needs.water_remaining)
	if needs.tea_remaining > 0: parts.append("茶%.0fs" % needs.tea_remaining)
	return " · ".join(parts)

func status_line() -> String:
	return "饱食%.0f · 饮水%.0f · 疲劳%.0f%s" % [needs.nutrition, needs.hydration, needs.fatigue, " · 疲惫" if needs.fatigue >= 85 else " · 困倦" if needs.fatigue >= 60 else ""]

func _awakened() -> bool:
	return game.player.actor_context.magic.awakened

func hydration_hint() -> String:
	return "饮水不足：清水可改善法力回复。" if _awakened() else "饮水不足：先补充清水。饮水不会使未觉醒者获得魔力。"

func description() -> String:
	var recovery := needs.recovery()
	var text := status_line() + "\n\n远征中饱食约每15秒下降1，饮水每10秒下降1；疲劳随时间、施法和近战积累。耐力10以上每点降低2%消耗，最多30%。营地需要消耗为四分之一，不积累时间疲劳。暂停和离线不消耗。\n"
	text += "饱食或饮水≤20，相应自然回复降为35%；疲劳60/85时准备×1.15/1.25，85时两种自然回复再减半。不会额外扣生命，也不封锁近战、闪避或返程。\n"
	if _awakened():
		text += "当前生命自然回复×%.2f、额外%.1f/秒；法力×%.2f、额外%.1f/秒；疲劳准备×%.2f。仍遵守受伤/施法后的原回复延迟。\n" % [recovery.health_multiplier, recovery.health_bonus, recovery.mana_multiplier, recovery.mana_bonus, needs.preparation_multiplier()]
	else:
		text += "当前生命自然回复×%.2f、额外%.1f/秒；疲劳准备×%.2f。尚未觉醒：没有可恢复的法力，吃喝和休息不会授予施法资格。\n" % [recovery.health_multiplier,recovery.health_bonus,needs.preparation_multiplier()]
	if needs.meal_remaining > 0: text += "食物：%s %.0f秒\n" % [supplies.title(needs.meal), needs.meal_remaining]
	if needs.water_remaining > 0: text += "饮水恢复：%.0f秒\n" % needs.water_remaining
	if needs.tea_remaining > 0: text += "醒神茶：%.0f秒\n" % needs.tea_remaining
	text += "\n水袋共%d/%d份：饮用水%d，未净化水%d。\n" % [SurvivalCatalog.water_count(supplies), SurvivalCatalog.WATER_CAPACITY, supplies.count("clean_water"), supplies.count("dirty_water")]
	text += "普通魔法水面可洗毒，但不是可随取的饮用水。标记水源才可装水；未净化水需要炭屑过滤并煮沸。冰阻塞取水，电水危险，污染会让清水变浑。回廊排污泵修好后改善原水源。\n\n烹饪可用炭屑或已有真实火源；已觉醒者也可先以火花点燃锅旁火位，节省燃料。净水仍需1炭屑过滤。营地炉灶常燃。N查看补给，营地篝火主动休整；返营和读档不自动补满。"
	return text

func show_page() -> void:
	if game.session and game.session.supply_page.is_valid():
		game.session.supply_page.call()
		return
	var recovery := needs.recovery()
	var text := status_line() + "\n" + timers_line() + "\n\n"
	var demands: Array[String] = []
	if needs.nutrition <= 20: demands.append("饱食不足：食品可改善生命回复")
	if needs.hydration <= 20: demands.append(hydration_hint())
	if needs.fatigue >= 60: demands.append("疲劳影响准备：茶或休整可缓解")
	text += "；".join(demands) if not demands.is_empty() else "当前需求稳定，可按下一场遭遇选择补给。"
	text += ("\n额外恢复：生命%.1f/秒，法力%.1f/秒（受原回复延迟约束）。" % [recovery.health_bonus,recovery.mana_bonus]) if _awakened() else ("\n额外生命恢复%.1f/秒；尚未觉醒，补给不授予魔力。" % recovery.health_bonus)
	text += "\n"+SurvivalCatalog.CONSUMPTION_HINT+"\n\n可用补给\n"
	var buttons: Array[Dictionary] = []
	for id in SurvivalCatalog.FOODS:
		if supplies.count(id) < 1: continue
		text += "%s ×%d · %s\n" % [supplies.title(id), supplies.count(id), SurvivalCatalog.FOODS[id].text]
		buttons.append({"title": "使用：" + supplies.title(id), "callback": begin_eating.bind(id)})
	if buttons.is_empty(): text += "没有可直接使用的补给。可寻找已发现的水源、采集点、锅位或返回营地整备。\n"
	text += "\n原料：谷粮%d · 苦叶%d · 水袋%d/%d\n" % [supplies.count("grain"), supplies.count("herb"), SurvivalCatalog.water_count(supplies), SurvivalCatalog.WATER_CAPACITY]
	buttons.append({"title": "详细规则与休整说明", "callback": show_rules})
	if supplies.count("dirty_water") > 0: buttons.append({"title": "倒掉未净化水", "callback": begin_discard})
	buttons.append({"title": "继续探索", "callback": game.ui.close_modal})
	game.ui.show_panel("远征补给 · 饮食与休整", text, buttons)

func show_rules() -> void:
	game.ui.show_panel("远征补给 · 详细规则", description(), [{"title": "返回补给", "callback": show_page}, {"title": "继续探索", "callback": game.ui.close_modal}])

func method(id: String, title: String, duration: float, costs: Dictionary = {}) -> FieldWorkMethod:
	var result := FieldWorkMethod.new()
	result.id = id
	result.title = title
	result.duration = duration
	result.material_costs = costs.duplicate()
	return result

func begin_eating(id: String,uid := "") -> bool:
	var food := ProvisionCatalog.default_catalog().definition(id)
	if not food or game.player.field_work.is_busy(): return false
	if supplies.inventory_store:
		uid = supplies.inventory_store.clean_pocket_uid(supplies.actor_id,id,uid)
		if uid.is_empty():
			game.ui.notify("所选食水不可用，请检查口袋和物品归属。")
			return false
	elif not uid.is_empty(): return false
	game.ui.close_modal()
	var option := method("eat:" + id, "使用" + supplies.title(id), food.seconds, {id: 1})
	_open(game.player, [option], SurvivalCatalog.CONSUMPTION_HINT + food.description, null, uid)
	return game.player.field_work.start_selected()

func begin_discard() -> void:
	game.ui.close_modal()
	var option := method("discard", "倒掉全部未净化水", .6, {"dirty_water": supplies.count("dirty_water")})
	_open(game.player, [option], "先倒掉浑水，才有空间重新装水。")
	game.player.field_work.start_selected()

func mount(spec: SurvivalStationData) -> void:
	var node := game.builder._add_interaction(spec.title, spec.pos, Callable(), "mechanism" if spec.kind in ["cook", "water"] else "note")
	node.set_meta("survival_station", spec)
	if spec.kind=="forage": node.harvest_ready_query=harvest_ready.bind(spec.id)
	node.callback = inspect.bind(node, spec)
	if spec.kind == "cook" and not spec.lit:
		var marker := Label.new()
		marker.name = "FuelHint"
		marker.mouse_filter=Control.MOUSE_FILTER_IGNORE
		marker.text = "干柴火位：火花点燃"
		marker.position = spec.heat_offset + Vector2(-70, -30)
		marker.add_theme_font_size_override("font_size", 11)
		node.add_child(marker)
		SurfaceManager.instance.apply_area(node.global_position + spec.heat_offset, 0, [], "伙房干柴", "oiled", 3600)

func mount_rest(node: ExplorationInteractable) -> void:
	node.set_meta("survival_rest", true)
	node.callback = inspect_rest.bind(node)

func inspect_field_rest(node: ExplorationInteractable) -> void:
	if game.rules.physical_inventory:
		_open(node,[method("sleep:1","前哨休息1小时 · 烤饼1 / 清水1",2.4,{"ration":1,"clean_water":1})],"野外仅可短休1小时；附近敌人或有害状态会阻止休息。")
		return
	_open(node, [method("rest:short", "野外短休3秒：生命+40/法力+30/疲劳-25", 3)], "短休消耗饱食5、饮水10；敌人、移动和其他动作仍会打断。不提供粗食或充分休整。旁边锅位仍需燃料或实际火源。")

func field_rest_available(node: Node2D) -> bool:
	var id := str(node.get_meta("survival_field_rest", ""))
	for facility in game.current_data.facilities:
		if facility.id == id and facility.service == "outpost" and game.progress.claims.has(id): return true
	return false

func inspect_rest(node: ExplorationInteractable) -> void:
	if not game.rules.physical_inventory:
		_open(node, [method("rest:short", "短休3秒：生命+40/法力+30/疲劳-25", 3), method("rest:full", "充分休整6秒：恢复生命法力/疲劳归零", 6), method("basic", "营地粗食2秒：饱食与饮水至少60", 2)], "旧验证场休整。")
		return
	var options: Array[FieldWorkMethod]=[]
	for hours in [1,3,6]:
		var portions:=ceili(hours/3.0)
		options.append(method("sleep:%d"%hours,"休息%d小时 · 烤饼%d / 清水%d"%[hours,portions,portions],2.0+hours*.4,{"ration":portions,"clean_water":portions}))
	options.append(method("basic","营地粗食：饱食、饮水至少60（不恢复生命法力）" if _awakened() else "营地粗食：饱食、饮水至少60（不直接恢复生命，不授予魔力）",2))
	var recovery_text: String="另每小时恢复20%生命、25%法力、降低15疲劳。" if _awakened() else "另每小时恢复20%生命、降低15疲劳；尚未觉醒，没有可恢复的法力，休息不会使人觉醒。"
	_open(node,options,WorldTime.instance.stamp()+"。选项按游戏小时推进；准备可中断，成功才扣补给。自然恢复继续推进；"+recovery_text+"补给维持饱食饮水；食物药效、涂层、采集与服务时段同时推进。敌人附近、燃烧或中毒时不能睡眠。")

func inspect(node: ExplorationInteractable, spec: SurvivalStationData) -> void:
	if not _available(node, spec): return
	game.progress.claims["seen." + spec.id] = true
	game._queue_save()
	var options: Array[FieldWorkMethod] = []
	var guide := ""
	match spec.kind:
		"cook":
			guide = "点燃锅旁干柴可省1炭屑燃料；净水的过滤炭屑仍需。避开燃烧格，在锅80范围内操作。火源失效会取消，不额外收料。营地常燃；茶与汤需记录。"
			for id in SurvivalCatalog.RECIPES:
				var recipe: Dictionary = SurvivalCatalog.RECIPES[id]
				options.append(method("cook:" + id, "过滤并煮沸" if id == "purify" else "制作" + supplies.title(recipe.output), 3, cooking_cost(id, node, spec)))
		"water":
			var water := water_quality(node, spec)
			var count := maxi(0, SurvivalCatalog.WATER_CAPACITY - SurvivalCatalog.water_count(supplies))
			options.append(method("fill:" + water + ":" + str(count), "水源暂不可取" if water == "blocked" else "装水袋：" + supplies.title(water) + " ×" + str(count), 1.5))
			guide = "冰面需先融化，导电需先消退或断路。污染会产生未净化水。水袋满时可在N饮用或倒掉浑水。"
		"forage":
			options.append(method("harvest", "采集：" + supplies.describe_cost(spec.harvest), 2))
			guide = "采后需要%.0f个游戏小时再生；休息会推进再生，切区、读档不立即补货。暂停与离线不推进。"%spec.regeneration_hours
	_open(node, options, guide, spec)

func _open(node: Node2D, options: Array[FieldWorkMethod], guide: String, spec: SurvivalStationData = null, source_uid := "") -> void:
	game.player.field_work.inspect(node, "远征补给", options, _reason.bind(node, spec, source_uid), _complete.bind(node, spec, source_uid), guide)

func _available(node: Node2D, spec: SurvivalStationData) -> bool:
	if game._switching or game.player.health_component.is_dead or not is_instance_valid(node) or not node.is_inside_tree(): return false
	if node == game.player: return spec == null
	return node.get_parent() == game.region_root and ((spec != null and node.has_meta("survival_station") and node.get_meta("survival_station") == spec and spec in game.current_data.survival_stations) or (spec == null and ((game.is_at_base() and node.get_meta("survival_rest", false)) or field_rest_available(node))))

func has_heat(node: Node2D, spec: SurvivalStationData) -> bool:
	return spec.lit or SurfaceManager.instance.surface_at(node.global_position + spec.heat_offset).get("state", "dry") == "burning"

func cooking_cost(id: String, node: Node2D, spec: SurvivalStationData) -> Dictionary:
	var costs: Dictionary = SurvivalCatalog.RECIPES[id].inputs.duplicate()
	if not has_heat(node, spec): costs["charcoal"] = int(costs.get("charcoal", 0)) + 1
	return costs

func water_quality(node: Node2D, spec: SurvivalStationData) -> String:
	var state: String = SurfaceManager.instance.surface_at(node.global_position).get("state", "dry")
	if state == "poisoned": return "dirty_water"
	if state in ["frozen", "electrified", "burning", "steam", "oiled"]: return "blocked"
	return "clean_water" if spec.clean or (not spec.cleaned_by_claim.is_empty() and game.progress.claims.has(spec.cleaned_by_claim)) else "dirty_water"

func _reason(option: FieldWorkMethod, node: Node2D, spec: SurvivalStationData, source_uid := "") -> String:
	if not _available(node, spec) or node.global_position.distance_to(game.player.global_position) > PlayerFieldWork.RANGE: return "补给点已不可用"
	var parts := option.id.split(":")
	match parts[0]:
		"eat":
			if node != game.player or parts.size() != 2 or not ProvisionCatalog.default_catalog().definition(parts[1]) or option.material_costs != {parts[1]: 1}: return "食物配置已变化"
			if supplies.inventory_store:
				if source_uid.is_empty() or supplies.inventory_store.clean_pocket_uid(supplies.actor_id,parts[1],source_uid).is_empty(): return "所选食水已不可用，请重新选择"
				return ""
			return "" if source_uid.is_empty() and supplies.can_pay_combat(option.material_costs) else "先把食物移入随身口袋"
		"discard":
			if node != game.player or supplies.count("dirty_water") <= 0 or option.material_costs != {"dirty_water": supplies.count("dirty_water")}: return "没有可倒掉的未净化水"
		"cook":
			if not spec or spec.kind != "cook" or parts.size() != 2 or not SurvivalCatalog.RECIPES.has(parts[1]): return "烹饪配置无效"
			var recipe: Dictionary = SurvivalCatalog.RECIPES[parts[1]]
			if not str(recipe.unlock).is_empty() and not game.progress.claims.has(recipe.unlock): return "尚未学会：在档案室寻找醒神茶，在回廊寻找炖汤记录"
			if option.material_costs != cooking_cost(parts[1], node, spec): return "火源已变化，请重新选择，未扣材料"
		"fill":
			if not spec or spec.kind != "water" or parts.size() != 3: return "水源配置无效"
			var quality := water_quality(node, spec)
			if quality == "blocked": return "水源冻结、导电或被其他介质覆盖，暂不可取水"
			if quality != parts[1]: return "水质已变化，请重新查看"
			var count := SurvivalCatalog.WATER_CAPACITY - SurvivalCatalog.water_count(supplies)
			if count <= 0 or count != int(parts[2]): return "水袋容量已变化或已满，N可饮用或倒掉浑水"
		"harvest":
			if not spec or spec.kind != "forage": return "采集点已失效"
			if needs.harvests.has(spec.id): return "尚在再生：%.0f秒" % needs.harvests[spec.id]
		"sleep":
			if not game.session.can_advance_time():return "当前无法推进时间"
			if not game.rules.physical_inventory or not (game.is_at_base() and node.get_meta("survival_rest",false)) and not field_rest_available(node): return "需要安全篝火或前哨"
			if parts.size()!=2 or parts[1] not in ["1","3","6"]: return "未知休息时长"
			if field_rest_available(node) and parts[1]!="1": return "野外前哨只能休息1小时"
			if game.has_hostiles_near(node.global_position): return "附近仍有敌人，不能休息"
			for status in game.player.get_node("BuffManager").get_active_buff_entries():
				if status.category in [Buff.Category.DEBUFF,Buff.Category.DOT,Buff.Category.CONTROL]: return "先处理有害状态，再休息"
			var portions:=ceili(int(parts[1])/3.0)
			if option.material_costs!={"ration":portions,"clean_water":portions}: return "休息补给已变化"
		"rest", "basic":
			if not game.is_at_base() or not node.get_meta("survival_rest", false):
				if not field_rest_available(node) or option.id != "rest:short": return "需要营地篝火；前哨仅可短休"
			if parts[0] == "rest" and (parts.size() != 2 or parts[1] not in ["short", "full"]): return "未知休整方式"
		_:
			return "未知补给操作"
	return "" if supplies.can_pay(option.material_costs) else "材料不足"

func _complete(option: FieldWorkMethod, node: Node2D, spec: SurvivalStationData, source_uid := "") -> bool:
	if not _reason(option, node, spec, source_uid).is_empty(): return false
	var parts := option.id.split(":")
	supplies.begin_transaction()
	var paid := supplies.pay_provision(parts[1],source_uid) if parts[0]=="eat" else supplies.pay(option.material_costs)
	if not paid:
		supplies.finish_transaction(false)
		return false
	var outputs: Dictionary={}
	if parts[0]=="cook": outputs={SurvivalCatalog.RECIPES[parts[1]].output:1}
	elif parts[0]=="fill": outputs={parts[1]:int(parts[2])}
	elif parts[0]=="harvest":
		outputs=spec.harvest.duplicate()
		if outputs.has("herb"): outputs.herb+=clampi(int(ActorProgression.modifier(game.player,"harvest.herbs")),0,1)
	var before: Dictionary={}
	for key in outputs: before[key]=supplies.count(key)
	supplies.grant(outputs)
	for key in outputs:
		if supplies.count(key)-before[key]!=outputs[key]:
			supplies.finish_transaction(false)
			game.ui.notify("空间不足，未消耗材料。")
			return false
	match parts[0]:
		"eat":
			needs.consume(parts[1])

		"harvest":
			needs.harvests[spec.id] = spec.regeneration_hours*3600.0/WorldTime.instance.time_scale
		"basic":
			needs.nutrition = maxf(needs.nutrition, 60)
			needs.hydration = maxf(needs.hydration, 60)
		"sleep":
			var hours:=int(parts[1])
			if not _advance_hours(hours):
				supplies.finish_transaction(false)
				return false
			needs.nutrition=clampf(needs.nutrition+float(option.material_costs.get("ration",0))*30,0,100)
			needs.hydration=clampf(needs.hydration+float(option.material_costs.get("clean_water",0))*30,0,100)
			needs.fatigue=maxf(0,needs.fatigue-hours*(15+ActorProgression.modifier(game.player,"rest.fatigue")))
			game.player.heal(roundi(game.player.health_component.max_hp*.2*hours),"rest")
			game.player.restore_mp(roundi(game.player.mana_component.max_mp*.25*hours),"rest")
			game.ui.notify("休息结束 · "+WorldTime.instance.stamp())
		"rest":
			var full := parts[1] == "full"
			needs.nutrition = maxf(0, needs.nutrition - (20 if full else 5))
			needs.hydration = maxf(0, needs.hydration - (25 if full else 10))
			needs.fatigue = 0 if full else maxf(0, needs.fatigue - 25)
			if full:
				var hp := game.player.health_component.hp
				var mp := game.player.mana_component.mp
				game._restore_player()
				game.player.health_component.recovered.emit(float(maxi(0, game.player.health_component.hp - hp)), "rest")
				game.player.mana_component.recovered.emit(float(maxi(0, game.player.mana_component.mp - mp)), "rest")
			else:
				game.player.heal(40, "rest")
				game.player.restore_mp(30, "rest")
	var notify := supplies.finish_transaction(true)
	apply_recovery()
	if notify.is_valid(): notify.call()
	if parts[0] in ["cook","harvest"]: game.session.facts.publish("resource_harvested" if parts[0]=="harvest" else "recipe_crafted","player",{"site":spec.id,"method":option.id})
	game.session.facts.publish("field_work_completed","player",{"method":option.id,"kind":parts[0],"site":spec.id if spec else ""})
	game._save_progress()
	game.ui.set_survival_status(status_line() + ("\n" + timers_line() if not timers_line().is_empty() else ""))
	game.ui.notify("完成：" + option.title + (" · "+WorldTime.instance.stamp() if parts[0]=="sleep" else "") + "\n" + status_line())
	return true

func harvest_ready(id: String) -> bool: return not needs.harvests.has(id)

func _advance_hours(hours: float) -> bool:
	if _advancing_rest:return false
	_advancing_rest=true
	var advanced:=game.session.advance_rest_time(hours*3600.0/WorldTime.instance.time_scale)
	_advancing_rest=false
	return advanced

## Travel advances the same campaign clock/effects as rest, without flat rest healing.
func advance_journey(hours: float,portions: int,fatigue: float,water_portions := -1) -> bool:
	if not _advance_hours(hours):return false
	needs.nutrition=clampf(needs.nutrition+portions*30,0,100)
	var drinks:=portions if water_portions<0 else water_portions
	needs.hydration=clampf(needs.hydration+drinks*30,0,100)
	needs.fatigue=clampf(needs.fatigue+fatigue,0,100)
	apply_recovery()
	return true

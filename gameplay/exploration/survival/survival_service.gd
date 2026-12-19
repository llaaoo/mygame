class_name SurvivalService
extends Node
## Scene adapter for provisions, live work and the single persistent needs model.
const BROTH_REST := "sleep:1:broth"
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
	if game._switching or game.get_tree().paused: return
	if not game.ready_for_play or game.player.health_component.is_dead:
		if _advancing_rest: needs.advance_harvests(delta)
		return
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
			if not _notice_tier.is_empty():
				var hint:="N 查看补给和休整"
				if needs.hydration<=20: hint=hydration_hint()
				elif needs.nutrition<=20: hint="饥饿使生命回复变慢，找安全处吃点东西。"
				elif needs.fatigue>=60: hint="疲劳拖慢体力回复，可喝茶或找地方休息。"
				game.ui.notify(status_line()+"\n"+hint)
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
	var resources:="体力和法力" if _awakened() else "体力"
	return "缺水使%s回复变慢，按 N 喝水或去清洁水源就地饮用。"%resources if game.rules.tactical_combat else "缺水使法力回复变慢，按 N 补水。"

func stamina_hint() -> String:
	var data:=ActorProgression.stamina_values(game.player)
	return "体力回复 %.1f/秒 · 基础×%.2f"%[data.regeneration,data.needs_multiplier]

func cooking_uses(item_id: String) -> Array[String]:
	var uses: Array[String]=[]
	for recipe: Dictionary in SurvivalCatalog.RECIPES.values():
		if not recipe.inputs.has(item_id): continue
		if not str(recipe.unlock).is_empty() and not game.progress.claims.has(recipe.unlock): continue
		uses.append("锅灶 · "+supplies.title(recipe.output)+"（"+supplies.describe_cost(recipe.inputs,true)+"）")
	if item_id=="charcoal": uses.append("野外冷锅每锅另用1份炭屑生火")
	if game.rules.physical_inventory:
		if item_id=="broth": uses.append("短休1小时 · 醒后喝汤，替换原餐食")
		if item_id in ["clean_water","ration"]: uses.append("休息或备粮返程 · 每份需烤饼和清水各1")
	return uses

func description() -> String:
	var recovery := needs.recovery()
	var text := status_line() + "\n\n"
	if game.rules.tactical_combat:
		var loss:=SurvivalNeeds.loss_factor(game.player.stats_component.effective_stat("endurance"),1+ActorProgression.modifier(game.player,"survival.needs"))
		text+=stamina_hint()+"，按脱离格挡和消耗延迟后的速度计算。\n"
		text+="按当前装备和特长，攻击、闪避、成功格挡和冲刺每花100体力，额外消耗%.2f饱食、%.2f饮水。\n"%[loss,3*loss]
		text+="饮水≤20时基础体力回复只剩35%。疲劳达到60、85时再乘0.75、0.5。烤饼或炖汤与清水可以同时生效。\n"
	text+="野外饱食每15秒下降1，饮水每10秒下降1。耐力超过10后每点减耗2%，最多30%。安全区只消耗四分之一，不积累时间疲劳。暂停和离线不消耗。\n"
	text+="饱食、饮水≤20分别使生命、法力自然回复降到35%。疲劳达到60、85时施法准备时间乘1.15、1.25，85时两种自然回复再减半。饥渴不会直接扣生命。\n"
	if _awakened():
		text += "当前生命自然回复×%.2f、额外%.1f/秒；法力×%.2f、额外%.1f/秒；疲劳准备×%.2f。仍遵守受伤/施法后的原回复延迟。\n" % [recovery.health_multiplier, recovery.health_bonus, recovery.mana_multiplier, recovery.mana_bonus, needs.preparation_multiplier()]
	else:
		text += "当前生命自然回复×%.2f、额外%.1f/秒；疲劳准备×%.2f。尚未觉醒：没有可恢复的法力，吃喝和休息不会授予施法资格。\n" % [recovery.health_multiplier,recovery.health_bonus,needs.preparation_multiplier()]
	if needs.meal_remaining > 0: text += "食物：%s %.0f秒\n" % [supplies.title(needs.meal), needs.meal_remaining]
	if needs.water_remaining > 0: text += "饮水恢复：%.0f秒\n" % needs.water_remaining
	if needs.tea_remaining > 0: text += "醒神茶：%.0f秒\n" % needs.tea_remaining
	text += "\n水袋共%d/%d份，饮用水%d，未净化水%d。\n" % [SurvivalCatalog.water_count(supplies), supplies.water_capacity(), supplies.count("clean_water"), supplies.count("dirty_water")]
	text += "只有标记水源能取水。冰冻或导电时不能取水。污染会让清水变浑，浑水可能使人中毒。冷锅每锅用1份炭屑生火，借火可省这份燃料。每净化1份水还需1份炭屑过滤。"
	if game.rules.physical_inventory:
		text+="\n在水源可就地喝水。在锅灶可一次做两份。休息每3小时用1份饼和清水，不足3小时也用1份。炖汤可单独用来短休1小时，醒来喝汤再出发。"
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
	text += "\n原料：谷粮%d · 苦叶%d · 水袋%d/%d\n" % [supplies.count("grain"), supplies.count("herb"), SurvivalCatalog.water_count(supplies), supplies.water_capacity()]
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
	match id.get_slice(":",0):
		"drink","eat": result.animation_id=&"use"
		"fill_one": result.animation_id=&"work_gather"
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
	_open(game.player, [option], SurvivalCatalog.CONSUMPTION_HINT + food.use_hint(_awakened()), null, uid)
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
		marker.text = "干柴火位 · 冷锅可用炭屑"
		marker.position = spec.heat_offset + Vector2(-70, -30)
		marker.add_theme_font_size_override("font_size", 11)
		node.add_child(marker)
		SurfaceManager.instance.apply_area(node.global_position + spec.heat_offset, 0, [], "伙房干柴", "oiled", 3600)

func mount_rest(node: ExplorationInteractable) -> void:
	node.set_meta("survival_rest", true)
	node.callback = inspect_rest.bind(node)

func inspect_field_rest(node: ExplorationInteractable) -> void:
	if game.rules.physical_inventory:
		_open_sleep(node,true)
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
	_open_sleep(node,false)

func _open_sleep(node: ExplorationInteractable,field: bool) -> void:
	var options: Array[FieldWorkMethod]=[]
	for hours in [1,3,6]:
		if field and hours>1: break
		var portions:=ceili(hours/3.0)
		options.append(method("sleep:%d"%hours,"休息 %d 小时 · 饼和清水"%hours,2.0+hours*.4,{"ration":portions,"clean_water":portions}))
	if not field:
		options.append(method("basic","营地粗食 · 饱食、饮水至少60，不直接治疗",2))
	options.append(method(BROTH_REST,"炖汤短休 1 小时 · 醒后喝汤，替换原餐食",2.4,{"broth":1}))
	var recovery:="每小时额外恢复20%%生命%s，减轻%.0f疲劳。"%["和25%法力" if _awakened() else "",_rest_relief()]
	var guide:=("前哨只能休息1小时。" if field else "")+"附近有敌人或身上有害状态时不能睡眠。休息会推进工期、药效、涂层、采集和营业时间。"+recovery
	guide+="\n每份饼和清水补充饱食、饮水各30。炖汤短休不另扣饼水，醒后喝掉一份汤。"+ProvisionCatalog.default_catalog().definition("broth").use_hint(_awakened())
	_open(node,options,guide)

func _rest_relief() -> float:
	return 15+ActorProgression.modifier(game.player,"rest.fatigue")

func inspect(node: ExplorationInteractable, spec: SurvivalStationData) -> void:
	if not _available(node, spec): return
	game.progress.claims["seen." + spec.id] = true
	game._queue_save()
	var options: Array[FieldWorkMethod] = []
	var guide := ""
	match spec.kind:
		"cook":
			guide = "冷锅每锅用1份炭屑生火。常燃炉灶或锅旁火位已点燃时免燃料。净水每份另用1份炭屑过滤。火源变化会取消，不额外收料。"
			if game.rules.physical_inventory: guide+="\n切换到双份，一锅共用燃料。准备更久，完成前打断不扣料。"
			for portions: int in [1,2]:
				if portions==2 and not game.rules.physical_inventory: break
				for id: String in SurvivalCatalog.RECIPES:
					var recipe: Dictionary=SurvivalCatalog.RECIPES[id]
					var title: String="过滤煮沸 · 饮用水" if id=="purify" else "制作"+supplies.title(recipe.output)
					title+=" ×%d · "%portions+("已有火源" if has_heat(node,spec) else "含生火炭屑1")
					var key:="cook:"+id+(":2" if portions==2 else "")
					options.append(method(key,title,4.5 if portions==2 else 3.0,cooking_cost(id,node,spec,portions)))
		"water":
			var water := water_quality(node, spec)
			var count := _water_space()
			var title := "水源暂不可取" if water=="blocked" else "水袋已满" if count==0 else "装满水袋 · "+supplies.title(water)+" ×"+str(count)
			options.append(method("fill:%s:%d"%[water,count],title,1.5))
			guide = "水袋共用容量。浑水需用炭屑过滤煮沸。冰面需先融化，导电需先消退或断路。"
			if game.rules.physical_inventory and water!="blocked":
				var drink:=ProvisionCatalog.default_catalog().definition(water)
				var warning:=" · 有中毒风险" if water=="dirty_water" else ""
				options.append(method("drink:"+water,"就地饮水 · 饮水+%.0f"%drink.hydration+warning,drink.seconds))
				if count>1: options.append(method("fill_one:%s:%d"%[water,count],"只装一份 · "+supplies.title(water),1.0))
				guide+="\n就地饮水不动水袋，直接饮用此处的水。"+drink.use_hint(_awakened())
		"forage":
			options.append(method("harvest", "采集：" + supplies.describe_cost(_harvest(spec)), 2))
			guide = "采后需要%.0f个游戏小时再生；休息会推进再生，切区、读档不立即补货。暂停与离线不推进。"%spec.regeneration_hours
	_open(node, options, guide, spec)

func _open(node: Node2D, options: Array[FieldWorkMethod], guide: String, spec: SurvivalStationData = null, source_uid := "") -> void:
	var quotes: Dictionary={}
	for option in options:
		quotes[option]={"method":option.fingerprint(),"sources":_sources(option),"outputs":_outputs(option,spec)}
	game.player.field_work.inspect(node, "远征补给", options, _reason.bind(node, spec, source_uid, quotes), _complete.bind(node, spec, source_uid, quotes), guide)

func _sources(option: FieldWorkMethod) -> Array[Dictionary]:
	# Eating binds one explicit pocket UID, independent of other stacks of the same food.
	if not supplies.inventory_store or option.id.begins_with("eat:"): return []
	return supplies.inventory_store.cost_sources(supplies.actor_id,option.material_costs)

func _water_space() -> int:
	return maxi(0,supplies.water_capacity()-SurvivalCatalog.water_count(supplies))

func _harvest(spec: SurvivalStationData) -> Dictionary:
	var result:=spec.harvest.duplicate()
	if result.has("herb"): result.herb+=clampi(int(ActorProgression.modifier(game.player,"harvest.herbs")),0,1)
	return result

func _outputs(option: FieldWorkMethod,spec: SurvivalStationData) -> Dictionary:
	var parts:=option.id.split(":")
	match parts[0]:
		"cook": return {SurvivalCatalog.RECIPES[parts[1]].output:2 if parts.size()==3 else 1}
		"fill": return {parts[1]:int(parts[2])}
		"fill_one": return {parts[1]:1}
		"harvest": return _harvest(spec)
	return {}

func _available(node: Node2D, spec: SurvivalStationData) -> bool:
	if game._switching or game.player.health_component.is_dead or not is_instance_valid(node) or not node.is_inside_tree(): return false
	if node == game.player: return spec == null
	if node.get_parent()!=game.region_root or not node is ExplorationInteractable or not node.visible_from(game.player): return false
	if not spec: return (game.is_at_base() and node.get_meta("survival_rest",false)) or field_rest_available(node)
	return node.has_meta("survival_station") and node.get_meta("survival_station")==spec and spec in game.current_data.survival_stations and game.progress.condition_query.claims_satisfied(spec.required_claims)

func has_heat(node: Node2D, spec: SurvivalStationData) -> bool:
	return spec.lit or SurfaceManager.instance.surface_at(node.global_position + spec.heat_offset).get("state", "dry") == "burning"

func cooking_cost(id: String, node: Node2D, spec: SurvivalStationData, portions := 1) -> Dictionary:
	return SurvivalCatalog.cooking_inputs(id,portions,has_heat(node,spec))

func water_quality(node: Node2D, spec: SurvivalStationData) -> String:
	var state: String = SurfaceManager.instance.surface_at(node.global_position).get("state", "dry")
	if state == "poisoned": return "dirty_water"
	if state in ["frozen", "electrified", "burning", "steam", "oiled"]: return "blocked"
	return "clean_water" if spec.clean or (not spec.cleaned_by_claim.is_empty() and game.progress.claims.has(spec.cleaned_by_claim)) else "dirty_water"

func unsafe_ground() -> bool:
	# A temporary immunity may expire during a time skip.
	var point:=game.player.global_position
	var surfaces:=SurfaceManager.instance
	if surfaces.danger_at(point)>0: return true
	return SurfaceManager.cell_at(point) in GameRuntime.instance.get_simulation_runtime().pending_ignitions()

func _reason(option: FieldWorkMethod, node: Node2D, spec: SurvivalStationData, source_uid: String, quotes: Dictionary, commit := false) -> String:
	if not _available(node, spec) or node.global_position.distance_to(game.player.global_position) > PlayerFieldWork.RANGE: return "补给点已不可用"
	if not quotes.has(option) or quotes[option].method!=option.fingerprint(): return "作业方案已变化，请重新调查"
	var quote: Dictionary=quotes[option]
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
			if not spec or spec.kind != "cook" or not SurvivalCatalog.RECIPES.has(parts[1]): return "烹饪配置无效"
			var recipe: Dictionary = SurvivalCatalog.RECIPES[parts[1]]
			if not str(recipe.unlock).is_empty() and not game.progress.claims.has(recipe.unlock): return _recipe_hint(recipe.unlock)
			if option.material_costs != cooking_cost(parts[1],node,spec,quote.outputs[recipe.output]): return "火源已变化，请重新调查，未扣材料"
		"fill", "fill_one", "drink":
			if not spec or spec.kind != "water": return "水源配置无效"
			var quality := water_quality(node, spec)
			if quality == "blocked": return "水源冻结、导电或被其他介质覆盖，暂不可取水"
			if quality != parts[1]: return "水质已变化，请重新查看"
			if parts[0]!="drink":
				var count:=_water_space()
				if count<=0: return "水袋已满，可切换到就地饮水" if game.rules.physical_inventory else "水袋已满"
				if count!=int(parts[2]): return "水袋余量已变化，请重新调查"
		"harvest":
			if not spec or spec.kind != "forage": return "采集点已失效"
			if needs.harvests.has(spec.id): return "尚在再生：%.0f秒" % needs.harvests[spec.id]
		"sleep":
			if not game.session.can_advance_time():return "当前无法推进时间"
			if not game.rules.physical_inventory or not (game.is_at_base() and node.get_meta("survival_rest",false)) and not field_rest_available(node): return "需要安全篝火或前哨"
			if field_rest_available(node) and parts[1]!="1": return "野外前哨只能休息1小时"
			if unsafe_ground(): return "脚下有危险，请移到安全地面再休息"
			if game.has_hostiles_near(node.global_position) or game.has_hostiles_near(game.player.global_position): return "附近仍有敌人，不能休息"
			for status in game.player.get_node("BuffManager").get_active_buff_entries():
				if status.category in [Buff.Category.DEBUFF,Buff.Category.DOT,Buff.Category.CONTROL]: return "先处理有害状态，再休息"
		"rest", "basic":
			if not game.is_at_base() or not node.get_meta("survival_rest", false):
				if not field_rest_available(node) or option.id != "rest:short": return "需要营地篝火；前哨仅可短休"
			if parts[0] == "rest" and (parts.size() != 2 or parts[1] not in ["short", "full"]): return "未知休整方式"
		_:
			return "未知补给操作"
	if quote.sources!=_sources(option): return "补给实物已变化，请关闭面板重新调查"
	if not supplies.can_pay(option.material_costs):
		if parts[0]=="sleep" and option.id!=BROTH_REST and supplies.usable_count("broth")>0: return "粮水不足，可切换到炖汤短休"
		return "材料不足"
	if quote.outputs!=_outputs(option,spec): return "产量已变化，请重新调查"
	var store:=supplies.inventory_store
	if store and not quote.outputs.is_empty():
		# Avoid copying inventory at physics frequency. Recheck unconditionally at commit.
		var actor:=supplies.actor_id
		var revision:=[store.container_revision(actor+".pocket"),store.container_revision(actor+".pack"),store.is_attached(actor+".pack"),supplies.water_capacity()]
		if commit or quote.get("revision",[])!=revision:
			var preview:=store.preview_receive(actor,quote.outputs) if option.material_costs.is_empty() else store.preview_craft(actor,option.material_costs,quote.outputs)
			quote.revision=revision
			quote.reason="" if preview.accepted else "空间不足，先给产物腾出位置" if preview.reason=="capacity" else "无法取得这批物资"
		return quote.reason
	return ""

func _recipe_hint(unlock: String) -> String:
	var fact:=game.catalog.fact(unlock)
	if fact.is_empty(): return "尚未读到这份食谱"
	var region: ExplorationRegionData=game.catalog.regions[fact.region]
	return "先到%s寻找《%s》"%[region.title,fact.title]

func _complete(option: FieldWorkMethod, node: Node2D, spec: SurvivalStationData, source_uid: String, quotes: Dictionary) -> bool:
	if not _reason(option, node, spec, source_uid, quotes, true).is_empty(): return false
	var parts := option.id.split(":")
	var outputs: Dictionary=quotes[option].outputs
	quotes.clear()
	supplies.begin_transaction()
	var paid := supplies.pay_provision(parts[1],source_uid) if parts[0]=="eat" else supplies.pay(option.material_costs)
	if not paid:
		supplies.finish_transaction(false)
		return false
	var before: Dictionary={}
	for key in outputs: before[key]=supplies.count(key)
	if not outputs.is_empty(): supplies.grant(outputs)
	for key in outputs:
		if supplies.count(key)-before[key]!=outputs[key]:
			supplies.finish_transaction(false)
			game.ui.notify("空间不足，未消耗材料。")
			return false
	match parts[0]:
		"eat", "drink":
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
			# World time and the committed cost survive defeat. There is no wake-up benefit.
			if game.player.health_component.is_dead:
				var spent:=supplies.finish_transaction(true)
				if spent.is_valid(): spent.call()
				game._save_progress()
				return false
			needs.fatigue=maxf(0,needs.fatigue-hours*_rest_relief())
			game.player.heal(roundi(game.player.health_component.max_hp*.2*hours),"rest")
			game.player.restore_mp(roundi(game.player.mana_component.max_mp*.25*hours),"rest")
			if option.id==BROTH_REST:
				needs.consume("broth")
			else:
				needs.nutrition=minf(100,needs.nutrition+float(option.material_costs.ration)*30)
				needs.hydration=minf(100,needs.hydration+float(option.material_costs.clean_water)*30)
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
	var receipt:={"method":option.id,"kind":"fill" if parts[0]=="fill_one" else parts[0],"site":spec.id if spec else "","costs":option.material_costs.duplicate(),"outputs":outputs.duplicate()}
	if parts[0] in ["cook","harvest"]: game.session.facts.publish("resource_harvested" if parts[0]=="harvest" else "recipe_crafted","player",receipt)
	game.session.facts.publish("field_work_completed","player",receipt)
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
	var rescue:=game.player.health_component.is_dead
	if not _advance_hours(hours):return false
	if not rescue and game.player.health_component.is_dead: return true
	needs.nutrition=clampf(needs.nutrition+portions*30,0,100)
	var drinks:=portions if water_portions<0 else water_portions
	needs.hydration=clampf(needs.hydration+drinks*30,0,100)
	needs.fatigue=clampf(needs.fatigue+fatigue,0,100)
	apply_recovery()
	return true

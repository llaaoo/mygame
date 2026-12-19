class_name FrontierGuidance
extends RefCounted
var game: GrayriverGame
var journey: FirstExpeditionGuide
func _init(owner_game: GrayriverGame) -> void:
	game=owner_game
	journey=FirstExpeditionGuide.new(game)
func objective(id: String) -> Dictionary:
	if game.stories:
		var story := game.stories.objective(id)
		if not story.is_empty(): return story
	var target := game.catalog.fact(id)
	if not target.is_empty():
		return {"title":target.title,"region":target.region,"position":target.position,"known":known(target.region,target.position)}
	return {"title":"继续调查相关线索","region":"","position":Vector2.ZERO,"known":false}
func known(region: String, point: Vector2) -> bool:
	if region != "camp": return game.progress.visited.has(region)
	if game.progress.claims.has("fog.%d.%d" % [floori(point.x/512),floori(point.y/512)]): return true
	return game.region_id == region and game.player.position.distance_to(point)<420
func report_goal(id:=FirstExpeditionGuide.QUEST) -> Dictionary:
	if game.is_at_base():
		return {"journal_id":id,"title":InputBindings.menu_help("J · 委托记录中报告"),"region":"","known":false,"navigate":false}
	return {"title":"回河谷镇报告","region":"camp","position":Vector2(-2900,2200),"known":true}

func current_goal() -> Dictionary:
	var preparation:=journey.town_goal()
	if not preparation.is_empty():return preparation
	var goal:=tracked()
	if not goal.is_empty():return goal
	# Suggest the expedition outside town without implicitly setting a quest or waypoint.
	var first:=journey.quest()
	if first and first.available(game.progress) and not game.progress.claims.has(FirstExpeditionGuide.REPORT):
		return next_step(first)
	return town_orientation()

func next_step(quest: ExplorationQuestData) -> Dictionary:
	if game.progress.claims.has("quest."+quest.id): return {}
	var report:=report_goal(quest.id)
	if quest.is_complete(game.progress):return report
	for id in quest.required_claims:
		if game.progress.claims.has(id):continue
		if id==FirstExpeditionGuide.PRESS and not game.player.actor_context.magic.awakened:
			var source:=journey.cloth_goal()
			if not source.is_empty():return source
		return prerequisite_objective(id)
	for id in quest.required_clears:
		if not game.progress.cleared.has(id): return {"title":"处理"+game.catalog.regions[id].title+"的威胁","region":id,"position":game.catalog.regions[id].authored_entry,"known":game.progress.visited.has(id)}
	for condition in quest.conditions:
		if not condition.satisfied(game.progress.condition_query):return {"title":condition.hint+" · J查看其他完成途径","region":"","position":Vector2.ZERO,"known":false}
	return report
func tracked() -> Dictionary:
	if not game.progress.waypoint.is_empty():
		return {"title":"自定路标","region":str(game.progress.waypoint.get("region","camp")),"position":GrayriverDefinition.vector(game.progress.waypoint.position),"known":true}
	return goal_for(game.progress.tracked_quest)
func goal_for(id: String) -> Dictionary:
	for quest in game.quests:
		if quest.id==id: return next_step(quest)
	var detail:=game.session.conversations.favor_details(id)
	if detail.is_empty() or detail.state=="completed": return {}
	var profile:=detail.receiver as NpcProfile
	if detail.terminal:return {"title":detail.reason,"region":"","position":Vector2.ZERO,"known":false,"terminal":true}
	if detail.state=="waiting":return {"title":detail.reason,"region":"","position":Vector2.ZERO,"known":false}
	var missing: PackedStringArray=[]
	for item_id in detail.missing:
		var amount:=int(detail.missing[item_id])
		missing.append("%s ×%d"%[game.session.inventory.definitions[item_id].display_name,amount])
		var site:=known_gathering(item_id)
		if not site.is_empty(): return {"title":"收集："+missing[-1]+" · "+site.title,"region":site.region,"position":site.position,"known":true}
	if not missing.is_empty(): return {"title":"收集："+"、".join(missing)+" · 查看已学配方或寻找物资","region":"","position":Vector2.ZERO,"known":false}
	var npc:=game.session.actor_for_id(profile.actor_id)
	var routine:=profile.daily_schedule().get_entry_for_hour(float(game.session.hour_query.call()))
	var point: Vector2=npc.position if is_instance_valid(npc) else profile.rest_location() if routine and routine.target_marker=="rest" else profile.work_location()
	var title:="找"+profile.character.title+("代办交付" if detail.dead else "交付")
	if not str(detail.reason).is_empty():title=profile.character.title+" · "+str(detail.reason)
	return {"title":title,"region":profile.region_id,"position":point,"known":true}
func known_gathering(item_id: String) -> Dictionary:
	var candidates: Array[Dictionary]=[]
	for region: ExplorationRegionData in game.catalog.regions.values():
		for station in region.survival_stations:
			if int(station.harvest.get(item_id,0))<=0 or not known(region.id,station.pos) or not game.progress.condition_query.claims_satisfied(station.required_claims) or float(game.survival.needs.harvests.get(station.id,0))>0: continue
			candidates.append({"title":station.title,"region":region.id,"position":station.pos})
	candidates.sort_custom(func(a: Dictionary,b: Dictionary):
		if (a.region==game.region_id)!=(b.region==game.region_id): return a.region==game.region_id
		return a.position.distance_squared_to(game.player.position)<b.position.distance_squared_to(game.player.position))
	return candidates[0] if not candidates.is_empty() else {}

func town_orientation() -> Dictionary:
	if not game.is_at_base(): return {}
	if not unequipped_blade_hint().is_empty():
		return {"title":unequipped_blade_hint(),"region":game.region_id,"position":game.player.position,"known":true}
	for id in ["river.handbook", "river.pack"]:
		if not game.progress.claims.has(id): return prerequisite_objective(id)
	return {}

func route_target(goal: Dictionary) -> Vector2:
	if goal.is_empty() or not goal.get("navigate",true) or goal.get("terminal",false) or str(goal.region).is_empty(): return Vector2.INF
	if game.region_id == goal.region: return goal.position if goal.known else Vector2.INF
	var passage := game.catalog.passage_toward(game.region_id,goal.region,game.progress,game.player.position)
	return passage.pos if passage else Vector2.INF

func prerequisite_objective(id: String, visited: Dictionary = {}) -> Dictionary:
	if visited.has(id): return objective(id)
	var next_visited := visited.duplicate()
	next_visited[id] = true
	var target := game.catalog.fact(id)
	for prerequisite in target.get("prerequisites",PackedStringArray()):
		if not game.progress.claims.has(prerequisite): return prerequisite_objective(prerequisite,next_visited)
	return objective(id)

func overworld_point(region: String) -> Vector2:
	# Follow the authored return chain, including parents of deeper floors.
	var seen: Dictionary = {}
	while region != "camp" and not seen.has(region) and game.catalog.regions.has(region):
		seen[region] = true
		var exits: Array[ExplorationExitData] = game.catalog.regions[region].exits
		if exits.is_empty(): break
		var passage := exits[0]
		# Prefer unlocked direct access from the valley over the original stairs.
		for entrance in game.catalog.regions.camp.exits:
			if entrance.target==region and not entrance.required_claims.is_empty() and entrance.claims_satisfied(game.progress):
				return entrance.pos
		if passage.target == "camp": return passage.arrival
		region = passage.target
	return Vector2.ZERO
func pin(id: String) -> void:
	var goal:=goal_for(id)
	if goal.is_empty() or goal.get("terminal",false): return
	game.progress.tracked_quest = id
	game.progress.waypoint.clear()
	game._queue_save()
func set_waypoint(point: Vector2,region := "camp") -> void:
	if not point.is_finite() or not game.catalog.regions.has(region): return
	if region!="camp" and region!=game.region_id: return
	var half: Vector2=game.catalog.regions[region].authored_size*.5-Vector2.ONE*50
	point = point.clamp(-half,half)
	game.progress.waypoint = {"position":[point.x,point.y],"region":region}
	game._queue_save()

func unequipped_blade_hint() -> String:
	if not game.session or not game.rules.physical_inventory: return ""
	var store: InventoryService=game.session.inventory
	if not str(store.equipped("player").get(str(EquipmentData.SlotType.RIGHT_HAND),"")).is_empty(): return ""
	if store.count("player","river_sabre")<1: return ""
	return InputBindings.menu_help("主手空着：按O穿戴驿路短刀，再出发。工具小刀不能代替战斗武器。")

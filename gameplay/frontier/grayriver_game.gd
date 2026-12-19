class_name GrayriverGame
extends CampaignGame
const Prison:=preload("res://gameplay/frontier/prison_reckoning.gd")
const WatchScenery:=preload("res://gameplay/frontier/watch_scenery.gd")
const WORKBENCH := Vector2(-3100,1800)
const TOWN := Rect2(-4600,1100,2400,2200)
var hub: FrontierHub
var guidance: FrontierGuidance
var stories: GrayriverStories
var frontier_hud: FrontierHUD
var town_services: TownServices
var residents: GrayriverResidents
var community: GrayriverCommunity
var loot: GrayriverLoot
var definition: Dictionary
var terrain: GrayriverTerrain
var resuming_journey := false
var _location_clock := 0.0
var _discovery_clock := 0.0
@export_file("*.json") var source_path := GrayriverDefinition.PATH
var startup_errors: PackedStringArray=PackedStringArray()
func _ready() -> void:
	# Fail before CampaignGame schedules bootstrap or registers/reads a save slot.
	var checked:=GrayriverDefinition.read_source(source_path)
	if not checked.errors.is_empty():
		_show_startup_error(PackedStringArray(checked.errors)); return
	definition=checked.data
	if not catalog:
		var chapter:=GrayriverDefinition.build_from_data(definition,null,true,source_path)
		if chapter.has_meta("preflight_errors"):
			_show_startup_error(chapter.get_meta("preflight_errors")); return
		catalog=ExplorationContentCatalog.new(chapter)
	progress=preload("res://gameplay/frontier/grayriver_progress.gd").new()
	rules=preload("res://content/foundation/frontier_rules.tres")
	FrontierControls.load_preferences()
	hub=FrontierHub.new(self)
	guidance=FrontierGuidance.new(self)
	stories=GrayriverStories.new(self)
	loot = GrayriverLoot.new(self)
	var resident_catalog:=NpcCatalog.default_catalog()
	var merchant_profile:=resident_catalog.profile(TownServices.MERCHANT)
	var trainer_profile:=resident_catalog.profile(TrainingCatalog.default_catalog().actor_id)
	town_services=TownServices.new(self,merchant_profile.market,trainer_profile.training,false)
	residents=GrayriverResidents.new(self)
	community=GrayriverCommunity.new(self)
	map_service_request=func(kind: String):
		if kind=="mediation":community.show_mediation()
	save_slot = 3
	save_section = "grayriver_frontier"
	super._ready()
	presenter = GrayriverPresenter.new(self)
func _show_startup_error(errors: PackedStringArray) -> void:
	startup_errors=errors
	persistence_enabled=false
	set_process(false); set_physics_process(false); set_process_input(false); set_process_unhandled_input(false)
	# Child scenes have already entered the tree. Disable their explicit ALWAYS
	# consumers too, including SaveManager's F5/F9 input, before showing the error.
	for node in find_children("*","",true,false): node.process_mode=Node.PROCESS_MODE_DISABLED
	GameUIStyle.install_theme(get_window())
	var layer:=CanvasLayer.new(); layer.name="StartupError"; layer.layer=GameUIStyle.LAYER_CRITICAL
	add_child(layer)
	var backdrop:=ColorRect.new(); backdrop.color=GameUIStyle.PANEL_BG_SOLID
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); layer.add_child(backdrop)
	var margin:=MarginContainer.new(); margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","top","right","bottom"]: margin.add_theme_constant_override("margin_"+side,32)
	backdrop.add_child(margin)
	var panel:=PanelContainer.new(); panel.add_theme_stylebox_override("panel",GameUIStyle.panel_style())
	margin.add_child(panel)
	var box:=VBoxContainer.new(); box.add_theme_constant_override("separation",16); panel.add_child(box)
	var title:=Label.new(); title.text="灰河谷暂时无法启动"; GameUIStyle.apply_label(title,24,GameUIStyle.GOLD); box.add_child(title)
	var summary:=Label.new(); summary.text="内容检查未通过，请修正以下字段后重新启动。本次未加载或更改旅程存档。"
	summary.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; box.add_child(summary)
	var scroll:=ScrollContainer.new(); scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED; box.add_child(scroll)
	var details:=Label.new(); details.name="Diagnostics"; details.text="\n\n".join(errors)
	details.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART; details.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	GameUIStyle.apply_label(details,16,GameUIStyle.TEXT_MAIN); scroll.add_child(details)

func render_terrain(layout: RunRoomLayout) -> void:
	if region_id in ["camp","river_watch","river_watch_vault"]:
		WatchScenery.new().mount(self,layout)
	if region_id != "camp":
		super.render_terrain(layout)
		return
	terrain = GrayriverTerrain.new()
	terrain.game = self
	terrain.layout = layout
	region_root.add_child(terrain)
	if current_data.map_scene: region_root.add_child(current_data.map_scene.instantiate())
func _build_camp() -> void:
	_add_interaction("镇中篝火：休整与粗食",Vector2(-3500,2100),Callable(),"mechanism")
	var rest := region_root.get_child(region_root.get_child_count()-1) as ExplorationInteractable
	survival.mount_rest(rest)
	town_services.ensure_stock()
	residents.mount()
	_add_interaction("整修铺：交易、拆解与强化",town_services.market.position,town_services.show,"mechanism")
	_add_interaction("镇中工作台：制造与炼制",WORKBENCH,workshop.show_crafts,"mechanism")
	_add_interaction("艾妲的委托板",Vector2(-2900,2200),_show_quests,"person")
	_add_interaction("手动整备装备",Vector2(-3300,2100),equipment_service.show_equipment,"mechanism")
	var layout := current_data.make_layout()
	for i in range(current_data.encounters.size()): _spawn_enemy(current_data.encounters[i],layout,i)
func _spawn_enemy(spec: ExplorationEncounterData, layout: RefCounted, index: int, rewards: bool = true) -> void:
	var id := "river.enemy." + str(spec.get_meta("persistent_id"))
	if not practice_active and progress.claims.has(id): return
	super._spawn_enemy(spec,layout,index,rewards and progress.choices.get("river.rehearsal", "") != "yes")
	var enemy := active_enemies.back() as Enemy
	enemy.set_meta("frontier_claim",id)
	if id==Prison.LORD and progress.claims.has(Prison.DAMPER): Prison.configure(enemy as Boss)
	enemy.set_meta("frontier_group",spec.get_meta("group",region_id))
	if not enemy.actor_context: session.bind_actor(enemy,id,{}, {},enemy.rewards_enabled)
	if not enemy.health_component.is_dead: stories.mount(enemy)
func _on_enemy_died(enemy: Enemy, generation: int) -> void:
	if not GameRuntime.instance.get_region_session().is_current(generation): return
	session.mark_dead(enemy)
	stories.died(enemy)
	if not practice_active: progress.claims[enemy.get_meta("frontier_claim", "river.enemy.unknown")] = true
	super._on_enemy_died(enemy,generation)
	if region_id=="river_prison": progress_service.changed.emit()
	_save_progress()
func is_at_base() -> bool:
	return is_instance_valid(player) and rules.is_base(region_id,player.global_position)
func has_hostiles_near(point: Vector2) -> bool:
	return session.has_hostiles_near("player",point) if session else false

func is_area_cleared(point: Vector2) -> bool:
	if region_id != "camp": return progress.cleared.has(region_id)
	var relevant := false
	for i in range(current_data.encounters.size()):
		if current_data.encounters[i].pos.distance_to(point)>650: continue
		relevant = true
		var id := "river.enemy." + str(current_data.encounters[i].get_meta("persistent_id"))
		if not progress.claims.has(id) and not (GrayriverStories.PEOPLE.has(id) and progress.claims.has(GrayriverStories.PEOPLE[id].claim)): return false
	return relevant
func journey_location() -> Dictionary:
	if not is_instance_valid(player) or region_id.is_empty(): return {}
	return {"region":region_id,"position":[player.position.x,player.position.y]}
func start_location() -> Dictionary:
	var saved := progress.journey
	if saved.is_empty() or not catalog.regions.has(saved.get("region","")) or progress.survival_state.get("hp",100)<=0:
		return {"region":"camp","position":Vector2.INF}
	resuming_journey=true
	return {"region":saved.region,"position":GrayriverDefinition.vector(saved.position)}
func can_practice() -> bool:
	return region_id != "camp" and super.can_practice()
func _process(delta: float) -> void:
	super._process(delta)
	if not ready_for_play or _switching or get_tree().paused or player.health_component.is_dead: return
	_location_clock += delta
	_discovery_clock += delta
	if _location_clock>=10:
		_location_clock=0
		_queue_save()
	if _discovery_clock>=.5:
		_discovery_clock=0
		_update_objective()
		hub.refresh_journey()
		if region_id == "camp":
			var cell:=Vector2i(floori(player.position.x/512),floori(player.position.y/512))
			for x in range(-1,2):
				for y in range(-1,2):progress.claims["fog.%d.%d"%[cell.x+x,cell.y+y]]=true
			for point in definition.landmarks:
				if player.position.distance_to(GrayriverDefinition.vector(point.pos))<420 and not progress.claims.has("place."+point.id):
					progress.claims["place."+point.id]=true
					ui.notify("发现："+landmark_title(point)+InputBindings.menu_help(" · M地图，J记录"))
					_queue_save()
	if progress.claims.has("quest.river_warden") and not progress.completed:
		progress.completed=true
		_save_progress()
		ui.notify("旧监狱封锁已解除。北闸的当值簿归入镇中档案。")
	# Older saves may have the quest but no copy of the report.
	if progress.claims.has("quest.river_demo_finale") and Prison.file(self):
		_save_progress()
		show_closing_report()

func show_closing_report() -> void:
	for record in progress.journal:
		if record.id!=Prison.ENDING: continue
		ui.show_panel("巡河终章 / "+record.title,record.text+"\n\n河谷镇 · 总报告存根　　可在委托的已完成页重读。",[{"title":"继续在河谷行路","callback":ui.close_modal}])
		return

func show_map() -> void:
	var root:=VBoxContainer.new()
	root.add_child(FrontierWidgets.label("滚轮缩放 · 中键/右键拖动 · 左键放置路标 · 暗处为未探索地区",13,true))
	var map:=GrayriverMap.new()
	map.game=self
	root.add_child(map)
	var row:=HBoxContainer.new()
	row.add_child(FrontierWidgets.button("定位当前位置",map.center_player))
	if current_data.map_scene and not current_data.open_field:
		row.add_child(FrontierWidgets.button("当前室内",map.set_local.bind(true)))
		row.add_child(FrontierWidgets.button("河谷全图",map.set_local.bind(false)))
	row.add_child(FrontierWidgets.button("清除路标",func(): progress.waypoint.clear(); _queue_save(); map.queue_redraw()))
	root.add_child(row)
	ui.show_view("行路图",root,"map")

func landmark_title(point: Dictionary) -> String:
	if point.id=="wateryard":
		match stories.story_stage("pump_shifts"):
			"restore": return "东岸 · 清水与柴灶"
			"contain": return "东岸 · 维护竖井"
	return point.title

func discovered_places() -> String:
	var text:=""
	for point in definition.landmarks:
		if progress.claims.has("place."+point.id): text+=landmark_title(point)+" · "+point.description+"\n"
	for region: ExplorationRegionData in catalog.regions.values():
		if region.map_scene and not region.open_field and progress.visited.has(region.id): text+=region.title+" · 镇中室内地点\n"
	return text

func _bind_campaign_feedback() -> void:
	session.facts.committed.connect(_service_feedback)

func _bootstrap() -> void:
	await super._bootstrap()
	session.equipment_page=hub.open.bind("equipment","")
	session.supply_page=hub.open.bind("supplies","")
	session.ground_page=loot.inspect_ground
	if inventory_screen:
		inventory_screen.navigation_request=_inventory_navigation
		inventory_screen.page_request=open_interface
		inventory_screen.configure_request=configure_inventory_action
	player.skill_pool_ui.navigation_request=open_interface
	ui.navigation_request=open_interface
	session.sync_extra=stories.sync
	if player.inventory_panel: player.inventory_panel.page_request=hub.handle_shortcut.bind(KEY_I)
	ui.pause_provider = show_valley_pause
	ui.map_provider = show_map
	ui.menu_action=hub.open.bind("actions","")
	ui.journal_action=hub.open_journal
	ui.shortcut_action=hub.handle_shortcut
	frontier_hud=FrontierHUD.new()
	frontier_hud.game=self
	add_child(frontier_hud)
func configure_inventory_action(action: SkillData) -> void:
	if ui.modal_locked or player.health_component.is_dead: return
	GameUIStyle.close_gameplay_views(player)
	player.skill_pool_ui.open_for(action)

func open_interface(page: String) -> void:
	if not ready_for_play or ui.modal_locked or player.health_component.is_dead: return
	if is_instance_valid(ui.modal) and not ui.modal.get_meta("frontier_page","").is_empty(): hub.remember_context()
	GameUIStyle.close_gameplay_views(player)
	match page:
		"inventory": inventory_screen.resume()
		"equipment","supplies": inventory_screen.open(page)
		"loadout": player.skill_pool_ui.open()
		"map": show_map()
		"progression": presenter._show_progression()
		_: hub.open(page,"",true)

func _inventory_navigation(key: int) -> void:
	match key:
		KEY_TAB: hub.open("actions")
		KEY_J: hub.open("quests")
		KEY_K: player.skill_pool_ui.open()
		KEY_M: show_map()
		KEY_G: player.material_wheel.open()
func show_valley_pause() -> void:
	ui.show_panel("灰河谷 · 系统菜单","世界持续运行，打开界面仍可能受伤。野外连续行走，遗迹沿实际入口往返。M只记录亲自到过的地点。\n\n先脱离危险再返程。备粮最快，缺饼可携水赶路，没有补给也能徒步求援。启程后消耗时间与所选物资，疲劳也会增加。败退可能将旅行背包留在原地，可亲自回收。F5保存当前地点与进度，F9读取。已击败敌人和永久成果保留。",[{"title":"继续旅程","callback":ui.close_modal},{"title":"重新开始灰河谷","callback":confirm_new_journey},{"title":"查看行路图","callback":show_map},{"title":"现场撤回河谷镇","disabled":is_at_base(),"callback":retreat.begin},{"title":"重试遗迹（无击杀奖励）","disabled":not can_practice(),"callback":progress_service.practice_encounters},{"title":"重置河谷遭遇（无击杀奖励）","callback":replay_encounters},{"title":"旧监狱验证场（独立存档）","callback":open_prototype}])
func replay_encounters() -> void:
	if trial_recorder.active: trial_recorder.finish("重置河谷遭遇")
	ui.close_modal()
	for id in progress.claims.keys():
		if str(id).begins_with("river.enemy."): progress.claims.erase(id)
	progress.cleared.clear()
	progress.choices["river.rehearsal"] = "yes"
	request_travel("camp")

func knowledge_changed() -> void:
	if not is_instance_valid(player): return
	var supplies:=player.skill_manager.combinations.supplies
	supplies.restrict_crafting=true
	supplies.known_recipes.clear()
	for region: ExplorationRegionData in catalog.regions.values():
		for note in region.discoveries:
			if progress.claims.has(note.id):
				for id in note.get_meta("crafting_recipes",[]):supplies.known_recipes[id]=true

func open_prototype() -> void:
	_save_progress()
	ui.close_modal()
	get_tree().change_scene_to_file("res://mvp.tscn")

func _change_region(destination: String, arrival: Vector2 = Vector2.INF) -> void:
	retreat.distance_query=func():return player.position.distance_to(rules.expedition.base_point) if region_id=="camp" else guidance.overworld_point(region_id).distance_to(rules.expedition.base_point)
	for id in GrayriverStories.PEOPLE:
		if progress.claims.has(id):
			var person: Dictionary=GrayriverStories.PEOPLE[id]
			progress.claim(person.claim,person.title,"先前旅程已以战斗结束这段纠纷。",[],[])
	super._change_region(destination,arrival)
	if destination in ["camp","river_cistern","river_cistern_depths"]:
		preload("res://gameplay/frontier/pump_scenery.gd").new().mount(self)
	if destination in ["river_bell","river_bell_depths"]:
		preload("res://gameplay/frontier/sanctuary_scenery.gd").new().mount(self)
	if destination!="camp": residents.mount()
	# New optional encounters remain available in regions cleared by older saves.
	if destination != "camp" and progress.cleared.has(destination):
		var layout := current_data.make_layout()
		current_data.reserve_interaction_space(layout)
		for i in range(current_data.encounters.size()):
			if current_data.encounters[i].optional_encounter: _spawn_enemy(current_data.encounters[i],layout,i)
	if destination=="river_prison":
		preload("res://gameplay/frontier/prison_scenery.gd").new().mount(self)
	loot.mount_region()
	if not current_data.map_scene or destination=="camp":
		var scenery:=FrontierScenery.new()
		scenery.game=self
		region_root.add_child(scenery)

func _show_quests() -> void:
	hub.open("quests")

func _on_spell_object_solved(spec: SpellPuzzleData) -> void:
	if spec.id=="demo.bell.cleanser" and progress.claims.has(spec.id):
		# Flush only the original seep. Player-created poison, fire and ice survive.
		var surfaces:=GameRuntime.instance.get_simulation_runtime().get_surface_manager()
		for patch in current_data.surface_patches:
			if patch.disabled_by_claim!=spec.id: continue
			var origin:=region_root.to_global(patch.pos)
			for cell in surfaces.get_cells_in_radius(origin,patch.radius):
				if cell!=SurfaceManager.cell_at(origin) and origin.distance_to(Vector2(cell)*64+Vector2(32,32))>patch.radius: continue
				var medium:=surfaces.get_surface(cell)
				if medium.state==patch.state and medium.get("source","")=="authored:"+region_id:
					surfaces.apply_tags(cell,["water"],spec.title)
	super._on_spell_object_solved(spec)
	builder.mount_available_stations()
	for child in region_root.get_children():
		if child is FrontierScenery or child is WatchScenery: child.queue_redraw()

func _clear_temporary() -> void:
	stories.sync()
	stories.actors.clear()
	super._clear_temporary()

func inspect_actor(actor: Enemy) -> void:
	loot.inspect_actor(actor)

func record_actor_loot(actor: CharacterBody2D) -> void:
	loot.record_enemy(actor)

func _service_feedback(fact: Dictionary) -> void:
	if fact.kind=="quest_reported" and fact.data.quest=="river_demo_finale":
		# Commit with the reward in the same save. Wait for the quest list to refresh before taking focus.
		if Prison.file(self): show_closing_report.call_deferred()
		return
	if fact.kind=="character_leveled" and fact.source=="player":
		ui.queue_notice("提升到Lv.%d · +3属性点、+1Perk点 · P查看角色成长"%fact.data.level)
		return
	if fact.kind=="production_cancelled" and fact.data.get("reason","")=="producer_dead":
		progress_service.record_service_result("service.production."+str(fact.data.id),"排产已终止","生产者已死亡，未完成的批次已取消；没有扣除或返还未交付的原料。")
		ui.queue_notice("生产者死亡，未完成的排产已终止。")
		return
	if fact.kind!="production_completed": return
	var definition:=session.production.catalog.definition(str(fact.data.get("id","")))
	if not definition: return
	var title:=player.skill_manager.combinations.supplies.title(definition.recipe.output_id)
	var producer:=session.conversations.catalog.profile(definition.actor_id)
	var location:="整修铺" if definition.actor_id==TownServices.MERCHANT else "店内"
	if producer and producer.region_id!=rules.base_region and catalog.regions.has(producer.region_id):
		location=catalog.regions[producer.region_id].title
	var text:="%s已制成%s ×%d · 返回%s购买。"%[producer.character.title if producer else "店家",title,definition.output_count(),location]
	var suffix:="货品属于店家；价格和余量以实际库存为准。"
	if session.producer_reason(definition.actor_id)=="producer_dead":
		text="本批%s ×%d已完成并留在生产者遗骸中；未完成的排产已经终止。"%[title,definition.output_count()]
		suffix="可搜刮实际遗骸，物品不会转移到另一商人。"
	progress_service.record_service_result("service.production."+definition.id,"本批完工："+title,WorldTime.instance.stamp()+"\n"+text+suffix)
	ui.queue_notice(text)

func grant_material_reward(source_id: String, title: String, point: Vector2, materials: Dictionary) -> void:
	loot.grant_cache(source_id, title, point, materials)

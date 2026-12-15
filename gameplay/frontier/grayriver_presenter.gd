class_name GrayriverPresenter
extends ExplorationPresenter
func show_arrival() -> void:
	var valley:=game as GrayriverGame
	var title:="河谷镇 · 第一盏灯"
	var body:="客栈还给没回来的巡路人留着饭。书记艾妲在找一本旧名册，想弄清北边究竟还有谁在当值。\n\n先到篝火南边按 F 读行路手册，再向西取口粮和短刀。按 O 穿戴。\n\n你还没有魔力。靠手艺和随身物资也能走完这条路。"
	if valley.resuming_journey:
		title="继续旅程 · "+game.current_data.title
		var goal:=valley.guidance.current_goal()
		body=WorldTime.instance.stamp()+"\n\n"+("眼下的去向 · "+str(goal.title) if not goal.is_empty() else "翻开手札，看看上次留下的线索。")
	game.ui.show_panel(title,InputBindings.menu_help(body),[
		{"title":"开始河谷旅程","callback":game.ui.close_modal},
		{"title":"查看出发清单","callback":valley.hub.open_journey},
		{"title":"查看日志","callback":game.ui.show_journal},
		{"title":"行路与操作","callback":_travel_help},
		{"title":"重新开始灰河谷","callback":game.confirm_new_journey}],false,Vector2(850,406))

func _travel_help() -> void:
	var help:="移动 WASD · F 调查 · 左键轻击，长按重击 · 右键格挡 · 空格闪避。靠近遗骸用 F 查看，T 尽量取走。\n\nTab 整备 · J 手札 · M 地图 · I 行囊 · O 穿戴 · N 补给 · P 成长。打开行囊前先找掩护，敌人仍会追来。\n\nK 编组物品与动作，Q/E/R 和数字键各占一槽。G 或按住中键选材。施法需要觉醒，涂层、投瓶与普通喷剂不需要。\n\nF5 保存 · F9 读取。"
	game.ui.show_panel("行路与操作",InputBindings.menu_help(help),[{"title":"返回旅程首页","callback":show_arrival},{"title":"继续行路","callback":game.ui.close_modal}],false,Vector2(730,450))

func _update_objective() -> void:
	if not game.current_data: return
	game.ui.heading.text = game.current_data.title + (" · 河谷镇" if game.is_at_base() else " · 野外" if game.region_id=="camp" else "")
	game.ui.objective.text = InputBindings.menu_help("镇中门牌可F进入 · 客栈寄存休息 / 作坊制造 / 公署阅读" if game.region_id=="camp" and game.is_at_base() else game.current_data.description)
	if game.region_id=="camp" and game.is_at_base() and game.progress.claims.has("river.handbook") and game.progress.claims.has("river.pack") and not game.progress.claims.has("river.fire"):
		game.ui.objective.text = InputBindings.menu_help("北路通林地 · 东路通旧驿站 · M 行路图")
	var blade_hint: String=(game as GrayriverGame).guidance.unequipped_blade_hint()
	if not blade_hint.is_empty(): game.ui.objective.text=blade_hint
func journal_text() -> String:
	var text := InputBindings.menu_help("灰河谷旅程\nWASD移动，左键近战，右键格挡，F调查；主动施法需要觉醒（R默认火花），普通物品不需要魔力；M地图、N补给、G/中键按槽选材、K编组、I行囊、O穿戴。知识通过现场阅读学习，阅读不授予施法资格；普通武器、涂附、喷剂和投瓶支持未觉醒旅人。完成压印台与名册后可自愿调查旧试感台，试感不等于接受代价。法术组合由当前地面、法阵、恩赐和素材产生。\n\n已发现地点\n")
	text += (game as GrayriverGame).discovered_places()
	text += "\n镇中委托\n"
	for quest in game.quests:
		if not quest.available(game.progress): continue
		text += quest.title+" · "+("已交付" if game.progress.claims.has("quest."+quest.id) else "可交付" if quest.is_complete(game.progress) else "进行中")+"\n"+quest.description+"\n"
	text += "\n已学制造配方\n"
	var supplies:=game.player.skill_manager.combinations.supplies
	for id in supplies.crafting_recipes:
		if supplies.knows_recipe(id):
			var recipe:=supplies.crafting_recipes[id] as CraftingRecipe
			text+=(recipe.title if not recipe.title.is_empty() else supplies.title(recipe.output_id))+"\n"
	text += "\n永久成果\n"
	for pair in [["river.bridge_fixed","中部木桥"],["alchemy.pump_open","工区排污泵与湿地清水"],["river.outpost","驿站前哨"],["alchemy.repaired","镇中调和台"]]:
		text += ("✓ " if game.progress.claims.has(pair[0]) else "□ ")+pair[1]+"\n"
	text += "\n未取部件\n"
	for pair in [["alchemy.pump_open","alchemy.pump_taken","工区泵芯"],["alchemy.regulator_open","alchemy.regulator_taken","矿道调压器"]]:
		if game.progress.claims.has(pair[0]) and not game.progress.claims.has(pair[1]): text += pair[2]+"：已解封，靠近F取件\n"
	text += "\n未取战利品\n"
	for id in game.progress.loot_records:
		if not game.loot.pending(id): continue
		var record: Dictionary=game.progress.loot_records[id]
		text += game.catalog.regions[record.region].title+" · "+record.title+"：装备%d种，物资%d种，专业部位%d处，靠近F查看。\n" % [record.equipment.size(),record.materials.size(),game.session.inventory.entries(id+".anatomy").size()]
	text += "\n发现记录\n"
	for note in game.progress.journal: text += "\n"+note.title+"\n"+game.record_text(note)+"\n"
	return text

func _choose_world_event(entry: ExplorationWorldEventData, choice: ExplorationWorldChoiceData) -> void:
	if not game.progress_service.choose_world_event(entry,choice):return
	game.ui.close_modal()
	game.ui.notify("决定已记录："+choice.title+"。设施与路线从下一次进入区域生效。")

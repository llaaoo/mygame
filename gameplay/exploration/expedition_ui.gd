class_name ExpeditionUI
extends CanvasLayer

signal travel_requested(destination: String)
signal retreat_requested
signal replay_requested
signal practice_requested
signal materials_requested
signal elements_requested
signal trials_requested
signal equipment_requested
signal survival_requested

var _compass: Label
const CARDINALS:="西北     ·     北     ·     东北"
var heading: Label
var objective: Label
var message: Label
var modal: CanvasLayer
var _message_time := 0.0
var _pending_notices: Array[String]=[]
var progress: ExplorationProgress
var modal_locked := false
var journal_provider: Callable
var map_provider: Callable
var pause_provider: Callable
var practice_available: Callable
var material_action: Callable
var menu_action: Callable
var journal_action: Callable
var shortcut_action: Callable
var navigation_request: Callable
var _modal_extent := Vector2(960,570)
var _heading_panel: PanelContainer
var _notice: PanelContainer
var _modal_panel: PanelContainer
var _terrain_label: Label
var _terrain_time := 0.0
var _survival_label: Label
var _menu_button: Button
var _map_button: Button
var _utility: PanelContainer
var _binding_revision := -1
var _menu_clock: Label
var _menu_resources: Label
var _inspection_valid: Callable
var _inspection_notice: Label

func _ready() -> void:
	GameUIStyle.install_theme(get_window())
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = GameUIStyle.LAYER_RUN
	var panel := PanelContainer.new()
	_heading_panel = panel
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	panel.offset_left = -210
	panel.offset_right = 210
	panel.offset_top = 20
	panel.add_theme_stylebox_override("panel", GameUIStyle.quiet_panel(0))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	var box := VBoxContainer.new()
	panel.add_child(box)
	_compass=_label(CARDINALS,12)
	_compass.modulate=Color("e6ddc6")
	_compass.add_theme_color_override("font_outline_color",Color("131611"))
	_compass.add_theme_constant_override("outline_size",4)
	box.add_child(_compass)
	box.add_child(HSeparator.new())
	heading = _label("余烬监狱", 14)
	objective = _label("", 12)
	objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective.max_lines_visible=1
	objective.modulate=GameUIStyle.TEXT_MUTED
	box.add_child(heading)
	box.add_child(objective)
	objective.hide() # The live tracker owns objectives; keep the text as a tooltip.
	heading.mouse_entered.connect(func(): heading.tooltip_text=objective.text)
	var footer := PanelContainer.new(); _utility=footer
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	footer.offset_left = -148
	footer.offset_right = -18
	footer.offset_top = -86
	footer.offset_bottom = -38
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_stylebox_override("panel", GameUIStyle.quiet_panel(0))
	add_child(footer)
	var menu:=Button.new()
	_menu_button=menu; menu.set_meta("ui_action","open_inventory")
	_refresh_binding_hints()
	menu.tooltip_text="查看行囊与穿戴；Esc返回世界"
	menu.icon=GameUIStyle.icon("backpack"); menu.expand_icon=true; menu.add_theme_constant_override("icon_max_width",20)
	GameUIStyle.apply_button(menu)
	menu.pressed.connect(func():
		if shortcut_action.is_valid(): shortcut_action.call(KEY_I)
		else: show_menu())
	var utilities:=HBoxContainer.new(); footer.add_child(utilities); utilities.add_child(menu)
	_map_button=FoundationWidgets.button("M 地图",func(): if map_provider.is_valid(): map_provider.call())
	_map_button.icon=GameUIStyle.icon("compass"); _map_button.expand_icon=true; _map_button.add_theme_constant_override("icon_max_width",20)
	_map_button.set_meta("ui_action","open_map"); utilities.add_child(_map_button)
	_refresh_binding_hints()
	var needs_panel := PanelContainer.new()
	needs_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	needs_panel.offset_left = 20
	needs_panel.offset_right = 300
	needs_panel.offset_top = -332
	needs_panel.offset_bottom = -294
	needs_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	needs_panel.add_theme_stylebox_override("panel", GameUIStyle.quiet_panel(.35))
	add_child(needs_panel)
	_survival_label = _label("饱食100 · 饮水100 · 疲劳0", 12)
	_survival_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	needs_panel.add_child(_survival_label)
	var terrain := PanelContainer.new()
	terrain.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	terrain.offset_left = 18
	terrain.offset_right = 216
	terrain.offset_top = -430
	terrain.offset_bottom = -394
	terrain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	terrain.add_theme_stylebox_override("panel", GameUIStyle.quiet_panel(.35))
	add_child(terrain)
	_terrain_label = _label("脚下 · 干地", 12)
	terrain.add_child(_terrain_label)
	_notice = PanelContainer.new()
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_notice.offset_left = -250
	_notice.offset_right = 250
	_notice.offset_top = 84
	_notice.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_notice.add_theme_stylebox_override("panel", GameUIStyle.quiet_panel(.85))
	add_child(_notice)
	message = _label("", 14)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.add_child(message)
	_notice.hide()
	get_viewport().size_changed.connect(_layout_modal)
	_layout_modal()

func show_compass_warning(text: String) -> void:
	_compass.text=CARDINALS if text.is_empty() else text
	_compass.modulate=Color("e6ddc6") if text.is_empty() else GameUIStyle.GOLD

func _label(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	GameUIStyle.apply_label(label, size, GameUIStyle.TEXT_MAIN)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _process(delta: float) -> void:
	if is_instance_valid(modal) and modal.get_meta("inspection",false) and _inspection_valid.is_valid() and not _inspection_valid.call(): close_modal()
	if _binding_revision!=InputBindings.revision: _refresh_binding_hints()
	var actor:=get_tree().get_first_node_in_group("player") as Player
	var selecting:=actor and is_instance_valid(actor.material_wheel) and actor.material_wheel.visible
	_heading_panel.visible=not selecting and not (actor and actor.ui_blocked)
	_utility.visible=not (actor and actor.ui_blocked)
	_terrain_time += delta
	if _terrain_time >= .2:
		_terrain_time = 0
		_update_terrain()
		if is_instance_valid(_menu_clock): _menu_clock.text=WorldTime.instance.stamp() if WorldTime.instance else ""
		if is_instance_valid(_menu_resources) and actor:
			_menu_resources.text="生命 %d/%d   体力 %.0f/%.0f"%[actor.health_component.hp,actor.health_component.max_hp,actor.actor_context.actions.stamina.current,actor.actor_context.actions.stamina.maximum]
	if not get_tree().paused:
		_message_time -= delta
		_notice.modulate.a=clampf(_message_time/.35,0,1)
		var local_notice: bool=is_instance_valid(_inspection_notice) and is_instance_valid(modal) and bool(modal.get_meta("inspection",false))
		_notice.visible=_message_time>0 and not selecting and not local_notice
		if local_notice:
			_inspection_notice.text=message.text if _message_time>0 else ""
			_inspection_notice.tooltip_text=_inspection_notice.text
		if _message_time <= 0:
			message.text = ""
			_notice.hide()
			if not _pending_notices.is_empty(): notify(_pending_notices.pop_front())

func _refresh_binding_hints() -> void:
	_binding_revision=InputBindings.revision
	if is_instance_valid(_menu_button): _menu_button.text=InputBindings.menu_help("I 行囊")
	if is_instance_valid(_map_button): _map_button.text=InputBindings.menu_help("M 地图")

func queue_notice(text: String) -> void:
	if text in _pending_notices: return
	if _pending_notices.size()>=5: _pending_notices.pop_front()
	_pending_notices.append(text)

func notify(text: String) -> void:
	_notice.show()
	message.text = text
	_message_time = 3.5

func set_survival_status(text: String) -> void:
	if _survival_label: _survival_label.tooltip_text=text

func _input(event: InputEvent) -> void:
	if not is_instance_valid(modal) or not modal.visible or modal_locked: return
	for other in get_tree().get_nodes_in_group("modal_ui"):
		if other!=modal and other is CanvasLayer and other.visible: return
	if modal.get_meta("inspection",false) and GameUIStyle.focus_navigation(modal,event): return
	if not event is InputEventKey or not event.pressed or event.echo or event.keycode!=KEY_ESCAPE: return
	# A dropdown owns its first Escape. Otherwise leave the page even when
	# a search/quantity field would consume ui_cancel before unhandled input.
	for popup in modal.find_children("*","PopupMenu",true,false):
		if popup.visible: return
	close_modal(); get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	# An external loadout/inventory window owns its shortcuts and Escape.
	for owner in get_tree().get_nodes_in_group("modal_ui"):
		if owner!=modal and owner is CanvasLayer and owner.visible: return
	if not modal_locked and shortcut_action.is_valid() and shortcut_action.call(InputBindings.menu_key(event)):
		get_viewport().set_input_as_handled()
		return
	if InputBindings.menu_key(event) == KEY_ESCAPE:
		if is_instance_valid(modal):
			if not modal_locked:
				close_modal()
		else:
			show_pause()
		get_viewport().set_input_as_handled()
	elif InputBindings.menu_key(event) == KEY_J:
		if modal_locked:
			return
		if is_instance_valid(modal):
			close_modal()
		else:
			show_journal()
		get_viewport().set_input_as_handled()
	elif InputBindings.menu_key(event) == KEY_M and map_provider.is_valid():
		if modal_locked: return
		if is_instance_valid(modal): close_modal()
		else: map_provider.call()
		get_viewport().set_input_as_handled()
	elif InputBindings.menu_key(event) == KEY_G:
		if modal_locked:
			return
		if is_instance_valid(modal):
			close_modal()
		elif material_action.is_valid():
			material_action.call()
		else:
			materials_requested.emit()
		get_viewport().set_input_as_handled()

	elif InputBindings.menu_key(event) == KEY_N:
		if modal_locked: return
		if is_instance_valid(modal): close_modal()
		else: survival_requested.emit()
		get_viewport().set_input_as_handled()
	elif InputBindings.menu_key(event) == KEY_O:
		if modal_locked:
			return
		if is_instance_valid(modal):
			close_modal()
		else:
			equipment_requested.emit()
		get_viewport().set_input_as_handled()

func show_menu() -> void:
	if menu_action.is_valid(): menu_action.call()
	else: show_journal()

func close_modal() -> void:
	_inspection_valid=Callable()
	_inspection_notice=null
	var actor:=get_tree().get_first_node_in_group("player") as Player
	if actor and actor.health_component.damaged.is_connected(_inspection_damaged): actor.health_component.damaged.disconnect(_inspection_damaged)
	if is_instance_valid(modal):
		modal.hide()
		GameUIStyle.end_modal(modal)
		modal.queue_free()
	modal = null
	_modal_panel = null
	modal_locked = false

func _inspection_damaged(_amount: int, _periodic: bool) -> void:
	if is_instance_valid(modal) and modal.get_meta("inspection",false): close_modal()

func show_inspection(title: String,text: String,buttons: Array[Dictionary],validity := Callable()) -> VBoxContainer:
	# Reuse the existing modal input boundary; only the presentation is lighter.
	show_panel(title,"",[])
	modal.set_meta("inspection",true)
	_inspection_valid=validity
	var backdrop:=_modal_panel.get_parent() as ColorRect
	backdrop.color=Color.TRANSPARENT
	backdrop.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT and is_instance_valid(_modal_panel) and not _modal_panel.get_global_rect().has_point(event.position):
			close_modal(); get_viewport().set_input_as_handled())
	var box:=_modal_panel.find_child("ModalBody",true,false) as VBoxContainer
	FoundationWidgets.clear(box)
	var header:=HBoxContainer.new(); box.add_child(header)
	header.add_child(FoundationWidgets.label(title,20))
	var close:=FoundationWidgets.button("Esc 收起",close_modal); close.size_flags_horizontal=Control.SIZE_SHRINK_END; header.add_child(close)
	box.add_child(HSeparator.new())
	_inspection_notice=FoundationWidgets.label("",12,true); _inspection_notice.custom_minimum_size.y=24
	_inspection_notice.autowrap_mode=TextServer.AUTOWRAP_OFF; _inspection_notice.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	box.add_child(_inspection_notice)
	var scroll:=ScrollContainer.new(); scroll.name="InspectionReading"; scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED; scroll.follow_focus=true; box.add_child(scroll)
	var content:=VBoxContainer.new(); content.name="InspectionContent"; content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation",10); scroll.add_child(content)
	if not text.is_empty(): content.add_child(FoundationWidgets.label(text,14))
	box.add_child(HSeparator.new())
	for action in buttons:
		var button:=FoundationWidgets.button(str(action.title),action.callback,bool(action.get("disabled",false)))
		button.clip_text=true; box.add_child(button)
	_layout_modal()
	var actor:=get_tree().get_first_node_in_group("player") as Player
	if actor and not actor.health_component.damaged.is_connected(_inspection_damaged): actor.health_component.damaged.connect(_inspection_damaged)
	return content

func show_panel(title: String, text: String, buttons: Array[Dictionary], locked: bool = false, extent := Vector2(960,570)) -> void:
	close_modal()
	_modal_extent = extent
	modal_locked = locked
	modal = CanvasLayer.new()
	modal.layer = GameUIStyle.LAYER_MODAL + 1
	modal.process_mode = Node.PROCESS_MODE_ALWAYS
	modal.add_to_group("modal_ui")
	modal.set_meta("close_request",close_modal)
	modal.set_meta("locked",locked)
	add_child(modal)
	var backdrop := ColorRect.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.color = GameUIStyle.modal_backdrop()
	modal.add_child(backdrop)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_modal_panel = panel
	panel.name = "ContentPanel"
	panel.add_theme_stylebox_override("panel", GameUIStyle.menu_style())
	GameUIStyle.decorate(panel)
	backdrop.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 0)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.name="ModalBody"
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	var title_row := HBoxContainer.new()
	box.add_child(title_row)
	var title_label := GameUIStyle.folio_title(title_row,title)
	title_label.tooltip_text = title
	if not locked:
		var close := Button.new()
		close.text = "关闭"
		close.tooltip_text = "Esc · 关闭窗口"
		GameUIStyle.apply_button(close, GameUIStyle.GOLD)
		close.pressed.connect(close_modal)
		title_row.add_child(close)
	box.add_child(HSeparator.new())
	var content_row:=HBoxContainer.new()
	content_row.add_theme_constant_override("separation",24)
	content_row.size_flags_vertical=Control.SIZE_EXPAND_FILL
	box.add_child(content_row)
	var scroll := ScrollContainer.new()
	scroll.name = "BodyScroll"
	scroll.custom_minimum_size = Vector2(0, 100)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	content_row.add_child(scroll)
	var body := RichTextLabel.new()
	body.fit_content = true
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.scroll_active = false
	body.selection_enabled = true
	body.text = text
	GameUIStyle.apply_reading_size(body,15)
	body.add_theme_color_override("default_color", GameUIStyle.TEXT_MAIN)
	body.add_theme_constant_override("line_separation", 5)
	scroll.add_child(body)
	var body_ref: WeakRef=weakref(body)
	scroll.resized.connect(func():
		var current:=body_ref.get_ref() as RichTextLabel
		if current: current.custom_minimum_size.x = maxf(1, scroll.size.x - 20))
	var button_host: Container=box
	if buttons.size()>3:
		var button_scroll:=ScrollContainer.new()
		button_scroll.name="ActionsScroll"
		button_scroll.custom_minimum_size.x=290
		button_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
		button_scroll.follow_focus=true
		content_row.add_child(button_scroll)
		var list:=VBoxContainer.new()
		list.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation",6)
		button_scroll.add_child(list)
		button_host=list
	var first_button: Button
	for entry in buttons:
		var button := Button.new()
		button.text = entry.title
		button.clip_text = true
		button.tooltip_text = entry.get("tooltip", entry.title)
		button.custom_minimum_size.y = 38
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.disabled = bool(entry.get("disabled", false))
		var identity: Dictionary=entry.get("identity",{})
		for key in identity: button.set_meta(key,identity[key])
		GameUIStyle.apply_button(button)
		button.pressed.connect(entry.callback)
		button_host.add_child(button)
		if not button.disabled and (first_button == null or entry.get("focused",false)): first_button = button
	_layout_modal()
	if first_button: first_button.call_deferred("grab_focus")
	GameUIStyle.begin_modal(modal)

func _layout_modal() -> void:
	var viewport := get_viewport().get_visible_rect().size
	if is_instance_valid(_utility):
		_utility.offset_left=-230; _utility.offset_right=-24
		_utility.offset_bottom=-128 if viewport.x<1100 else -38
		_utility.offset_top=_utility.offset_bottom-46
	if is_instance_valid(_heading_panel):
		var width := minf(330, viewport.x - 580)
		_heading_panel.offset_left = -width * .5
		_heading_panel.offset_right = width * .5
	if not is_instance_valid(_modal_panel): return
	if is_instance_valid(modal) and modal.get_meta("inspection",false):
		var extent:=Vector2(minf(440,viewport.x*.43),viewport.y-100)
		var actor:=get_tree().get_first_node_in_group("player") as Node2D
		var actor_x:=actor.get_global_transform_with_canvas().origin.x if actor else viewport.x*.5
		var left:=18.0 if actor_x>viewport.x*.66 else viewport.x-extent.x-18
		_modal_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_modal_panel.offset_left=left; _modal_panel.offset_right=left+extent.x
		_modal_panel.offset_top=30; _modal_panel.offset_bottom=30+extent.y
		return
	var extent := GameUIStyle.menu_extent(viewport) if _modal_panel.get_meta("full_menu",false) else Vector2(minf(_modal_extent.x, viewport.x - 48), minf(_modal_extent.y, viewport.y - 48))
	_modal_panel.offset_left = -extent.x * .5
	_modal_panel.offset_right = extent.x * .5
	_modal_panel.offset_top = -extent.y * .5
	_modal_panel.offset_bottom = extent.y * .5

func _update_terrain() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if not player or not GameRuntime.instance: return
	var surfaces := GameRuntime.instance.get_simulation_runtime().get_surface_manager()
	var state: String = surfaces.surface_at(player.global_position).state
	var title := SurfaceManager.surface_title(state)
	var detail: String = {"dry": "Shift 施法 · 恩赐兑现", "wet": "清洗 / 凝霜 / 导电", "frozen": "凝霜控制 · 冲击可破冰", "burning": "燃烧危险 · 水可灭火", "electrified": "感电危险 · 注意站位", "poisoned": "中毒危险 · 清水可清洗", "steam": "蒸汽掩护 · 投射物减伤", "oiled": "可燃介质 · 小心引火"}.get(state, "")
	_terrain_label.text = title+" · "+detail
	_terrain_label.tooltip_text="脚下介质："+title+"\n"+detail
	_terrain_label.get_parent().visible=state!="dry"
	if player is Player and player.survival:
		var needs: SurvivalNeeds=player.survival.needs
		var warnings: Array[String]=[]
		if needs.nutrition<=20: warnings.append("饥饿")
		if needs.hydration<=20: warnings.append("缺水")
		if needs.fatigue>=60: warnings.append("疲惫")
		_survival_label.text=" · ".join(warnings)+"   N 查看补给"
		_survival_label.get_parent().visible=not warnings.is_empty()
	else: _survival_label.get_parent().hide()
	_terrain_label.add_theme_color_override("font_color", GameUIStyle.TEXT_MUTED if state == "dry" else Color(SurfaceCatalog.color_for(state), 1))

func show_pause() -> void:
	if pause_provider.is_valid():
		pause_provider.call()
		return
	show_panel("远征暂停", "知识、委托奖励和已清理区域自动保存。菜单撤离需站定3秒，受伤会打断；返营后主动休整。解开检修机关后，营地会开放直达该区域的通路。\n\n已清区域可单独重试：耗材照常消耗，击杀无经验、掉落或残魂，探索进度保留。重置整轮遭遇则重新开启全部战斗。", [
		{"title": "继续", "callback": close_modal},
		{"title": "装备与构筑", "callback": func(): equipment_requested.emit()},
		{"title": "返回营地", "callback": retreat_requested.emit},
		{"title": "重试本区（无击杀奖励）", "disabled": not practice_available.is_valid() or not practice_available.call(), "callback": func(): practice_requested.emit()},
		{"title": "重置遭遇，保留已学知识", "callback": func(): close_modal(); replay_requested.emit()},
	])

func show_journal() -> void:
	if journal_action.is_valid():
		journal_action.call()
		return
	if journal_provider.is_valid():
		show_panel("探索日志", journal_provider.call(), [{"title": "元素关系：线索与验证", "callback": elements_requested.emit}, {"title": "实验路线与配置记录", "callback": trials_requested.emit}, {"title": "继续探索", "callback": close_modal}])
		return
	var text := InputBindings.menu_help("行动提示\n左键攻击，右键格挡；Q/E/R与1—0独立快捷槽，K编组动作或物品。\n法阵内火花产生远程法术；新阵替换旧阵。J关闭日志。\n\n监狱路线\n营地 → 外院 → 火药库 → 重卫关隘 → 熔炉大厅\n可选支路：外院的军械档案、火药库的排水回廊。\n\n发现记录\n")
	for entry in progress.journal:
		text += "\n%s\n%s\n" % [entry.title, entry.text]
	if progress.journal.is_empty():
		text += "还没有发现记录。先阅读营地手记和外院入口的铭刻记录。"
	show_panel("探索日志", text, [{"title": "继续探索", "callback": close_modal}])

func show_view(title: String, content: Control, page := "") -> void:
	show_panel(title,"",[],false,Vector2(1080,660))
	var box:=_modal_panel.find_child("ModalBody",true,false) as VBoxContainer
	_modal_panel.set_meta("full_menu",true)
	var old_header:=box.get_child(0)
	box.remove_child(old_header); old_header.queue_free()
	var old_separator:=box.get_child(0); box.remove_child(old_separator); old_separator.queue_free()
	var header_host:=VBoxContainer.new(); box.add_child(header_host); box.move_child(header_host,0)
	GameUIStyle.menu_header(header_host,title,page,close_modal,navigation_request)
	var ribbon:=HBoxContainer.new(); header_host.add_child(ribbon)
	ribbon.add_child(FoundationWidgets.label(heading.text,12,true))
	_menu_clock=FoundationWidgets.label(WorldTime.instance.stamp() if WorldTime.instance else "",12,true)
	_menu_clock.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT; ribbon.add_child(_menu_clock)
	box.add_child(HSeparator.new())
	var footer:=HBoxContainer.new(); box.add_child(footer)
	footer.add_child(FoundationWidgets.label("Tab 切换焦点 · Esc 收起",12,true))
	_menu_resources=FoundationWidgets.label("",12); _menu_resources.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT; footer.add_child(_menu_resources)
	_layout_modal()
	var scroll := _modal_panel.find_child("BodyScroll",true,false) as ScrollContainer
	var old := scroll.get_child(0)
	scroll.remove_child(old)
	old.queue_free()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)

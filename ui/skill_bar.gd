class_name SkillBar
extends HBoxContainer
## Combat shortcuts. Clicking opens explicit preparation; it never casts.

class TooltipSlot extends PanelContainer:
	func _make_custom_tooltip(for_text: String) -> Object:
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override("panel", GameUIStyle.panel_style(.99, 5, GameUIStyle.BORDER_STRONG))
		var label := Label.new()
		label.custom_minimum_size.x = 350
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.text = for_text
		GameUIStyle.apply_label(label, 12, GameUIStyle.TEXT_MAIN)
		panel.add_child(label)
		return panel

const SLOT_SIZE := Vector2(44, 58)
const HAND_SIZE := Vector2(50, 46)

var _skill_manager: SkillManager = null
var _panels: Array[PanelContainer] = []
var _icons: Array[TextureRect] = []
var _masks: Array[ColorRect] = []
var _bind_labels: Array[Label] = []
var _cd_labels: Array[Label] = []
var _sources: Array[String] = []  ## "left", "right", "slot_0", ...
var _preview_elapsed := 0.1
var _preview_position := Vector2.ZERO
var _preview_empower := false
var _combination_hint: Label
var _hint_panel: PanelContainer
var _preparation_bar: ProgressBar
var _cost_labels: Array[Label] = []
var _variant_labels: Array[Label] = []
var _affinity_strips: Array[ColorRect] = []
var _icon_keys: Array = []
var _hover_source := ""


func setup(sm: SkillManager) -> void:
	_skill_manager = sm
	_skill_manager.binding_changed.connect(func(_source: String): _refresh_all(); _invalidate_previews())
	_skill_manager.cooldown_changed.connect(_on_cooldown)
	_skill_manager.skill_upgraded.connect(_invalidate_previews)
	_skill_manager.cast_committed.connect(_on_cast_feedback)
	_skill_manager.combinations.supplies.changed.connect(_invalidate_previews)
	var buffs := sm.get_parent().get_node_or_null("BuffManager") as BuffManager
	if buffs: buffs.buffs_changed.connect(_invalidate_previews)
	var equipment := sm.get_parent().get_node_or_null("EquipmentManager") as EquipmentManager
	if equipment: equipment.loadout_changed.connect(_invalidate_previews)
	_build()


func _build() -> void:
	for child in get_children():
		child.queue_free()
	_cost_labels.clear(); _variant_labels.clear(); _affinity_strips.clear(); _icon_keys.clear()
	_panels.clear(); _icons.clear(); _masks.clear(); _bind_labels.clear(); _cd_labels.clear(); _sources.clear()

	for source in QuickslotLoadout.SOURCES:
		_add_item(source,InputBindings.label(InputBindings.action_for_source(source)),SLOT_SIZE)

	_refresh_all()
	_hint_panel = PanelContainer.new()
	_hint_panel.set_as_top_level(true)
	_hint_panel.custom_minimum_size.x = 0
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.add_theme_stylebox_override("panel", GameUIStyle.quiet_panel(.86))
	add_child(_hint_panel)
	var details := VBoxContainer.new()
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.add_child(details)
	_combination_hint = Label.new()
	_combination_hint.custom_minimum_size.x = 0
	_combination_hint.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	_combination_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	GameUIStyle.apply_font_size(_combination_hint,14)
	_combination_hint.add_theme_color_override("font_color", GameUIStyle.TEXT_MAIN)
	_combination_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_child(_combination_hint)
	_preparation_bar = ProgressBar.new()
	_preparation_bar.show_percentage = false
	_preparation_bar.max_value = 1
	GameUIStyle.apply_progress(_preparation_bar, GameUIStyle.GOLD, 5)
	_preparation_bar.hide()
	details.add_child(_preparation_bar)


func _process(_delta: float) -> void:
	if not _skill_manager or not _skill_manager.combinations or not is_instance_valid(_combination_hint):
		return
	var empower := Input.is_key_pressed(KEY_SHIFT)
	var actor_position: Vector2 = _skill_manager.get_parent().global_position
	if empower != _preview_empower or not actor_position.is_equal_approx(_preview_position): _invalidate_previews()
	_preview_empower = empower
	_preview_position = actor_position
	_preview_elapsed += _delta
	if _preview_elapsed < 0.1: return
	_preview_elapsed = 0.0
	_refresh_items()
	var controller := _skill_manager.combinations
	var actor := _skill_manager.get_parent() as Player
	var source := actor.casting.aimed_source() if actor else ""
	if source.is_empty(): source=_hover_source
	if source.is_empty() and actor and is_instance_valid(actor.material_wheel): source=actor.material_wheel.last_source
	if _skill_manager.shortcuts.binding(source).get("kind","")=="item":
		_show_item_hint(actor,source)
		return
	var hint_instance := _skill_manager.get_instance(source if not source.is_empty() else "right")
	if not hint_instance:
		for candidate in _sources:
			hint_instance = _skill_manager.get_instance(candidate)
			if hint_instance: break
	var action := hint_instance.data if hint_instance else null
	if not action:
		_combination_hint.hide()
		_hint_panel.hide()
		return
	_combination_hint.show()
	_hint_panel.visible=(not source.is_empty() or not controller.pending.is_empty()) and not (actor and actor.ui_blocked) and not (actor and is_instance_valid(actor.material_wheel) and actor.material_wheel.visible)
	var previews: Dictionary = {}
	var hint_source:=source if not source.is_empty() and _skill_manager.get_instance(source) else "right"
	if not _skill_manager.get_instance(hint_source):
		for candidate in _sources:
			if _skill_manager.get_instance(candidate)==hint_instance: hint_source=candidate; break
	var hint_key := hash([hint_instance.base_data, hint_instance.upgrade_ranks,_skill_manager.selection_for_source(hint_source)])
	previews[hint_key] = _skill_manager.preview_source(hint_source, empower)
	var plan: CastPlan = previews[hint_key]
	var action_name: String = action.display_name
	if not controller.pending.is_empty():
		plan = controller.pending
		action_name = plan.action.display_name
	var detailed: bool=not _hover_source.is_empty() or actor and not actor.casting.aimed_source().is_empty()
	var text := InputBindings.label(InputBindings.action_for_source(hint_source))+" · "+("Shift · " if empower else "") + "%s → %s · %s · %s" % [action_name, plan.effect_label, plan.cost_label(),_skill_manager.spell_forms.label(hint_source)]
	if action.cast_type=="channel": text+="（每脉冲最多；累计结算）"
	if detailed: text += " · " + ("前方%.0f、%.0f°锥形"%[plan.delivery_reach,plan.delivery_angle] if plan.delivery_reach>0 else controller.effect_scope(plan.skill))
	if not plan.material_costs.is_empty() and detailed:
		text += " · " + controller.supplies.describe_cost(plan.material_costs)
	var boon_hint := controller.boon_hint(plan)
	if not boon_hint.is_empty() and detailed:
		text += "\n" + boon_hint
	if not controller.pending.is_empty():
		text += "\n准备：%s · %.1fs" % [controller.pending.effect_label, maxf(0, controller.pending.remaining)]
	elif not plan.ready:
		text += "\n" + plan.reason
	_combination_hint.text = text
	_preparation_bar.visible = not controller.pending.is_empty()
	if _preparation_bar.visible:
		_preparation_bar.value = 1 - controller.pending.remaining / maxf(.001, controller.pending.preparation)
	_place_hint()
	for i in range(_sources.size()):
		if _skill_manager.shortcuts.binding(_sources[i]).get("kind","")=="item": continue
		_bind_labels[i].text=InputBindings.label(InputBindings.action_for_source(_sources[i]))
		var instance := _skill_manager.get_instance(_sources[i])
		_variant_labels[i].text=""
		if instance and not instance.data.operation_id.is_empty():
			var operation:=SpellOperationCatalog.default_catalog().operation(instance.data.operation_id)
			var choice:=_skill_manager.selection_for_source(_sources[i])
			var payload:=operation.payload(str(choice.get("payload",controller.supplies.selected.get(instance.data.get_id(),operation.default_payload)))) if operation else null
			if payload: _variant_labels[i].text=("随"+payload.title.left(1)) if _skill_manager.spell_forms.automatic(_sources[i]) else payload.title.left(2)
		elif instance:
			var modifier:=str(_skill_manager.selection_for_source(_sources[i]).get("modifier",""))
			if not modifier.is_empty(): _variant_labels[i].text=controller.supplies.title(modifier).left(2)
		var preview: CastPlan
		if instance and (controller.handles(instance.data) or not instance.data.operation_id.is_empty()):
			var key := hash([instance.base_data, instance.upgrade_ranks,_skill_manager.selection_for_source(_sources[i])])
			if not previews.has(key):
				previews[key] = _skill_manager.preview_source(_sources[i], empower)
			preview = previews[key]
			var comparison_key := str(key) + ":comparison"
			if not previews.has(comparison_key):
				var alternate := _skill_manager.preview_source(_sources[i], not empower)
				previews[comparison_key] = instance.data.display_name + "\n\n普通 · " + _brief_plan(alternate if empower else preview) + "\n\nShift · " + _brief_plan(preview if empower else alternate) + "\n\n费用以当前预览为准；普通喷洒只耗剂量 · K配置此槽，未固定来源时跟随G"
			var binding:=InputBindings.action_for_source(_sources[i])
			_panels[i].tooltip_text = "按键："+InputBindings.labels(binding)+"\n"+previews[comparison_key]+"\n"+_skill_manager.spell_forms.label(_sources[i])+" · 世界滚轮切换最近动作形式\n"+QuickslotMaterials.stock_text(actor,preview.material_costs)
		if preview:
			var icon_key: Variant = instance.data.icon if instance.data.icon else instance.data.icon_atlas_index
			if _icon_keys[i] != icon_key:
				_icons[i].texture = InterfaceIcons.skill(instance.data)
				_icon_keys[i] = icon_key
			_cost_labels[i].text = ("%d/次"%preview.cost if instance.data.cast_type=="channel" else str(preview.cost)) if preview.requires_magic else "1剂"
			_cost_labels[i].modulate = GameUIStyle.TEXT_MAIN if preview.ready else GameUIStyle.GOLD
			var accent := ElementVisuals.color_for(preview.skill.tags)
			_affinity_strips[i].color = Color(accent, .85)
			(_panels[i].get_theme_stylebox("panel") as StyleBoxFlat).border_color = Color(accent,.55) if not preview.rule_id.is_empty() else GameUIStyle.PANEL_BORDER
			_icons[i].modulate=accent.lightened(.3) if preview.ready else GameUIStyle.TEXT_DISABLED
			if actor and preview.requires_magic and not actor.mana_component.can_cast(): _cost_labels[i].text="锁"
			_cost_labels[i].visible=_hover_source==_sources[i] or source==_sources[i] or not preview.ready
		_update_cooldown(i, preview)

func _on_cast_feedback(_plan: CastPlan) -> void:
	_invalidate_previews()

func _invalidate_previews(_a: Variant = null, _b: Variant = null, _c: Variant = null, _d: Variant = null) -> void:
	_preview_elapsed = 0.1


func _add_item(source: String, label: String, size: Vector2) -> void:
	_sources.append(source)

	var panel := TooltipSlot.new()
	panel.custom_minimum_size = size
	panel.add_theme_stylebox_override("panel", GameUIStyle.slot_style())
	panel.mouse_entered.connect(func(): _hover_source=source; _invalidate_previews())
	panel.mouse_exited.connect(func():
		if _hover_source==source: _hover_source=""
		_invalidate_previews())
	add_child(panel)
	_panels.append(panel)

	var inner := Control.new()
	inner.custom_minimum_size = size
	inner.clip_contents = true
	panel.add_child(inner)

	var icon := TextureRect.new()
	icon.size = Vector2(24,24)
	icon.position=Vector2(10,19)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.modulate = Color(1, 1, 1, 0.3)
	inner.add_child(icon)
	_icons.append(icon)
	_icon_keys.append(null)
	var strip := ColorRect.new()
	strip.size = Vector2(size.x, 2)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(strip)
	_affinity_strips.append(strip)
	var cost := Label.new()
	cost.position = Vector2(0, size.y-18)
	cost.size=Vector2(size.x-3,18); cost.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	GameUIStyle.apply_label(cost, 10, GameUIStyle.TEXT_MAIN)
	cost.add_theme_color_override("font_shadow_color", Color.BLACK)
	cost.add_theme_constant_override("shadow_offset_x", 1)
	cost.add_theme_constant_override("shadow_offset_y", 1)
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(cost)
	_cost_labels.append(cost)
	var variant:=Label.new()
	variant.position=Vector2(2,size.y-17); variant.size=Vector2(36,15)
	variant.hide()
	GameUIStyle.apply_font_size(variant,12)
	variant.add_theme_color_override("font_color",GameUIStyle.TEXT_MAIN)
	variant.add_theme_color_override("font_shadow_color",Color.BLACK)
	variant.add_theme_constant_override("shadow_offset_x",1); variant.add_theme_constant_override("shadow_offset_y",1)
	variant.mouse_filter=Control.MOUSE_FILTER_IGNORE
	inner.add_child(variant); _variant_labels.append(variant)


	var mask := ColorRect.new()
	mask.size = Vector2(size.x, 0)
	mask.color = Color(0.01, 0.015, 0.02, 0.76)
	mask.visible = false
	inner.add_child(mask)
	_masks.append(mask)

	var cd_label := Label.new()
	cd_label.size = size
	GameUIStyle.apply_font_size(cd_label,13)
	cd_label.add_theme_color_override("font_color", Color.WHITE)
	cd_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cd_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cd_label.visible = false
	inner.add_child(cd_label)
	_cd_labels.append(cd_label)

	var bind_label := Label.new()
	GameUIStyle.apply_font_size(bind_label,12)
	bind_label.add_theme_color_override("font_color", GameUIStyle.TEXT_MUTED)
	bind_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bind_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	bind_label.size = Vector2(size.x - 2, size.y - 2)
	bind_label.position = Vector2.ZERO
	bind_label.text = label
	inner.add_child(bind_label)
	_bind_labels.append(bind_label)
	for child in panel.find_children("*","Control",true,false): child.mouse_filter=Control.MOUSE_FILTER_IGNORE
	panel.gui_input.connect(_slot_pointer.bind(source))


func _slot_pointer(event: InputEvent, source: String) -> void:
	if not event is InputEventMouseButton or not event.pressed or event.button_index not in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]: return
	var actor:=_skill_manager.get_parent() as Player
	if not actor or actor.ui_blocked or actor.health_component.is_dead: return
	actor.input_controller.pointer_consumed()
	accept_event()
	actor.material_wheel.inspect_slot(source,actor.actor_context.actions.facing)

func _refresh_all() -> void:
	for i in range(_sources.size()):
		_refresh_idx(i)


func _refresh_idx(idx: int) -> void:
	var src := _sources[idx]
	var skill: SkillData = null
	var instance:=_skill_manager.get_instance(src)
	if instance: skill=instance.data

	var icon := _icons[idx]
	_icon_keys[idx] = (skill.icon if skill.icon else skill.icon_atlas_index) if skill else null
	if skill:
		icon.texture = InterfaceIcons.skill(skill)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		icon.modulate = Color(1, 1, 1, 1)
	else:
		icon.texture = null
		icon.modulate = Color(1, 1, 1, 0.12)

	_affinity_strips[idx].color = Color(ElementVisuals.color_for(skill.tags), .8) if skill else Color.TRANSPARENT
	_cost_labels[idx].text = (str(skill.mp_cost) if skill.requires_magic else "1剂") if skill else ""
	_cost_labels[idx].tooltip_text = "实际费用见预览；普通喷洒只消耗所选瓶内剂量"
	_bind_labels[idx].visible = true
	_bind_labels[idx].text=InputBindings.label(InputBindings.action_for_source(src))
	_panels[idx].tooltip_text = ("%s\n%s" % [skill.display_name, skill.description] if skill else "空槽")+"\n点击配置 · 按快捷键施放"
	_update_cooldown(idx)


func _update_cooldown(idx: int, plan: CastPlan = null) -> void:
	if _skill_manager.shortcuts.binding(_sources[idx]).get("kind","") in ["item","technique"]: return
	var state := _skill_manager.get_cooldown_state(_sources[idx], plan)
	var remaining: float = state.remaining
	var total: float = state.duration
	var size := SLOT_SIZE
	var mask := _masks[idx]
	var cd_label := _cd_labels[idx]

	if remaining > 0 and total > 0:
		mask.size = Vector2(size.x, size.y * remaining / total)
		mask.visible = true
		cd_label.text = "%.1f" % remaining
		cd_label.visible = true
	else:
		mask.visible = false
		cd_label.visible = false


func _on_cooldown(source: String, _remaining: float, _total: float) -> void:
	for i in range(_sources.size()):
		if _sources[i] == source:
			_update_cooldown(i)
			return

func _brief_plan(plan: CastPlan) -> String:
	var text := plan.effect_label + " · " + plan.cost_label()
	if not plan.material_costs.is_empty(): text += "\n" + _skill_manager.combinations.supplies.describe_cost(plan.material_costs)
	var boon := _skill_manager.combinations.boon_hint(plan)
	if not boon.is_empty(): text += "\n" + boon
	if not plan.ready: text += "\n" + plan.reason
	return text

func _refresh_items() -> void:
	for i in range(_sources.size()):
		_bind_labels[i].text=InputBindings.label(InputBindings.action_for_source(_sources[i]))
		var binding:=_skill_manager.shortcuts.binding(_sources[i])
		if binding.get("kind","")=="technique":
			var view:=QuickslotView.technique_state(_skill_manager.get_parent(),binding)
			_variant_labels[i].text=str(view.get("element","")) if not str(view.get("element","")).is_empty() else "武技"
			if view.get("linked",false): _variant_labels[i].text="接势"
			_icons[i].texture=GameUIStyle.icon("swords"); _icons[i].modulate=Color.WHITE if view.ready else GameUIStyle.TEXT_DISABLED
			_cost_labels[i].text="%.0f体"%view.cost; _cost_labels[i].visible=true
			_cd_labels[i].text="%.1f"%view.remaining; _cd_labels[i].visible=view.remaining>0
			_panels[i].tooltip_text=view.title+"\n"+view.detail
			_masks[i].visible=false; _affinity_strips[i].color=GameUIStyle.GOLD
			continue
		if binding.get("kind","")!="item": continue
		_variant_labels[i].text=""
		var view:=QuickslotView.item_state(_skill_manager.get_parent(),binding)
		var definition:=ItemCatalog.default_catalog().definition(str(binding.item_id))
		_icons[i].texture=InterfaceIcons.item(definition); _icons[i].modulate=Color.WHITE if view.ready else GameUIStyle.TEXT_DISABLED
		_cost_labels[i].text="×%d"%view.count
		_cd_labels[i].text=""; _cd_labels[i].visible=false
		_cost_labels[i].visible=true
		_panels[i].tooltip_text=view.title+"\n"+view.detail
		_masks[i].visible=false; _affinity_strips[i].color=GameUIStyle.GOLD

func _place_hint() -> void:
	var width:=minf(620,get_viewport_rect().size.x-560)
	width=maxf(360,width)
	_hint_panel.size = Vector2(width, 0)
	_hint_panel.global_position = Vector2(get_viewport_rect().size.x*.5-width*.5,global_position.y-_hint_panel.size.y-12)

func _show_item_hint(actor: Player, source: String) -> void:
	var binding:=_skill_manager.shortcuts.binding(source)
	var view:=QuickslotView.item_state(actor,binding)
	var scope:="同类口袋物品" if str(binding.get("uid","")).is_empty() else "指定实物"
	_combination_hint.text=InputBindings.label(InputBindings.action_for_source(source))+" · "+view.title+" · 余量%d · %s"%[view.count,scope]+("\n"+view.detail if not view.ready else "")
	_combination_hint.show(); _preparation_bar.hide()
	_hint_panel.visible=not actor.ui_blocked and not actor.material_wheel.visible
	_place_hint()

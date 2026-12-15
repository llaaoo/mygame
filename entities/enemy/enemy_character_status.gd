extends Node2D
## Reads the same resources and pending plan as the player HUD.
var actor: Enemy
var _clock := 0.0
var _label: Label
func _ready() -> void:
	_label=Label.new()
	_label.position=Vector2(-100,-98)
	_label.size.x=200
	_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size",11)
	_label.add_theme_color_override("font_outline_color",Color("171914"))
	_label.add_theme_constant_override("outline_size",4)
	_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	add_child(_label)
func _process(delta: float) -> void:
	_clock-=delta
	if _clock>0:return
	_clock=.1
	# Hidden labels still pay shaping/layout costs when their text changes. Gate
	# the expensive status projection before querying it; bars remain independent.
	queue_redraw()
	var awareness:=actor.actor_context.awareness if actor.actor_context else null
	var distant:=not is_instance_valid(actor.player) or actor.position.distance_squared_to(actor.player.position)>=260.0*260.0
	var post:=awareness and awareness.rules and awareness.rules.role in [EncounterTactics.Role.BULWARK,EncounterTactics.Role.SKIRMISHER]
	_label.visible=is_instance_valid(actor.player) and (not distant or (post and awareness.phase=="engaged" and actor.position.distance_to(actor.player.position)<=440)) and actor.can_see(actor.player)
	if not _label.visible:return
	var physical:=actor.actor_context.actions if actor.actor_context else null
	if distant:
		# A distant post shows one readable cue. Keep inspection and effects local.
		var arrows:=physical.ready_ammunition()
		var cue:=""
		if arrows>=0:
			cue="箭尽" if arrows==0 else ("拉弦" if physical.drawing_arrow() else "余箭")+" ×%d"%arrows
		elif physical.guarding and awareness.coordinator.cover_position(actor.actor_context,actor.player).is_finite():
			cue="侧翼掩护"
		_label.visible=not cue.is_empty()
		if _label.visible:_layout(cue,112,-76)
		return
	var plan := actor.skill_manager.combinations.pending
	var buffs:=actor.get_node("BuffManager") as BuffManager
	var partial:=buffs.buildup.snapshot()
	var in_combat:=not actor.story_truce and physical and (not partial.is_empty() or buffs.has_buff("burning") or buffs.has_buff("poison") or physical.busy() or physical.guarding or is_instance_valid(actor.player) and actor.player.actor_context and (actor.player.actor_context.actions.busy() or actor.player.actor_context.actions.guarding or actor.player.actor_context.actions.counter_remaining>0))
	var warning: bool=awareness!=null and awareness.phase=="warning" and awareness.rules!=null
	var text:=actor.enemy_name
	if physical and physical.context and physical.context.items:
		var arrows:=physical.ready_ammunition()
		if arrows>=0:text+=" · "+("箭尽" if arrows==0 else "余箭 %d"%arrows)
	# Observe the executor's committed phase, not the legacy preparation clock.
	# Its direction/range drawing remains the only world telegraph.
	var action_caption:=_action_caption(physical)
	if not action_caption.is_empty():text+="\n"+action_caption
	elif physical and physical.guarding and awareness and awareness.rules.role==EncounterTactics.Role.BULWARK:
		text+="\n侧翼掩护" if awareness.coordinator.cover_position(actor.actor_context,actor.player).is_finite() else "\n格挡"
	if awareness and (warning or not in_combat):text+="\n"+awareness.caption()
	# Encounter rules live on this regional awareness, not on the shared body.
	# Warning is the existing opportunity to read a counter and withdraw, without
	# opening a near-range inventory panel or stopping normal AI.
	if warning: text+="\n"+awareness.rules.observation
	var buildup_text:=StatusPresentation.buildup_text(buffs)
	var harmful_text:=StatusPresentation.harmful_text(buffs)
	if not buildup_text.is_empty(): text+="\n"+buildup_text
	if not harmful_text.is_empty(): text+="\n"+harmful_text
	if not in_combat and actor.mana_component.can_cast(): text+="\nMP %d/%d"%[actor.mana_component.mp,actor.mana_component.max_mp]
	for entry in (actor.get_node("BuffManager") as BuffManager).get_active_buff_entries():
		if entry.status_id in ["ember_focus","focus","frost_stride","resonant_guard"]:
			text+=" · "+entry.name
	if not plan.is_empty():
		text+="\n"+plan.action.display_name+(" → "+plan.effect_label if plan.action.display_name!=plan.effect_label else "")
	if actor.physical_loot and not in_combat and actor.position.distance_squared_to(actor.player.position)<PlayerInputController.INTERACT_RANGE*PlayerInputController.INTERACT_RANGE:
		text += "\n[F] 交涉 · 停战中" if actor.story_truce else "\n[F] 观察穿戴与行囊"
	_layout(text,240.0 if warning else 200.0,-76.0 if in_combat else -98.0)

func _layout(text: String,width: float,base_top: float) -> void:
	if _label.text!=text or _label.size.x!=width:
		_label.size.x=width
		_label.text=text
		_label.size.y=0
	_label.position=Vector2(-width*.5,minf(base_top,-54-_label.get_combined_minimum_size().y))
	if is_instance_valid(actor.player):
		_label.modulate=Color("a5d5bd") if actor.story_truce else Color.WHITE
func _action_caption(physical: ActorActionController) -> String:
	if not physical or physical.mode!="attack" or not physical.profile:return ""
	var snapshot:=physical.presentation_snapshot()
	match str(snapshot.get("phase","")):
		"windup":
			if physical.profile.projectile_speed>0:return "远射起手"
			return "重击起手" if physical.profile.guard_pressure>1 else "近击起手"
		"active":return "远射释放" if physical.profile.projectile_speed>0 else "挥击中"
		"recovery":return "收招 · 寻机还击"
	return ""
func _draw() -> void:
	if actor.actor_context and actor.actor_context.rules.tactical_combat:
		draw_rect(Rect2(-23,-30,46,3),Color(.1,.1,.1,.8))
		draw_rect(Rect2(-23,-30,46*actor.actor_context.actions.stability.current/100,3),Color("a5b4b6"))
	for entry in [[actor.health_component.hp,actor.health_component.max_hp,-42,Color(.8,.25,.18)],[actor.mana_component.mp,actor.mana_component.max_mp,-36,Color(.2,.5,.9)]]:
		draw_rect(Rect2(-23,entry[2],46,4),Color(.1,.1,.1,.8))
		draw_rect(Rect2(-23,entry[2],46*clampf(float(entry[0])/entry[1],0,1),4),entry[3])

class_name FrontierHUD
extends CanvasLayer
var game: GrayriverGame
var tracker: Button
var time_label: Label
var interact: Button
var _focus: WeakRef
var _clock := 0.0
var _binding_revision := -1
var _loadout_hint := ""
var _journal_hint := ""
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	layer=GameUIStyle.LAYER_TRACKER
	var root:=Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(root)
	tracker=FrontierWidgets.button("选择要追踪的委托",_open_tracker)
	tracker.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	tracker.offset_left=-276
	tracker.offset_right=-18
	tracker.offset_top=24
	tracker.offset_bottom=116
	tracker.alignment=HORIZONTAL_ALIGNMENT_RIGHT
	tracker.add_theme_stylebox_override("normal",StyleBoxEmpty.new())
	tracker.add_theme_stylebox_override("disabled",StyleBoxEmpty.new())
	GameUIStyle.apply_font_size(tracker,12)
	for state in ["normal","hover","pressed","focus"]:
		var style:=GameUIStyle.quiet_panel(.3); style.border_width_right=2; style.border_color=GameUIStyle.GOLD
		tracker.add_theme_stylebox_override(state,style)
	root.add_child(tracker)
	time_label=FoundationWidgets.label("",12,true)
	time_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
	time_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	time_label.offset_left=-276; time_label.offset_right=-18
	time_label.offset_top=4; time_label.offset_bottom=24
	root.add_child(time_label)
	var prompt:=PanelContainer.new()
	prompt.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	prompt.offset_left=-326
	prompt.offset_right=-18
	prompt.offset_top=-188
	prompt.offset_bottom=-148
	prompt.visible=false
	prompt.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var prompt_style:=GameUIStyle.quiet_panel(.65)
	prompt_style.content_margin_top=4; prompt_style.content_margin_bottom=4
	prompt.add_theme_stylebox_override("panel",prompt_style)
	root.add_child(prompt)
	interact=FrontierWidgets.button("",_interact)
	interact.clip_text=true; interact.set_meta("ui_action","world_interact")
	interact.tooltip_text="点击与F交互相同；须在目标附近"
	prompt.add_child(interact)
func _process(delta: float) -> void:
	# Layout follows current canvas geometry every visible frame; target queries
	# remain throttled. A resize/font update must not wait for the AI/UI query tick.
	if is_instance_valid(interact) and interact.get_parent().is_visible_in_tree(): _layout_prompt()
	_clock-=delta
	if _clock>0 or not game.ready_for_play: return
	_clock=.15
	if _binding_revision!=InputBindings.revision:
		_binding_revision=InputBindings.revision
		_loadout_hint=InputBindings.menu_help("K编组动作或物品")
		_journal_hint=InputBindings.menu_help("旅程  /  J\n选择要追踪的委托")
	time_label.text=WorldTime.instance.stamp()
	tracker.disabled=is_instance_valid(game.ui.modal)
	var selecting:=is_instance_valid(game.player.material_wheel) and game.player.material_wheel.visible
	tracker.visible=not selecting and not game.player.ui_blocked
	time_label.visible=tracker.visible
	game.ui.show_compass_warning(_distant_warning() if tracker.visible else "")
	var goal:=game.guidance.current_goal()
	var orienting:=bool(goal.get("journey",false))
	tracker.visible=tracker.visible and not goal.is_empty()
	tracker.text=_journal_hint
	if not goal.is_empty():
		tracker.text=("下一程\n" if goal.get("followup",false) else "镇中整备\n" if orienting else "行路线索\n" if game.progress.tracked_quest.is_empty() and game.progress.waypoint.is_empty() else "追踪委托\n")+goal.title
		var point:=game.guidance.route_target(goal)
		if not goal.get("navigate",true): pass
		elif point.is_finite():
			var delta_pos:=point-game.player.position
			var angle:=int(round(delta_pos.angle()/(PI/4)))
			var arrow: String=["→","↘","↓","↙","←","↖","↑","↗"][posmod(angle,8)]
			tracker.text+="\n"+arrow+" %.0f步"%(delta_pos.length()/32)
			if game.region_id!=goal.region:
				tracker.text+=" · 先到入口" if game.region_id=="camp" else " · 先到出口"
		else: tracker.text+="\n先探索相关地点；地图不揭示未发现目标"
	var target:=game.player.input_controller.interaction_target()
	_focus=weakref(target) if is_instance_valid(target) else null
	var physical:=game.player.actor_context.actions
	var fighting:=physical.mode in ["attack","dodge","stagger"] or physical.guarding or physical.counter_remaining>0
	interact.get_parent().visible=not game.player.ui_blocked and not fighting and is_instance_valid(target) and not game.player.health_component.is_dead and not get_tree().paused and not selecting and game.player.casting.aimed_source().is_empty() and not game.player.skill_manager.combinations.is_busy()
	if is_instance_valid(target):
		var title: String=target.title if "title" in target else target.enemy_name if target is Enemy else target.interaction_title() if target is SpellWorldObject else "调查"
		interact.text=InputBindings.label("interact")+"  "+title
		interact.tooltip_text=title+" · 点击与"+InputBindings.label("interact")+"交互相同；须在目标附近"
		_layout_prompt()
func _distant_warning() -> String:
	if game.player.health_component.is_dead:return ""
	var urgent: Enemy
	var seconds:=INF
	for enemy: Enemy in game.active_enemies:
		if not is_instance_valid(enemy) or not enemy.actor_context or enemy.health_component.is_dead:continue
		var alert:=enemy.actor_context.awareness
		if not alert or alert.phase!="warning" or alert.warning_remaining()>=seconds:continue
		# Distant or off-screen warnings cannot rely on the nameplate.
		var pos:=enemy.get_global_transform_with_canvas().origin
		var on_screen:=get_viewport().get_visible_rect().grow_individual(-120,-150,-120,-100).has_point(pos)
		if on_screen and enemy.position.distance_to(game.player.position)<260:continue
		if not enemy.can_see(game.player):continue
		urgent=enemy
		seconds=alert.warning_remaining()
	if urgent:
		var angle:=roundi((urgent.position-game.player.position).angle()/(PI/4))
		var arrow: String=["→","↘","↓","↙","←","↖","↑","↗"][posmod(angle,8)]
		return "%s  %s示警 · 退开或找遮挡  %.1f秒"%[arrow,urgent.enemy_name,seconds]
	return ""

func _layout_prompt() -> void:
	var prompt:=interact.get_parent() as Control
	var viewport:=get_viewport().get_visible_rect().size
	# Mouse interaction belongs beside the bottom HUD, outside combat aiming.
	# Moving it above spell details alone can put it directly over an enemy.
	var width:=minf(260,viewport.x*.23)
	var bottom:=viewport.y-100.0
	if is_instance_valid(game.ui._utility) and game.ui._utility.is_visible_in_tree():
		bottom=minf(bottom,game.ui._utility.get_global_rect().position.y-10)
	var hud:=game.get_node_or_null("HUDLayer")
	if hud and hud.skill_bar and hud.skill_bar._hint_panel.is_visible_in_tree():
		width=minf(width,viewport.x-18-hud.skill_bar._hint_panel.get_global_rect().end.x-12)
	prompt.offset_right=-18
	prompt.offset_left=-18-maxf(100,width)
	prompt.grow_vertical=Control.GROW_DIRECTION_BEGIN
	prompt.offset_bottom=bottom-viewport.y
	prompt.offset_top=prompt.offset_bottom-maxf(40,prompt.get_combined_minimum_size().y)
func _interact() -> void:
	if get_tree().paused or not _focus: return
	var target:=_focus.get_ref() as Node2D
	if not game.player.input_controller.request_interaction(target): game.ui.notify("当前无法交互，请靠近目标或结束当前动作。")
func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey and not event is InputEventMouseButton or event is InputEventKey and event.echo or game.ui.modal_locked: return
	if event.is_action_pressed("loot_all") and is_instance_valid(game.ui.modal) and game.ui.modal.has_meta("take_all_request"):
		(game.ui.modal.get_meta("take_all_request") as Callable).call()
		get_viewport().set_input_as_handled(); return
	if event.is_action_pressed("loot_all") and is_instance_valid(game.ui.modal) and game.ui.modal.get_meta("frontier_page","")=="loot":
		game.hub.take_all(); get_viewport().set_input_as_handled(); return

func _open_tracker() -> void:
	var goal:=game.guidance.current_goal()
	if goal.has("journal_id"): game.hub.open_active_quests(goal.journal_id)
	elif goal.get("journey",false): game.hub.open_journey()
	else: game.hub.open("quests")

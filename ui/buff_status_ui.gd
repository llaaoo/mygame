class_name BuffStatusUI
extends PanelContainer
var _buff_manager: BuffManager
var _list: GridContainer
var _rows: Dictionary={}
var _refresh_accum:=0.0
var _overflow: Label
var _player: Player
var _warning: PanelContainer
var _forecast: Label
var _response: Label
func _ready() -> void:
	process_mode=Node.PROCESS_MODE_ALWAYS
	visible=false
	add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	_list=GridContainer.new(); _list.columns=3
	_list.add_theme_constant_override("h_separation",6)
	_list.add_theme_constant_override("v_separation",4)
	var stack:=VBoxContainer.new()
	stack.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(stack)
	stack.add_child(_list)
	_warning=PanelContainer.new()
	_warning.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var style:=GameUIStyle.quiet_panel(.86)
	style.border_width_left=3
	style.border_color=GameUIStyle.HEALTH
	style.content_margin_left=8
	style.content_margin_right=6
	style.content_margin_top=5
	style.content_margin_bottom=5
	_warning.add_theme_stylebox_override("panel",style)
	var lines:=VBoxContainer.new()
	lines.mouse_filter=Control.MOUSE_FILTER_IGNORE
	lines.add_theme_constant_override("separation",1)
	_forecast=FoundationWidgets.label("",13)
	_response=FoundationWidgets.label("",12)
	lines.add_child(_forecast)
	lines.add_child(_response)
	_warning.add_child(lines)
	stack.add_child(_warning)
	_warning.hide()
func setup(player: Player) -> void:
	if not player: return
	_player=player
	# Damage is announced inside the status tick. Read the settled clock before drawing.
	var health:=player.health_component
	if not health.damaged.is_connected(_after_loss):
		health.damaged.connect(_after_loss,CONNECT_DEFERRED)
	_buff_manager=player.get_node_or_null("BuffManager") as BuffManager
	if not _buff_manager: return
	if not _buff_manager.buffs_changed.is_connected(_refresh): _buff_manager.buffs_changed.connect(_refresh)
	_refresh()
func _after_loss(_actual: int,_periodic: bool) -> void:
	if is_instance_valid(_buff_manager): _refresh()

func _process(delta: float) -> void:
	_refresh_accum+=delta
	if _refresh_accum>=.2: _refresh_accum=0; _refresh()
func _refresh() -> void:
	if not _list or not _buff_manager: return
	var entries:=_buff_manager.get_active_buff_entries().filter(func(entry): return entry.id!="equipment_loadout")
	visible=not entries.is_empty()
	_refresh_warning()
	entries.sort_custom(func(a,b):return a.category in StatusPresentation.HARMFUL if (a.category in StatusPresentation.HARMFUL)!=(b.category in StatusPresentation.HARMFUL) else a.remaining<b.remaining)
	tooltip_text="已生效\n"+"\n".join(entries.map(func(entry):return str(entry.name)+" · "+str(entry.description)))
	if not _overflow:
		_overflow=FoundationWidgets.label("",12,true); _list.add_child(_overflow)
	_overflow.text="+%d"%(entries.size()-6); _overflow.visible=entries.size()>6
	entries=entries.slice(0,6)
	var seen: Dictionary={}
	var index:=0
	for entry in entries:
		var id: int=entry.instance_id; seen[id]=true
		if not _rows.has(id):
			_rows[id]=_make_buff_row(entry); _list.add_child(_rows[id])
		var row: Control=_rows[id]
		_list.move_child(row,index); index+=1
		(row.get_meta("name_label") as Label).text=_format_name(entry)
		(row.get_meta("timer_bar") as ProgressBar).value=entry.progress
		(row.get_meta("time") as Label).text=("%ds"%ceili(float(entry.remaining))) if entry.remaining>0 else "∞"
		var stacks:=int(entry.get("stacks",1))
		(row.get_meta("stack") as Label).text=str(stacks) if int(entry.get("capacity",1))>1 else ""
		row.tooltip_text="已生效 · "+_format_name(entry)+"\n"+str(entry.description)
	for id in _rows.keys():
		if not seen.has(id): _rows[id].queue_free(); _rows.erase(id)
	_list.move_child(_overflow,_list.get_child_count()-1)
func _make_buff_row(entry: Dictionary) -> Control:
	var row:=VBoxContainer.new(); row.custom_minimum_size=Vector2(64,54)
	row.add_theme_constant_override("separation",1)
	var box:=Control.new(); box.custom_minimum_size=Vector2(34,26); row.add_child(box)
	var icon:=TextureRect.new(); icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.expand_mode=TextureRect.EXPAND_IGNORE_SIZE; icon.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture=GameUIStyle.icon({"burning":"flame","poison":"flask-conical","frozen":"snowflake","wet":"droplet","electrified":"zap"}.get(str(entry.get("status_id","")),"shield"))
	icon.modulate=ElementVisuals.status_color(str(entry.get("status_id",""))); icon.mouse_filter=Control.MOUSE_FILTER_IGNORE
	box.add_child(icon)
	var stack:=Label.new(); stack.position=Vector2(22,-3); GameUIStyle.apply_label(stack,12,GameUIStyle.GOLD); box.add_child(stack)
	var time:=Label.new(); time.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	GameUIStyle.apply_label(time,12,GameUIStyle.TEXT_MUTED); row.add_child(time)
	var bar:=ProgressBar.new(); bar.max_value=1; bar.show_percentage=false
	GameUIStyle.apply_progress(bar,icon.modulate,2); row.add_child(bar)
	var name:=Label.new(); name.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	name.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER; GameUIStyle.apply_label(name,12); row.add_child(name)
	row.set_meta("name_label",name); row.set_meta("timer_bar",bar); row.set_meta("time",time); row.set_meta("stack",stack)
	for child in row.find_children("*","Control",true,false): child.mouse_filter=Control.MOUSE_FILTER_IGNORE
	return row
func _format_name(entry: Dictionary) -> String:
	var title:=StatusPresentation.title(str(entry.get("status_id","")),str(entry.get("name","状态")))
	if int(entry.get("capacity",1))>1: title+=" %d/%d"%[entry.get("stacks",1),entry.capacity]
	return title

func _refresh_warning() -> void:
	var risks:=_buff_manager.damage_forecast()
	_warning.visible=not risks.is_empty()
	if risks.is_empty(): return
	var first: Dictionary=risks[0]
	var remaining:=0
	var total:=0
	var indefinite:=false
	for risk in risks:
		if risk.count<0:indefinite=true
		remaining+=maxi(1,risk.count)
		total+=risk.damage*maxi(1,risk.count)
	var danger:=total>=_player.health_component.hp
	var effect:=StatusPresentation.title(first.id,first.title) if risks.size()==1 else "多重伤害"
	var loss:="每次约 %d"%first.damage if indefinite and risks.size()==1 else "持续失血" if indefinite else "余 %d 次 · 约 −%d"%[remaining,total]
	_forecast.text=effect+"  "+loss
	_forecast.modulate=Color("ff9b83") if danger else Color("ffcf98")
	var remedy:=""
	for risk in risks:
		remedy=StatusPresentation.remedy_hint(_player,risk.id)
		if not remedy.is_empty(): break
	if remedy.is_empty():remedy="下次伤害约 %.1f 秒后"%maxf(.1,first.next)
	_response.text=("致命风险 · " if danger else "")+remedy
	_response.modulate=Color("ffb299") if danger else GameUIStyle.TEXT_MAIN

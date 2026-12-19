class_name FieldWorkPanel
extends CanvasLayer
## Live controls stay inside the viewport; only the explanation scrolls.
var text: Label
var heading: Label
var bar: ProgressBar
var selector: Button
var previous_button: Button
var method_indicator: Label
var start_button: Button
var cancel_button: Button
var _method_row: HBoxContainer
var _consuming:=false
var _panel: PanelContainer
var _scroll: ScrollContainer
var _summary: Label
var _preparation: Label
var _cost: Label
var _reason: Label
var details_toggle: CheckButton
func _ready() -> void:
	layer = GameUIStyle.LAYER_RUN + 1
	_panel = PanelContainer.new()
	_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", GameUIStyle.panel_style(.96, 6, GameUIStyle.BORDER_STRONG))
	add_child(_panel)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)
	heading=FoundationWidgets.label("现场作业",18)
	box.add_child(heading)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	box.add_child(_scroll)
	var content:=VBoxContainer.new(); content.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	_scroll.add_child(content)
	_summary=FoundationWidgets.label("",15)
	content.add_child(_summary)
	_preparation=FoundationWidgets.label("",13,true); content.add_child(_preparation)
	_cost=FoundationWidgets.label("",13); content.add_child(_cost)
	_reason=FoundationWidgets.label("",13,true); content.add_child(_reason)
	text = FoundationWidgets.label("",13,true)
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(text)
	details_toggle=CheckButton.new(); details_toggle.name="WorkDetailsToggle"; details_toggle.text="查看详细规则"
	details_toggle.toggled.connect(func(expanded: bool): text.visible=expanded; _layout())
	box.add_child(details_toggle)
	bar = ProgressBar.new()
	bar.max_value = 1
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	GameUIStyle.apply_progress(bar, GameUIStyle.GOLD, 8)
	box.add_child(bar)
	# Keep method changes inside the live panel. The full title belongs in the scrollable summary.
	_method_row=HBoxContainer.new()
	box.add_child(_method_row)
	previous_button=FrontierWidgets.button("上一项",Callable())
	selector=FrontierWidgets.button("下一项",Callable())
	for button in [previous_button,selector]:
		button.size_flags_horizontal=Control.SIZE_SHRINK_CENTER
		button.tooltip_text=""
	method_indicator=FoundationWidgets.label("",13,true)
	method_indicator.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	method_indicator.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	_method_row.add_child(previous_button)
	_method_row.add_child(method_indicator)
	_method_row.add_child(selector)
	_show_methods(false)
	var row:=HBoxContainer.new()
	box.add_child(row)
	start_button=FrontierWidgets.button("开始作业",Callable())
	cancel_button=FrontierWidgets.button("取消",Callable())
	GameUIStyle.primary(start_button)
	row.add_child(start_button)
	row.add_child(cancel_button)
	# A mouse click must not leave a button focused and turn the next dodge into a second click.
	for button in [previous_button,selector,start_button,cancel_button,details_toggle]:
		button.focus_mode=Control.FOCUS_NONE
	get_viewport().size_changed.connect(_layout)
	# The full work form may have been laid out in the same input event.
	# Re-anchor after the hidden controls release their minimum size.
	_panel.minimum_size_changed.connect(_layout, CONNECT_DEFERRED)
	_layout()
	hide()

func _layout() -> void:
	var viewport := get_viewport().get_visible_rect().size
	var bottom := minf(136, viewport.y*.2)
	var width := minf(270 if _consuming else 372, viewport.x-36)
	var height := minf(maxf(_panel.get_combined_minimum_size().y,400 if text.visible else 320), viewport.y-bottom-18)
	if _consuming:
		height=_panel.get_combined_minimum_size().y
		# Reserve the right-hand utility buttons and the quickslot feedback.
		bottom=minf(176,viewport.y-height-18)
	_panel.offset_left=-width-18; _panel.offset_right=-18
	_panel.offset_top=-height-bottom; _panel.offset_bottom=-bottom

func present_consumption(title: String,seconds: float,progress: float) -> void:
	if not visible: UIMotion.enter(_panel)
	_consuming=true
	heading.text="%s · %.1f 秒"%[title,maxf(0,seconds)]
	_scroll.hide()
	details_toggle.hide()
	_show_methods(false)
	start_button.hide()
	cancel_button.text="Esc 取消"
	bar.show()
	bar.value=progress
	_layout()
	show()

func display(message: String, progress: float = -1.0) -> void:
	_consuming=false
	cancel_button.text="取消"
	if not visible: UIMotion.enter(_panel)
	var split:=message.find("\n")
	heading.text=message.left(split) if split>=0 else "现场作业"
	text.text=message.substr(split+1) if split>=0 else message
	for label in [_summary,_preparation,_cost,_reason]: label.hide()
	details_toggle.hide(); text.show(); _scroll.show()
	bar.visible = progress >= 0
	bar.value = maxf(0, progress)
	start_button.text=InputBindings.label("interact")+"  开始作业"
	_layout(); show()

func present_work(title: String,summary: String,seconds: float,cost: String,reason: String,guide: String,progress := -1.0) -> void:
	if not visible: UIMotion.enter(_panel)
	_consuming=false
	cancel_button.text="取消"
	if not visible or heading.text!=title: details_toggle.set_pressed_no_signal(false)
	if not visible or heading.text!=title or _summary.text!=summary: _scroll.scroll_vertical=0
	heading.text=title
	_summary.text=summary
	_preparation.text=("剩余准备 %.1f 秒" if progress>=0 else "操作准备 %.1f 秒 · 可中断")%maxf(0,seconds)
	_cost.text="消耗："+(cost if not cost.is_empty() else "无需材料")
	_reason.text="无法开始："+reason if not reason.is_empty() else "准备就绪"
	_reason.add_theme_color_override("font_color",GameUIStyle.GOLD if not reason.is_empty() else GameUIStyle.TEXT_MUTED)
	for label in [_summary,_preparation,_cost,_reason]: label.show()
	text.text=guide
	details_toggle.visible=not guide.is_empty()
	text.visible=details_toggle.visible and details_toggle.button_pressed
	_scroll.show()
	bar.visible=progress>=0; bar.value=maxf(0,progress)
	start_button.text=InputBindings.label("interact")+"  开始作业"
	_layout(); show()

func choices(methods: Array[FieldWorkMethod], selected: int, busy: bool, reason: String) -> void:
	var can_switch:=not busy and methods.size()>1
	_show_methods(can_switch)
	if can_switch:
		method_indicator.text="%d / %d · %s 切换"%[selected+1,methods.size(),InputBindings.label("field_method")]
	start_button.visible=not busy and not methods.is_empty()
	start_button.disabled=not reason.is_empty()
	start_button.tooltip_text=reason

func _show_methods(enabled: bool) -> void:
	_method_row.visible=enabled
	method_indicator.visible=enabled
	for button in [previous_button,selector]:
		button.disabled=not enabled
		button.visible=enabled

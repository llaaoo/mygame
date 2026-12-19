extends Node
## One view per visit. Keep controls, search, focus and scroll position across stock changes.
const W:=preload("res://gameplay/foundation/ui/widgets.gd")
var service: TownServices
var screen: ExpeditionScreen
var rows: Array[Dictionary]=[]
var selected: Dictionary={}
var summary: Label
var links: Dictionary={}
var shelf: Button

func build(adapter: TownServices,focus_id: String) -> ExpeditionScreen:
	service=adapter
	screen=preload("res://gameplay/foundation/ui/expedition_screen.tscn").instantiate()
	screen.add_child(self)
	screen.get_node("Navigation/Caption").text=service.service_title(service.market.actor_id,"店内排产")
	screen.tabs.add_child(W.button("出售原料",service.show.bind(true)))
	screen.tabs.add_child(W.button("购买实物",service.show.bind(false)))
	screen.search.placeholder_text="搜索配方或原料…"
	screen.status.text="店内排产    /    原料与成品归店家，完工时才扣料"
	for definition in service.game.session.production.catalog.entries:
		if definition.actor_id!=service.market.actor_id: continue
		var supplies:=service.game.survival.supplies
		var title:=supplies.title(definition.recipe.output_id)
		var card:=W.card(screen.rows,"%s ×%d"%[title,definition.output_count()])
		var label:=W.label("",14,true)
		card.add_child(label)
		var button:=W.button("",_request.bind(definition.id))
		button.set_meta("ui_action","toggle_order")
		button.set_meta("order_id",definition.id)
		card.add_child(button)
		var inspect:=W.button("供货与成品",_select.bind(definition.id))
		inspect.set_meta("ui_action","inspect_order")
		inspect.set_meta("order_id",definition.id)
		card.add_child(inspect)
		rows.append({"definition":definition,"title":title,"label":label,"button":button,"inspect":inspect,
			"host":card.get_parent(),"search":title+supplies.describe_cost(definition.inputs())})
	screen.search.text_changed.connect(_filter)
	var timer:=Timer.new()
	timer.wait_time=1
	timer.autostart=true
	screen.add_child(timer)
	timer.timeout.connect(_refresh)
	_select(focus_id)
	if not selected.is_empty() and selected.definition.id==focus_id:
		screen.ready.connect(_reveal_order.bind(focus_id),CONNECT_ONE_SHOT)
	return screen

func _reveal_order(id: String) -> void:
	# Scroll after layout without moving keyboard focus onto a start/cancel action.
	var tree:=get_tree()
	await tree.process_frame
	await tree.process_frame
	if not is_inside_tree() or selected.is_empty() or selected.definition.id!=id:return
	var list:=screen.rows.get_parent() as ScrollContainer
	list.ensure_control_visible(selected.button)

func _request(id: String) -> void:
	var row:=_find(id)
	service.production_request(id,row.button.get_meta("cancel_order"))
	_select(id)

func _filter(query: String) -> void:
	for row in rows: row.host.visible=query.is_empty() or str(row.search).contains(query)
	if selected.is_empty() or not selected.host.visible: _select("")

func _find(id: String) -> Dictionary:
	var first: Dictionary={}
	for row in rows:
		if not row.host.visible: continue
		if row.definition.id==id: return row
		if first.is_empty(): first=row
	return first

func _select(id: String) -> void:
	var row:=_find(id)
	if not row.is_empty() and is_same(row,selected):
		_refresh()
		return
	selected=row
	W.clear(screen.detail)
	links.clear()
	if selected.is_empty():
		screen.detail.add_child(W.label("未找到匹配的配方。"))
		return
	var definition:=selected.definition as ProductionDefinition
	screen.detail.add_child(W.label("%s    /    每批 %d 件 · %s 小时"%[selected.title,definition.output_count(),String.num(definition.work_hours,2)],20))
	summary=W.label("",15)
	screen.detail.add_child(summary)
	for key in definition.inputs():
		var link:=W.button("",service.show.bind(true,key,definition.id))
		screen.detail.add_child(link)
		links[key]=link
	shelf=W.button("",service.show.bind(false,definition.recipe.output_id,definition.id))
	screen.detail.add_child(shelf)
	screen.detail.add_child(W.label("各炉共用店内原料，先完工的先取。缺料或满库时停工，恢复后重计工时。休息也算工时。",13,true))
	screen.detail.get_parent().scroll_vertical=0
	_refresh()

func _refresh() -> void:
	for row in rows:
		var definition:=row.definition as ProductionDefinition
		var state:=service.game.session.production.status(definition.id)
		var phase:="未排产"
		if state.scheduled:
			var minutes:=ceili(state.remaining*60/service.game.session.production.seconds_per_hour)
			phase="等候开工" if state.blocked else "还需%d时%02d分"%[minutes/60,minutes%60]
		if state.reason=="capacity": phase+=" · 满库"
		if not state.missing.is_empty(): phase+=" · 缺料"
		var shelf_text:="店存 %d"%state.stock
		if not state.stock and service.game.progress.journal.any(func(entry):return entry.id=="service.production."+definition.id):
			shelf_text="已售罄"
		row.label.text=shelf_text+" · "+phase
		var costs:=definition.inputs()
		for key in costs:
			row.label.text+="\n%s ×%d（店存%d）"%[service.game.survival.supplies.title(key),costs[key],state.available[key]]
		row.button.text="停止排产" if state.scheduled else "安排一批 · "+str(row.title)
		row.button.set_meta("cancel_order",state.scheduled)
		row.button.disabled=state.reason=="producer_dead"
		var current:=is_same(row,selected)
		row.inspect.text="正在查看" if current else "供货与成品"
		row.inspect.disabled=current
		if current: _refresh_detail(definition,state,shelf_text+" · "+phase)

func _refresh_detail(definition: ProductionDefinition,state: Dictionary,headline: String) -> void:
	var store:=service.game.session.inventory
	var lines:=PackedStringArray([headline])
	var costs:=definition.inputs()
	for key in costs:
		var title:=service.game.survival.supplies.title(key)
		var held:=store.clean_count("player",key)
		var gap:=int(state.missing.get(key,0))
		var note:="还缺 %d"%gap if gap else "已备齐"
		lines.append("%s ×%d（店存%d）· %s · 随身 %d"%[title,costs[key],state.available[key],note,held])
		var rule: Dictionary=service.market.demand.get(key,{})
		if not rule.is_empty() and rule.target>state.available[key]:
			lines.append("再收 %d 份%s，每份加付 %d 币"%[rule.target-state.available[key],title,rule.premium])
		var link:=links[key] as Button
		link.text="前往出售 · "+title if held else "未携带可售的"+title
		link.disabled=held==0
	summary.text="\n".join(lines)
	shelf.text="查看货架 · %s ×%d"%[selected.title,state.stock] if state.stock else "货架暂无"+str(selected.title)
	shelf.disabled=state.stock==0

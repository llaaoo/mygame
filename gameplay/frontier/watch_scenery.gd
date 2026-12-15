extends Node2D
## Local stonework and signal lamps. Only completed world facts drive the circuit.
const GATE:="demo.watch.windgate"
const RELAY:="demo.watch.relay"
const SIGNAL:="demo.watch.signal"
const INK:=Color("15191b")
const BRASS:=Color("ae8050")
const COLD:=Color("89bccc")
const FIRE:=Color("ffc468")
const RED:=Color("b54e3b")
const LINEN:=Color("e6d6ad")
var region: String
var progress: ExplorationProgress
var gate: Vector2
var relay: Vector2
var hearth: Vector2
var exterior:=Vector2.INF
var entry: Vector2
var walls: Array[Dictionary]=[]

func mount(game: GrayriverGame,layout: RunRoomLayout) -> void:
	name="WatchScenery"
	region=game.region_id
	progress=game.progress
	z_index=-34
	texture_filter=CanvasItem.TEXTURE_FILTER_NEAREST
	if region=="camp":
		for exit in game.current_data.exits:
			if exit.target=="river_watch": exterior=exit.pos
	else:
		entry=layout.entry_offset
		walls=layout.obstacles
		gate=game.catalog.fact(GATE).get("position",Vector2.INF)
		relay=game.catalog.fact(RELAY).get("position",Vector2.INF)
		hearth=game.catalog.fact(SIGNAL).get("position",Vector2.INF)
	game.region_root.add_child(self)

func signal_stage() -> String:
	if progress.claims.has(SIGNAL): return "lit"
	if progress.claims.has(RELAY): return "connected"
	return "cold"

func _draw() -> void:
	if region=="camp":
		if exterior.is_finite(): _tower(exterior+Vector2(204,82),signal_stage()=="lit")
		return
	if region=="river_watch" and gate.is_finite():
		_court()
	elif region=="river_watch_vault" and relay.is_finite() and hearth.is_finite():
		_vault()
	for wall in walls: _stonework(Rect2(wall.position-wall.size*.5,wall.size))

func _court() -> void:
	# Pointed and forked pennants remain readable without colour.
	var north:=PackedVector2Array([entry+Vector2(60,-72),Vector2(-938,-676),Vector2(660,-676),Vector2(830,-860),gate+Vector2(-65,-116),gate])
	var south:=PackedVector2Array([entry+Vector2(60,99),Vector2(-946,351),Vector2(976,310),Vector2(gate.x,165),gate])
	for path in [north,south]:
		draw_polyline(path,Color("59524755"),90)
		draw_polyline(path,Color("302f31"),77)
		for i in range(1,path.size()):
			var a: Vector2=path[i-1]
			var b: Vector2=path[i]
			var side:=a.direction_to(b).orthogonal()*29
			for j in range(0,int(a.distance_to(b)),48):
				var p:=a.move_toward(b,j)
				draw_line(p-side,p+side,Color("524940"),2)
	for p in [entry+Vector2(115,-90),Vector2(-826,-748),Vector2(-238,-748),Vector2(370,-748),Vector2(798,-846)]:
		_flag(p,true)
	for p in [entry+Vector2(116,153),Vector2(-752,425),Vector2(-277,418),Vector2(224,354),Vector2(636,366),Vector2(1060,288),Vector2(gate.x+58,-228)]:
		_flag(p,false)
	_flag(gate+Vector2(-103,94),false)
	_arch(gate,progress.claims.has(GATE))
	_tower(entry+Vector2(263,-20),signal_stage()=="lit")

func _flag(p: Vector2,red: bool) -> void:
	var cloth:=RED if red else LINEN
	draw_line(p,p+Vector2(46,8),Color("13171a88"),7)
	draw_rect(Rect2(p-Vector2(7,7),Vector2(14,12)),INK)
	draw_line(p,p+Vector2(0,-65),Color("755b42"),5)
	draw_line(p+Vector2(0,-62),p+Vector2(37,-62),BRASS,3)
	draw_rect(Rect2(p+Vector2(-3,-70),Vector2(6,7)),FIRE)
	var hem:=Vector2(21,-21) if red else Vector2(21,-42)
	draw_colored_polygon(PackedVector2Array([p+Vector2(7,-60),p+Vector2(35,-60),p+Vector2(35,-30),p+hem,p+Vector2(7,-30)]),cloth)
	draw_line(p+Vector2(11,-55),p+Vector2(31,-55),INK,2)
	draw_line(p+Vector2(21,-50),p+Vector2(21,-43),INK,4)

func _stonework(rect: Rect2) -> void:
	draw_rect(rect.grow(9),Color("16191c"))
	draw_rect(rect,Color("434850"))
	var top:=rect.grow(-3)
	top.size.y-=16
	for row in ceili(top.size.y/28):
		for col in range(-1,ceili(top.size.x/54)):
			var brick:=Rect2(top.position+Vector2(54*col+27*(row%2),28*row),Vector2(51,25)).intersection(top)
			if not brick.has_area(): continue
			var tone:=Color("676967").lerp(Color("464d52"),posmod(row*3+col*7,13)/13.0)
			draw_rect(brick,tone)
			draw_line(brick.position,brick.position+Vector2(brick.size.x,0),tone.lightened(.25),2)
	for x in range(int(rect.position.x)+5,int(rect.end.x)-12,32):
		draw_rect(Rect2(x,rect.end.y-15,10,14),Color("292e33"))

func _arch(p: Vector2,open: bool) -> void:
	for side in [-1,1]:
		var column:=p+Vector2(side*76,-42)
		_stonework(Rect2(column-Vector2(20,49),Vector2(40,107)))
		draw_line(column+Vector2(0,-39),column+Vector2(0,26),FIRE if open else COLD,5)
	_stonework(Rect2(p+Vector2(-96,-138),Vector2(192,45)))
	if not open:
		for x in range(-42,48,14):
			draw_line(p+Vector2(x,-87),p+Vector2(x,-23+posmod(x,25)),COLD,6)
	else:
		for side in [-1,1]: _lamp(p+Vector2(74*side,-22),FIRE)

func _vault() -> void:
	var stage:=signal_stage()
	var bend:=Vector2(hearth.x,relay.y)
	var path:=PackedVector2Array([relay,bend,hearth])
	draw_polyline(path,INK,19)
	draw_polyline(path,Color("875838"),10)
	draw_polyline(path,Color("462f25") if stage=="cold" else FIRE,4)
	for i in range(1,path.size()):
		for d in range(84,int(path[i-1].distance_to(path[i]))-32,132):
			_lamp(path[i-1].move_toward(path[i],d),Color("51473e") if stage=="cold" else FIRE)
	for radius in [53,71]:
		draw_arc(relay,radius,0,TAU,48,BRASS,5)
	for i in 8:
		var arm:=Vector2.from_angle(i*TAU/8)
		draw_line(relay+arm*52,relay+arm*74,BRASS,8)
	_lamp(relay+Vector2(0,63),FIRE if stage!="cold" else COLD)
	_tower(hearth+Vector2(0,-33),stage=="lit")
	for side in [-1,1]:
		_lamp(hearth+Vector2(side*68,6),FIRE if stage!="cold" else Color("51473e"))

func _lamp(p: Vector2,tint: Color) -> void:
	draw_circle(p,14,INK)
	draw_circle(p,11,BRASS)
	draw_circle(p,8,tint)
	if tint==FIRE:
		draw_circle(p,29,Color(1,.52,.12,.1))
		draw_circle(p,4,Color("fff4cb"))

func _tower(p: Vector2,lit: bool) -> void:
	_stonework(Rect2(p+Vector2(-68,-118),Vector2(136,120)))
	for x in [-54,0,54]:
		_stonework(Rect2(p+Vector2(x-14,-151),Vector2(28,37)))
	for x in [-36,0,36]:
		draw_rect(Rect2(p+Vector2(x-12,-92),Vector2(24,64)),INK)
		if not lit: continue
		draw_rect(Rect2(p+Vector2(x-9,-80),Vector2(18,48)),Color("ec6b30"))
		draw_rect(Rect2(p+Vector2(x-6,-57),Vector2(12,25)),FIRE)
		draw_circle(p+Vector2(x,-50),57,Color(1,.43,.05,.11))
	if lit:
		for i in 21:
			draw_circle(p+Vector2(posmod(i*71,143)-70,-126-posmod(i*43,95)),2,FIRE)

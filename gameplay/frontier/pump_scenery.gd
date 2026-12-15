extends Node2D
## Recessed pipework and shift markings. No collisions, rewards or private world state.
const INK:=Color("171c20")
const IRON:=Color("4e5b5d")
const COPPER:=Color("b57e51")
const LIGHT:=Color("edd7a0")
const FLOW:=Color("63c6ce")
const RUST:=Color("c46140")
const NORTH:="demo.cistern.cooler"
const SOUTH:="demo.cistern.lock"
const GATE:="demo.cistern.decision"
const INTAKE:="demo.cistern.intake"
const CACHE:="demo.maintenance_cache"
const WATER:="demo.water_restored"
const LADDER:="demo.pressure_contained"
var region: String
var progress: ExplorationProgress
var sites: Dictionary={}
var shaft: Vector2
var state: Array=[]

func mount(game: GrayriverGame) -> void:
	name="PumpScenery"
	region=game.region_id
	z_index=-34
	progress=game.progress
	for point in game.current_data.interaction_points():
		if "id" in point: sites[point.id]=point.pos
	for door in game.current_data.exits:
		if LADDER in door.required_claims: shaft=door.pos
	game.region_root.add_child(self)
	game.progress_service.changed.connect(_sync)
	_sync()

func _sync() -> void:
	var next: Array=[]
	for id in [NORTH,SOUTH,INTAKE,CACHE,WATER,LADDER]:
		if progress.claims.has(id): next.append(id)
	if state!=next:
		state=next
		queue_redraw()

func _draw() -> void:
	match region:
		"camp":
			if sites.has_all([CACHE,"demo.restored_water","demo.restored_cook"]): _yard()
		"river_cistern":
			if not sites.has_all([INTAKE,"demo.cistern.water","demo.cistern.shift"]): return
			_studs(Vector2(-1250,0),Vector2(-1250,860))
			_studs(Vector2(-1250,860),Vector2(1240,860))
			_studs(Vector2(1240,860),Vector2(1240,-670))
			var intake: Vector2=sites[INTAKE]
			var spout: Vector2=sites["demo.cistern.water"]
			_pipe(intake,Vector2(intake.x,-840),INTAKE in state)
			_pipe(Vector2(intake.x,-840),Vector2(-1390,-840),WATER in state)
			_pipe(Vector2(-1390,-840),Vector2(-1390,spout.y),WATER in state)
			_pipe(Vector2(-1390,spout.y),spout,WATER in state)
			_wheel(intake+Vector2(-118,-14),INTAKE in state)
			_table(sites["demo.cistern.shift"])
		"river_cistern_depths":
			if not sites.has_all([GATE,NORTH,SOUTH]): return
			var gate: Vector2=sites[GATE]
			for side in [-1,1]:
				var id:=NORTH if side<0 else SOUTH
				var point: Vector2=sites[id]
				var corner:=Vector2(1100,point.y)
				_studs(Vector2(-1250,0),Vector2(-1250,side*864))
				_studs(Vector2(-1250,side*864),Vector2(1300,side*864))
				_studs(Vector2(1300,side*864),Vector2(1300,0))
				_pipe(point,corner,id in state)
				_pipe(corner,Vector2(corner.x,side*60),id in state)
				_gauge(Vector2(corner.x,side*60),id in state)
				_gauge(point+Vector2(-102,-6),id in state)
			_pipe(Vector2(1100,0),gate,WATER in state or LADDER in state)
			_wheel(gate+Vector2(0,-108),WATER in state or LADDER in state)
			_shaft()

func _studs(a: Vector2,b: Vector2) -> void:
	var count:=ceili(a.distance_to(b)/96.0)
	draw_line(a,b,Color("71635355"),12)
	for i in count:
		var p:=a.lerp(b,float(i)/count)
		draw_circle(p,6,INK)
		draw_circle(p,4,Color("e6e1c8"))
		draw_line(p-Vector2(2,0),p+Vector2(2,0),IRON,1)

func _pipe(a: Vector2,b: Vector2,active: bool) -> void:
	var axis:=a.direction_to(b)
	var normal:=axis.orthogonal()
	draw_line(a,b,INK,28)
	draw_line(a,b,IRON,20)
	draw_line(a+normal*6,b+normal*6,Color("9d9b86"),3)
	draw_line(a,b,FLOW if active else Color("694939"),6)
	for i in range(32,int(a.distance_to(b)),96):
		var p:=a+axis*i
		draw_line(p+normal*14,p-normal*14,INK,10)
		draw_line(p+normal*13,p-normal*13,COPPER,6)

func _gauge(p: Vector2,ready: bool) -> void:
	draw_circle(p,36,INK)
	draw_circle(p,32,COPPER)
	draw_circle(p,28,Color("d4c9a5"))
	draw_arc(p,22,-PI,-PI*.65,9,Color("267877"),5)
	draw_arc(p,22,-PI*.35,0,9,RUST,5)
	draw_line(p,p+Vector2(-19 if ready else 19,-10),INK,4)
	draw_circle(p,5,INK)
	draw_rect(Rect2(p+Vector2(-11,12),Vector2(22,7)),Color("267877") if ready else RUST)

func _wheel(p: Vector2,ready: bool) -> void:
	draw_circle(p,68,INK)
	draw_arc(p,61,0,TAU,32,IRON,8)
	draw_arc(p,51,0,TAU,32,COPPER,10)
	for i in 8:
		var end:=p+Vector2.from_angle(i*TAU/8+(.3 if ready else 0.0))*52
		draw_line(p,end,COPPER,7)
		draw_circle(end,4,LIGHT)
	draw_circle(p,17,INK)
	draw_circle(p,11,FLOW if ready else RUST)

func _shaft() -> void:
	if shaft==Vector2.ZERO: return
	var p:=shaft+Vector2(0,-54)
	draw_rect(Rect2(p-Vector2(68,58),Vector2(136,116)),IRON)
	draw_rect(Rect2(p-Vector2(58,50),Vector2(116,100)),Color("245662") if WATER in state else INK)
	if LADDER in state:
		for x in [-26,26]: draw_line(p+Vector2(x,-44),p+Vector2(x,35),COPPER,7)
		for y in [-39,-19,1,21]: draw_line(p+Vector2(-26,y),p+Vector2(26,y),LIGHT,6)
	elif WATER in state:
		for i in 5:
			var a:=p+Vector2(-45+i%3*17,-32+i*16)
			draw_line(a,a+Vector2(54,0),FLOW,3)
	else:
		for i in [-1,1]: draw_line(p+Vector2(-56,45*i),p+Vector2(56,-45*i),COPPER,12)

func _table(p: Vector2) -> void:
	draw_rect(Rect2(p-Vector2(83,52),Vector2(166,72)),INK)
	for i in 3: draw_rect(Rect2(p+Vector2(-78,-48+i*22),Vector2(156,20)),Color("724b38"))
	for i in [-1,1]:
		var a:=p+Vector2(36*i-21,-42)
		draw_rect(Rect2(a,Vector2(42,46)),LIGHT)
		for j in 4: draw_line(a+Vector2(6,10+7*j),a+Vector2(32,10+7*j),IRON,2)

func _yard() -> void:
	var tap: Vector2=sites["demo.restored_water"]
	var stove: Vector2=sites["demo.restored_cook"]
	var box: Vector2=sites[CACHE]
	_pipe(tap+Vector2(-245,0),tap,WATER in state)
	draw_rect(Rect2(tap-Vector2(54,42),Vector2(108,84)),IRON)
	draw_rect(Rect2(tap-Vector2(44,32),Vector2(88,63)),Color("307381") if WATER in state else INK)
	if WATER in state:
		for i in 3: draw_arc(tap,13+i*7,.2,2.8,12,FLOW,2)
	else:
		draw_circle(stove,46,INK)
		for i in 9: draw_circle(stove+Vector2.from_angle(i*TAU/9)*40,10,IRON)
	if LADDER in state:
		draw_rect(Rect2(box-Vector2(62,36),Vector2(124,72)),INK)
		for i in [-1,1]: draw_rect(Rect2(box+Vector2(i*44-6,-35),Vector2(12,70)),COPPER)
		if CACHE not in state: draw_rect(Rect2(box-Vector2(38,26),Vector2(76,52)),Color("826045"))
	_shaft()

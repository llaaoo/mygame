extends Node2D
## Static landmarks follow the same facts as the spout, shelter and lower passage.
const CLEAN:="demo.bell.cleanser"
const BEDS:="demo.bell.bunks"
const CORE:="demo.bell.core"
const DARK:=Color("14191e")
const STONE:=Color("535958")
const OAK:=Color("7f5841")
const METAL:=Color("cca25d")
const LINEN:=Color("dfcfac")
var progress: ExplorationProgress
var sites: Dictionary={}
var basin: Vector2
var state: Array
var core: SpellWorldObject

func mount(game: GrayriverGame) -> void:
	name="SanctuaryScenery"
	z_index=-34
	progress=game.progress
	for item in game.current_data.interaction_points():
		if "id" in item: sites[item.id]=item.pos
	for patch in game.current_data.surface_patches:
		if patch.disabled_by_claim==CLEAN: basin=patch.pos
	for child in game.region_root.get_children():
		if child is SpellWorldObject and child.spec.id==CORE: core=child
	game.region_root.add_child(self)
	game.progress_service.changed.connect(_sync)
	game.player.field_work.work_committed.connect(_after_work)
	_sync()

func _after_work(_method: FieldWorkMethod) -> void:
	_sync()

func _sync() -> void:
	var next: Array=[progress.claims.has(CLEAN),progress.claims.has(BEDS),progress.claims.has(CORE),progress.claims.has("demo.bell.litter"),progress.claims.has("demo.bell.seal")]
	if next!=state:
		state=next
		queue_redraw()

func _draw() -> void:
	if is_instance_valid(core):
		_belfry(core.position,state[2])
		for bell in core.spec.chimes:
			draw_dashed_line(bell.pos,core.position,Color("977c503f"),3,12)
		if sites.has("demo.bell.receipt"): _tablet(sites["demo.bell.receipt"]+Vector2(0,-84))
	elif sites.has(CLEAN):
		_filter(sites[CLEAN],state[0])
		if sites.has(BEDS): _beds(sites[BEDS],state[1])
		if sites.has("demo.bell.litter"): _litter(sites["demo.bell.litter"],state[3])
		if sites.has("demo.bell.names"): _tablet(sites["demo.bell.names"]+Vector2(0,-81))
		if sites.has("demo.bell.seal"): _door(sites["demo.bell.seal"],state[4])
		if sites.has("demo.bell.spout"): _channel(sites["demo.bell.spout"],state[0])

func _channel(tap: Vector2,clean: bool) -> void:
	# Keep the middle transparent so every active surface can still be read.
	var hue:=Color("88ccce") if clean else Color("a4ad61")
	for y in [-173,173]:
		for x in range(-168,168,48):
			var corner:=basin+Vector2(x,y-10)
			draw_rect(Rect2(corner,Vector2(45,19)),STONE)
			draw_line(corner+Vector2(4,5),corner+Vector2(40,5),hue,3)
	for x in [-163,163]:
		draw_rect(Rect2(basin+Vector2(x-7,-166),Vector2(14,332)),Color("40453f"))
	draw_rect(Rect2(tap+Vector2(-63,-52),Vector2(126,94)),STONE)
	draw_rect(Rect2(tap+Vector2(-55,-44),Vector2(110,78)),hue.darkened(.4))
	for y in [-33,22]: draw_line(tap+Vector2(-45,y),tap+Vector2(45,y),hue,2)
	for sign_x in [-1,1]:
		_lantern(basin+Vector2(159*sign_x,-178),clean)
	if clean:
		for x in [-162,162]:
			for y in range(-125,135,50):
				draw_circle(basin+Vector2(x,y),4,hue)

func _filter(p: Vector2,clean: bool) -> void:
	var hue:=Color("90cacc") if clean else Color("a2a35e")
	for x in [-91,91]:
		var at:=p+Vector2(x,0)
		draw_rect(Rect2(at+Vector2(-9,-132),Vector2(18,150)),OAK)
		_lantern(at+Vector2(0,-126),clean)
	draw_rect(Rect2(p+Vector2(-104,-127),Vector2(208,13)),OAK)
	for x in range(-60,61,30):
		draw_line(p+Vector2(x,-113),p+Vector2(x+5,-77),LINEN if clean else hue.darkened(.45),24)
		if not clean: draw_circle(p+Vector2(x+3,-72),6,hue)
	draw_rect(Rect2(p+Vector2(-82,-19),Vector2(164,42)),STONE)
	draw_rect(Rect2(p+Vector2(-77,-14),Vector2(154,23)),hue.darkened(.4))

func _beds(p: Vector2,repaired: bool) -> void:
	for side in [-1,1]:
		var bed:=p+Vector2(side*82,0)
		draw_rect(Rect2(bed+Vector2(-49,-80),Vector2(98,164)),DARK)
		for i in 8:
			draw_rect(Rect2(bed+Vector2(-44,i*19-75),Vector2(88,16)),OAK)
		draw_rect(Rect2(bed+Vector2(-32,-68),Vector2(64,31)),LINEN)
		draw_rect(Rect2(bed+Vector2(-35,-28),Vector2(70,95 if repaired else 45)),Color("647f7b") if repaired else Color("805b49"))
		for y in [-23,-14]:
			draw_line(bed+Vector2(-34,y),bed+Vector2(34,y),LINEN,3)
		_tag(bed+Vector2(0,-111),"7" if side==-1 else "11")
	_lantern(p+Vector2(0,-109),repaired)

func _litter(p: Vector2,taken: bool) -> void:
	for y in [-29,29]:
		draw_line(p+Vector2(-94,y),p+Vector2(92,y),OAK,8)
	for x in [-65,-42,-19,28,51]:
		draw_rect(Rect2(p+Vector2(x,-32),Vector2(20,64)),Color("917b5c"))
	if not taken: _tag(p+Vector2(-52,-8),"7")

func _tag(p: Vector2,number: String) -> void:
	draw_rect(Rect2(p+Vector2(-18,-17),Vector2(36,34)),METAL)
	draw_rect(Rect2(p+Vector2(-15,-14),Vector2(30,28)),DARK)
	draw_string(ThemeDB.fallback_font,p+Vector2(-14,6),number,HORIZONTAL_ALIGNMENT_CENTER,28,18,LINEN)

func _tablet(p: Vector2) -> void:
	draw_rect(Rect2(p+Vector2(-79,-50),Vector2(158,90)),DARK)
	draw_rect(Rect2(p+Vector2(-72,-44),Vector2(144,78)),STONE)
	for i in [-1,1]:
		draw_line(p+Vector2(i*30,-42),p+Vector2(i*30,-11),OAK,5)
		_tag(p+Vector2(i*30,2),"7" if i==-1 else "11")

func _door(p: Vector2,open: bool) -> void:
	draw_rect(Rect2(p+Vector2(-76,-139),Vector2(152,148)),STONE)
	draw_rect(Rect2(p+Vector2(-57,-123),Vector2(114,132)),DARK)
	if open:
		for i in 6: draw_rect(Rect2(p+Vector2(-52,-93+i*18),Vector2(104,6)),STONE)
	else:
		for x in [-44,-22,0,22,44]: draw_line(p+Vector2(x,-123),p+Vector2(x,6),OAK,15)
		draw_line(p+Vector2(-54,-91),p+Vector2(55,-64),METAL,11)

func _lantern(p: Vector2,lit: bool) -> void:
	draw_rect(Rect2(p-Vector2(13,20),Vector2(26,40)),DARK)
	draw_rect(Rect2(p-Vector2(9,15),Vector2(18,30)),METAL if lit else STONE)
	if lit:
		draw_circle(p,37,Color(1,.65,.27,.14))
		draw_line(p-Vector2(0,9),p+Vector2(0,9),Color("fff2b4"),6)

func _belfry(p: Vector2,lit: bool) -> void:
	var brass:=METAL if lit else Color("759089")
	for x in [-106,106]:
		draw_rect(Rect2(p+Vector2(x-11,-216),Vector2(22,224)),OAK)
		_lantern(p+Vector2(x,-156),lit)
	draw_rect(Rect2(p+Vector2(-129,-221),Vector2(258,23)),OAK)
	draw_line(p+Vector2(0,-202),p+Vector2(0,-46),brass,13)
	draw_circle(p+Vector2(0,-60),17,METAL)
	draw_colored_polygon(PackedVector2Array([p+Vector2(-82,-84),p+Vector2(-60,-104),p+Vector2(-46,-170),p+Vector2(0,-190),p+Vector2(46,-170),p+Vector2(60,-104),p+Vector2(82,-84)]),brass.darkened(.22))
	draw_rect(Rect2(p+Vector2(-84,-88),Vector2(168,11)),brass)
	for i in core.spec.chimes.size():
		var note: Dictionary=PuzzleChime.TONES[core.spec.routes[0].steps[i]]
		var at:=p+Vector2((i-1)*35,-130)
		draw_circle(at,17,DARK)
		for mark in note.marks:
			var x:=float(mark*8-(note.marks-1)*4)
			draw_line(at+Vector2(x,-8),at+Vector2(x,8),note.color,4)

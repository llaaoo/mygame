extends Node2D
## The rails show the way back in smoke. The vertical pipe joins the blue
## watch post and the furnace throat, even with motion and audio turned off.
const Prison:=preload("res://gameplay/frontier/prison_reckoning.gd")
const DARK:=Color("191b22")
const IRON:=Color("585855")
const COPPER:=Color("b38459")
const CLOTH:=Color("5586a9")
var progress: ExplorationProgress
var post: Vector2
var furnace: Vector2

func mount(game: GrayriverGame) -> void:
	name="PrisonScenery"
	z_index=-34
	progress=game.progress
	for spec in game.current_data.encounters:
		if spec.boss: furnace=spec.pos
		if "river.enemy."+spec.persistent_id==Prison.VETERAN: post=spec.pos
	game.region_root.add_child(self)
	game.progress_service.changed.connect(queue_redraw)

func _draw() -> void:
	var cold:=progress.claims.has(Prison.LORD)
	var vent:=progress.claims.has(Prison.DAMPER)
	var cooled: bool=progress.choices.get("waterworks_choice","")=="cooling"
	var rim:=Color("73b7ba") if cooled else COPPER
	var heat:=IRON if cold else Color("a65737") if vent else Color("ffad52")
	var turn:=Vector2(post.x,0)
	for x in range(-1180,int(furnace.x)-150,58):
		draw_rect(Rect2(x,-48,12,96),Color("473930"))
	for y in [-33,33]:
		draw_line(Vector2(-1200,y),furnace+Vector2(-140,y),DARK,11)
		draw_line(Vector2(-1200,y),furnace+Vector2(-140,y),COPPER,4)
	for signum in [-1,1]:
		for y in [280,520,760]:
			var p:=Vector2(-735,signum*y)
			draw_rect(Rect2(p,Vector2(146,76)),DARK)
			for x in range(6,146,19): draw_line(p+Vector2(x,0),p+Vector2(x,76),IRON,7)
			for h in [8,68]: draw_line(p+Vector2(0,h),p+Vector2(146,h),COPPER,3)
	var pipe:=PackedVector2Array([post+Vector2(76,0),turn+Vector2(76,104),furnace+Vector2(0,104)])
	draw_polyline(pipe,DARK,29)
	draw_polyline(pipe,IRON,20)
	draw_polyline(pipe,IRON if vent else heat,5)
	for y in range(-380,100,56): draw_rect(Rect2(turn+Vector2(60,y),Vector2(32,6)),COPPER)
	for y in [0,-140,-280,-435]:
		var pole:=turn+Vector2(-54,y)
		draw_line(pole,pole+Vector2.UP*84,DARK,9)
		draw_line(pole,pole+Vector2.UP*84,COPPER,3)
		draw_colored_polygon(PackedVector2Array([pole+Vector2(1,-84),pole+Vector2(42,-77),pole+Vector2(28,-58),pole+Vector2(42,-41),pole+Vector2(1,-46)]),CLOTH)
		draw_line(pole+Vector2(10,-80),pole+Vector2(10,-47),Color("ebce93"),5)
	var hub:=post+Vector2(76,0)
	draw_circle(hub,41,DARK)
	draw_arc(hub,31,0,TAU,24,COPPER,7)
	var arm:=Vector2.DOWN if vent else Vector2.LEFT
	draw_line(hub-arm*29,hub+arm*44,IRON,11)
	draw_circle(hub+arm*44,10,heat)
	for r in [161,132,105,78]:
		draw_circle(furnace,r,DARK)
		draw_arc(furnace,r,0,TAU,48,rim if r>110 else heat,8)
	for i in 16:
		var axis:=Vector2.from_angle(i*TAU/16.0)
		draw_line(furnace+axis*87,furnace+axis*155,IRON,11)
		draw_circle(furnace+axis*145,4,rim)
	draw_circle(furnace,69,heat)
	for x in range(-52,60,17):
		var h:=sqrt(69*69-x*x)
		draw_line(furnace+Vector2(x,-h),furnace+Vector2(x,h),DARK,10)

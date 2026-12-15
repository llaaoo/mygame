extends ExplorationInteractable
## World input and feedback only. The mounted puzzle owns the transient sequence.
var game: CampaignGame
var site: SpellWorldObject
var tone: PuzzleChime
var flash:=0.0
var accepted:=false

func mount(owner_game: CampaignGame,puzzle: SpellWorldObject,chime: PuzzleChime) -> void:
	game=owner_game
	site=puzzle
	tone=chime
	kind="mechanism"
	world_art=true
	position=tone.pos
	title="敲钟 · "+str(PuzzleChime.TONES[tone.element].title)
	callback=ring
	site.solved.connect(_silence)
	game.region_root.add_child(self)
	if site.completed: _silence(site.spec)

func _silence(_spec: SpellPuzzleData) -> void:
	remove_from_group("interactable")
	set_title("小钟 · 已和鸣")
	queue_redraw()

func ring() -> void:
	if not is_inside_tree() or game.region_root!=get_parent() or not is_instance_valid(site) or site.completed: return
	var actor:=game.player
	if actor.ui_blocked or actor.health_component.is_dead or actor.field_work.is_busy() or actor.input_controller.interaction_target(true)!=self: return
	var reason:=game.field_sites.reason(site)
	if not reason.is_empty():
		game.ui.notify(reason)
		return
	var note: Dictionary=PuzzleChime.TONES[tone.element]
	accepted=site.strike(tone,actor)
	flash=.85
	queue_redraw()
	game.presentation.emit_cue(note.cue,global_position)
	if not site.completed:
		var result:="余响 %d / %d"%[site.struck_count(),site.spec.chimes.size()] if accepted else "余响散了，按铭文从头敲"
		game.ui.notify(str(note.title)+"　"+result)

func _process(delta: float) -> void:
	super._process(delta)
	if flash>0:
		flash=maxf(0,flash-delta)
		queue_redraw()

func _draw() -> void:
	var note: Dictionary=PuzzleChime.TONES[tone.element]
	var hue: Color=note.color
	var ink:=Color("191e22")
	var brass:=Color("bf965b")
	var center:=Vector2(0,-51)
	draw_ellipse_shadow()
	for x in [-38,38]:
		draw_rect(Rect2(x-5,-104,10,113),Color("77553d"))
		draw_rect(Rect2(x-9,-8,18,18),Color("626361"))
	draw_rect(Rect2(-52,-109,104,12),brass)
	draw_line(Vector2(0,-98),center,brass,5)
	var shift:=sin(flash*22)*flash*6*PresentationPreferences.motion_scale()
	draw_circle(center+Vector2(shift,27),8,brass)
	var p:=center+Vector2(shift,-9)
	draw_colored_polygon(PackedVector2Array([p+Vector2(-31,28),p+Vector2(-21,18),p+Vector2(-17,-15),p+Vector2(0,-25),p+Vector2(17,-15),p+Vector2(21,18),p+Vector2(31,28)]),brass.darkened(.25))
	draw_rect(Rect2(p+Vector2(-31,24),Vector2(62,7)),brass)
	draw_rect(Rect2(p+Vector2(-16,-9),Vector2(32,25)),ink)
	for i in note.marks:
		var x:=float(i*10-(note.marks-1)*5)
		draw_line(p+Vector2(x,-6),p+Vector2(x,12),hue,4)
	if site.completed: draw_circle(Vector2.ZERO,8,hue)
	if _near: draw_arc(Vector2.ZERO,29,0,TAU,32,GameUIStyle.GOLD,2)
	if flash>0:
		var color:=hue if accepted else Color("db7759")
		for i in note.marks:
			draw_arc(center,47+i*9+(.85-flash)*46*PresentationPreferences.motion_scale(),0,TAU,48,Color(color,minf(1,flash*3)),2)

func draw_ellipse_shadow() -> void:
	draw_set_transform(Vector2.ZERO,0,Vector2(1,.33))
	draw_circle(Vector2.ZERO,59,Color("0c101688"))
	draw_set_transform(Vector2.ZERO)

extends SceneTree
## Controlled adversarial cases. The separate input test walks the route with AI.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const Chime:=preload("res://gameplay/exploration/chime_interaction.gd")
const HALL:="river_bell"
const ROOM:="river_bell_depths"
const CORE:="demo.bell.core"
var fixture:=Fixture.new(self)
var failures: Array[String]=[]
var game: GrayriverGame

func _init() -> void: call_deferred("run")
func check(ok: bool,message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func site(id: String) -> SpellWorldObject:
	for node in game.region_root.get_children():
		if node is SpellWorldObject and node.spec.id==id: return node
	return null

func bell(element: String) -> Chime:
	for node in game.region_root.get_children():
		if node is Chime and node.tone.element==element: return node
	return null

func hit(target: SpellWorldObject,tags: Array) -> void:
	for tag in tags: CombatExecutor.report_hit(game.player,target,0,target.position,null,[tag])

func run() -> void:
	var source:=GrayriverDefinition.data()
	var raw: Dictionary=source.regions.filter(func(r):return r.id==ROOM)[0].puzzles[0]
	var points: Array=raw.chimes
	var old:=points.duplicate(true)
	for change in [{"element":"ice"},{"pos":[-400,0]},{"pos":[9999,0]},{"pos":["bad"]}]:
		points[0].merge(change,true)
		check(GrayriverValidator.validate(source).any(func(e):return ".chimes" in e),"Invalid bell accepted: "+str(change))
		points[0]=old[0].duplicate(true)
	raw.routes[0].steps=["ice","ice","impact"]
	check(GrayriverValidator.validate(source).any(func(e):return ".chimes" in e),"Unplayable inscription accepted")
	game=await fixture.boot(true,true)
	await fixture.travel(HALL)
	var surfaces:=SurfaceManager.instance
	var origin:=SurfaceManager.cell_at(Vector2(96,32))
	check(surfaces.get_surface(origin).state=="poisoned","Missing seep")
	surfaces.force_set_surface(origin+Vector2i.UP,"poisoned",20,"player")
	surfaces.force_set_surface(origin+Vector2i.DOWN,"burning",20,"fire")
	var cleanser:=site("demo.bell.cleanser")
	hit(cleanser,["fire"])
	check(not cleanser.completed and surfaces.get_surface(origin).state=="poisoned","Wrong order drained seep")
	hit(cleanser,["water","fire"])
	check(cleanser.completed and surfaces.get_surface(origin).state=="wet","Repair did not flush actual poison cells")
	check(surfaces.get_surface(origin+Vector2i.UP).state=="poisoned" and surfaces.get_surface(origin+Vector2i.DOWN).state=="burning","Flush erased other sources")
	var names:=game.catalog.fact("demo.bell.names").definition as ExplorationDiscoveryData
	check(not game.progress_service.discover(names),"Guarded names already accessible")
	var guard:=game.session.actor_for_id("river.enemy.river_bell.4") as Enemy
	guard.take_damage(1000)
	check(game.progress_service.discover(names) and not game.progress_service.discover(names),"Names did not pay exactly once")
	await fixture.travel(ROOM)
	var high:=bell("ice")
	var core:=site(CORE)
	game.player.position=high.position
	high.ring()
	check(core.struck_count()==0 and "回执" in game.ui.message.text,"Tuning ignored missing receipt")
	check(game.progress_service.discover(game.catalog.fact("demo.bell.receipt").definition),"Could not recover receipt")
	check(not game.progress_service.solve_puzzle(core.spec,PuzzleChime.METHOD) and not core.finish(PuzzleChime.METHOD),"Method id bypassed the sequence")
	bell("fire").ring()
	check(core.struck_count()==0,"Remote strike accepted")
	var camera:=game.player.get_node("Camera2D") as Camera2D
	var dropped:=game.presentation.dropped
	high.ring()
	check(game.presentation.dropped==dropped+1 and high.accepted,"Off-screen audio culling changed the puzzle")
	high.ring()
	check(core.struck_count()==0,"Wrong note failed to reset")
	for tag in ["ice","fire","ice","ice","impact"]:
		var chime:=bell(tag)
		game.player.position=chime.position
		camera.reset_smoothing()
		camera.force_update_scroll()
		check(camera.get_screen_center_position().distance_to(chime.position)<900,"Camera did not follow staged player")
		var count:=game.presentation.audio.played
		chime.ring()
		check(game.presentation.audio.played==count+1,"No audible response for "+tag)
		check(not game.presentation.audio._voices.is_empty() and game.presentation.audio._voices.back().stream==game.presentation.catalog.cue(PuzzleChime.TONES[tag].cue).sound,"Wrong pitch stream")
	for tag in ["ice","fire"]:
		var chime:=bell(tag)
		game.player.position=chime.position
		chime.ring()
	check(core.struck_count()==2,"Sequence did not advance")
	game._save_progress()
	await fixture.close()
	game=await fixture.boot(true,true)
	core=site(CORE)
	check(core.struck_count()==0 and not core.completed,"Transient chord survived reload")
	var store:=game.session.inventory
	high=bell("ice")
	game.player.position=high.position
	high.ring()
	hit(core,["fire","impact"])
	check(not core.completed,"One chime counted as a spell hit")
	hit(core,["ice","fire","impact"])
	check(core.completed and not high.is_in_group("interactable") and store.count("player","ward_powder")==1,"Spell tuning did not silence the chimes")
	var before:=store.snapshot()
	high.ring()
	check(not core.finish("core_work") and before==store.snapshot(),"Completion replay charged or rewarded")
	await fixture.close()
	if failures.is_empty(): print("PASS sanctuary: preflight, selective cleanup, guarded names, sound cues, reset and separate spell route")
	quit(0 if failures.is_empty() else 1)

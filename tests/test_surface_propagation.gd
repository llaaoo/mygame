extends SceneTree
## Exercise the live reaction catalog, queue and physics world with a manually stepped clock.
const Fixture := preload("res://tests/support/mvp_fixture.gd")
const ORIGIN := Vector2i(500,500)
var simulation: SimulationRuntime
var surfaces: SurfaceManager
var propagation: PropagationScheduler
var dry_fires: Array[Vector2i] = []
var failures: Array[String] = []

func _init() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func _observe(rule_id: String, cell: Vector2i, _source: String) -> void:
	if rule_id=="dry_fire": dry_fires.append(cell)

func _reset() -> void:
	simulation.clear_region()
	dry_fires.clear()

func _drain() -> void:
	for i in range(50):
		if propagation.pending_count()==0: return
		simulation.tick(.1)
	_check(propagation.pending_count()==0,"Surface propagation did not settle")

func _state(cell: Vector2i) -> String:
	return str(simulation.surface_at(cell).state)

func _ignite(cell: Vector2i) -> void:
	surfaces.force_set_surface(cell,"oiled",12,"test oil")
	_check(surfaces.apply_tags(cell,["fire"],"test ignition"),"Oil failed to ignite at "+str(cell))

func _warning_window() -> void:
	_reset()
	var east:=ORIGIN+Vector2i.RIGHT
	var west:=ORIGIN+Vector2i.LEFT
	surfaces.force_set_surface(east,"oiled",12)
	_ignite(ORIGIN)
	_check(simulation.pending_ignitions().size()==4 and dry_fires.is_empty(),"Preview committed a fire or missed a neighbor")
	simulation.tick(.4)
	simulation.is_paused=true
	simulation.tick(2.0)
	simulation.is_paused=false
	_check(_state(east)=="oiled" and dry_fires.is_empty(),"Fire jumped before half a simulation second")
	surfaces.force_set_surface(west,"wet",12)
	_check(west not in simulation.pending_ignitions(),"Wet ground still promised ignition")
	simulation.tick(.1)
	_check(_state(east)=="burning" and _state(west)=="steam" and dry_fires.size()==2,"Fire did not recheck the target medium")
	_check(_state(east+Vector2i.RIGHT)=="dry" and east+Vector2i.RIGHT in simulation.pending_ignitions(),"Second generation did not get its own warning")
	surfaces.apply_tags(east,["water"],"spray")
	_check(simulation.pending_ignitions().is_empty(),"A quenched source left a false warning")
	_drain()
	_check(_state(east+Vector2i.RIGHT)=="dry","Quenching during the warning did not stop the next wave")
	_reset()
	surfaces.force_set_surface(east,"wet",.5)
	surfaces.force_set_surface(west,"frozen",.25)
	_ignite(ORIGIN)
	_check(east in simulation.pending_ignitions() and west not in simulation.pending_ignitions(),"Preview ignored natural drying or thawing before ignition")
	simulation.tick(.5)
	_check(_state(east)=="burning" and _state(west)=="steam","Forecast did not match water expiry and ice thaw")
	_reset()
	simulation.tick(.31)
	surfaces.force_set_surface(east,"wet",.55)
	_ignite(ORIGIN)
	simulation.tick(.8)
	_check(_state(east)=="steam","Large advance dried a wet target before an earlier off-phase ignition")

func _depth_limit() -> void:
	_reset()
	for i in range(1,7):
		surfaces.force_set_surface(ORIGIN+Vector2i.RIGHT*i,"oiled",12,"oil trail")
	_ignite(ORIGIN)
	_drain()
	for i in range(5):
		_check(_state(ORIGIN+Vector2i.RIGHT*i)=="burning","Fire failed to reach generation %d"%i)
	for i in [5,6]:
		_check(_state(ORIGIN+Vector2i.RIGHT*i)=="oiled","Fire escaped the four-generation limit")
	_check(_state(ORIGIN+Vector2i.UP)=="burning" and dry_fires.has(ORIGIN+Vector2i.UP),"Oil did not ignite the adjacent dry ground")
	_check(_state(ORIGIN+Vector2i.UP*2)=="dry","Bare ground continued propagating without oil")

func _quench_and_relight() -> void:
	_reset()
	_ignite(ORIGIN)
	_check(surfaces.apply_tags(ORIGIN,["water"],"quench"),"Water did not quench the source")
	_drain()
	_check(_state(ORIGIN)=="dry" and dry_fires.is_empty(),"A quenched source ignited its neighbors")

	_reset()
	_ignite(ORIGIN)
	surfaces.apply_tags(ORIGIN,["water"],"quench")
	# Two independent oil fires occupy a complete tick even if stale jobs are discarded early.
	_ignite(ORIGIN+Vector2i(10,0))
	_ignite(ORIGIN+Vector2i(20,0))
	_ignite(ORIGIN)
	simulation.tick(.5)
	for direction in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		_check(_state(ORIGIN+direction)=="dry","Earlier ignition spread using the replacement fire")
	_drain()
	_check(_state(ORIGIN+Vector2i.RIGHT)=="burning" and dry_fires.size()==12,"Fresh oil fire lost its own propagation after a quench")

func _surface_capacity() -> void:
	_reset()
	surfaces.force_set_surface(ORIGIN,"oiled",12)
	for i in range(255):
		surfaces.force_set_surface(ORIGIN+Vector2i(10+i,0),"wet",12)
	_check(simulation.surface_cells().size()==256,"Surface capacity fixture is incomplete")
	var neighbor:=ORIGIN+Vector2i.RIGHT
	_check(not surfaces.apply_tags(neighbor,["fire"],"direct spark"),"Rejected new cell reported a successful reaction at capacity")
	_check(surfaces.apply_tags(ORIGIN,["fire"],"oil at capacity"),"Existing oil could not react at capacity")
	_check(simulation.pending_ignitions().is_empty(),"Unallocatable ground was marked as flammable")
	_drain()
	_check(_state(ORIGIN)=="burning" and _state(neighbor)=="dry" and dry_fires.is_empty(),"Direct or propagated fire reported a dry-ground discovery without a real surface")
	_check(simulation.surface_cells().size()==256,"An unrelated cell was evicted at capacity")
	_reset()
	for i in range(254):
		surfaces.force_set_surface(ORIGIN+Vector2i(10+i,0),"wet",12)
	_ignite(ORIGIN)
	var risk:=simulation.pending_ignitions()
	_drain()
	_check(risk.size()==1 and risk==dry_fires,"A single free cell advertised several future fires")

func _queue_budget() -> void:
	_reset()
	for i in range(18):
		_ignite(ORIGIN+Vector2i(5*i,0))
	_check(propagation.pending_count()==64,"Disjoint oil fires failed to fill or exceeded the 64-job queue")
	simulation.tick(.5)
	_check(propagation.pending_count()==56 and dry_fires.size()==8,"A tick did not process exactly eight pending dry-ground jobs")
	_reset()
	_check(propagation.pending_count()==0 and simulation.surface_cells().is_empty(),"Region clear retained pending reactions or terrain")
	# Reuse the same coordinates with live fire in the new region, without an ignition.
	for i in range(18):
		surfaces.force_set_surface(ORIGIN+Vector2i(5*i,0),"burning",12)
	simulation.tick(.5)
	_check(dry_fires.is_empty() and simulation.surface_cells().size()==18,"An old job reached replacement terrain after region clear")

func _wall_routes(game: MVPGame) -> void:
	_reset()
	var target:=ORIGIN+Vector2i.RIGHT
	var start:=Vector2(ORIGIN*64)+Vector2(32,32)
	var wall:=StaticBody2D.new()
	wall.collision_layer=1
	wall.collision_mask=0
	var shape:=RectangleShape2D.new()
	shape.size=Vector2(8,56)
	var collision:=CollisionShape2D.new()
	collision.shape=shape
	wall.add_child(collision)
	game.region_root.add_child(wall)
	wall.global_position=start+Vector2(32,0)
	await physics_frame
	var ray:=PhysicsRayQueryParameters2D.create(start,start+Vector2(64,0),1)
	var hit:=wall.get_world_2d().direct_space_state.intersect_ray(ray)
	_check(hit.get("collider")==wall,"Test wall is not between neighboring cell centers")
	for medium in ["oiled","wet"]:
		for detour in [false,true]:
			_reset()
			surfaces.force_set_surface(ORIGIN,medium,12)
			surfaces.force_set_surface(target,medium,12)
			if detour:
				surfaces.force_set_surface(ORIGIN+Vector2i.UP,medium,12)
				surfaces.force_set_surface(target+Vector2i.UP,medium,12)
			var tag: String="fire" if medium=="oiled" else "lightning"
			var result: String="burning" if medium=="oiled" else "electrified"
			_check(surfaces.apply_tags(ORIGIN,[tag],"wall route"),"Wall fixture did not react at the origin")
			_check(target not in simulation.pending_ignitions(),"Preview reached through a wall")
			_drain()
			_check(_state(ORIGIN)==result,"The wall suppressed the original "+tag+" reaction")
			_check(_state(target)==(result if detour else medium),tag+" crossed a solid edge or failed to follow a connected route around it")
	wall.queue_free()
	await physics_frame

func _run() -> void:
	var fixture:=Fixture.new(self)
	var game:MVPGame=await fixture.boot(false,true)
	simulation=GameRuntime.instance.get_simulation_runtime()
	surfaces=simulation.get_surface_manager()
	propagation=simulation.get_node("PropagationScheduler") as PropagationScheduler
	surfaces.reaction_occurred.connect(_observe)
	_warning_window()
	_depth_limit()
	_quench_and_relight()
	_surface_capacity()
	_queue_budget()
	await _wall_routes(game)
	surfaces.reaction_occurred.disconnect(_observe)
	_reset()
	await fixture.close()
	if failures.is_empty(): print("PASS surface propagation: depth, quench, replacement fire, capacity, queue, region cleanup and real wall detours")
	quit(0 if failures.is_empty() else 1)

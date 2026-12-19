class_name PropagationScheduler
extends Node
## PropagationScheduler — 按到期顺序处理，同一时刻的传播按入队顺序执行。
##
## 防火墙 (CONTRACT 9):
##   MAX_PROPAGATION_DEPTH = 4
##   MAX_JOBS_PER_TICK = 8
##   MAX_QUEUE_SIZE = 64
##   PROPAGATION_DECAY = 0.5

const MAX_PROPAGATION_DEPTH := 4
const SOURCE_PREFIX := "propagation_from_"
const MAX_JOBS_PER_TICK := 8
const MAX_QUEUE_SIZE := 64
const PROPAGATION_DECAY := 0.5


class PropagationJob:
	var source_cell: Vector2i
	var source_revision: int
	var target_cell: Vector2i
	var damage: float
	var depth: int
	var tags: Array[String]
	var due: float

	func _init(src: Vector2i, revision: int, tgt: Vector2i, dmg: float, dep: int, t: Array[String]) -> void:
		source_cell = src
		source_revision = revision
		target_cell = tgt
		damage = dmg
		depth = dep
		tags = t.duplicate()


var _jobs: Array[PropagationJob] = []
var _time := 0.0
var _surface_scheduler: SurfaceScheduler = null
var _surface_manager: SurfaceManager = null


func clear() -> void:
	_jobs.clear()
	_time = 0.0


func setup(surface_sched: SurfaceScheduler, surf_mgr: SurfaceManager) -> void:
	_surface_scheduler = surface_sched
	_surface_manager = surf_mgr


func enqueue(source: Vector2i, target: Vector2i, damage: float, depth: int, tags: Array[String], delay := 0.0) -> void:
	if depth < 1 or depth > MAX_PROPAGATION_DEPTH or not _surface_scheduler:
		return
	if _jobs.size() >= MAX_QUEUE_SIZE:
		return

	var revision := _surface_scheduler.revision(source)
	if revision < 0: return
	var job := PropagationJob.new(source, revision, target, damage, depth, tags)
	job.due = _time + maxf(0, delay)
	# Stable due order keeps equal-time waves fair even with a full queue.
	var index := _jobs.size()
	while index > 0 and _jobs[index - 1].due > job.due:
		index -= 1
	_jobs.insert(index, job)


func time_until_next() -> float:
	if _jobs.is_empty(): return INF
	return maxf(0, _jobs.front().due - _time)


func tick(delta: float) -> void:
	_time += delta
	var processed := 0

	while _jobs.size() > 0 and processed < MAX_JOBS_PER_TICK:
		if _jobs.front().due > _time + 0.000001: break
		var job: PropagationJob = _jobs.pop_front()
		_execute_job(job)
		processed += 1


func _execute_job(job: PropagationJob) -> void:
	# A quenched or replaced fire cannot lend its pending jobs to a later fire.
	if _surface_scheduler.revision(job.source_cell) != job.source_revision: return
	_surface_manager.apply_propagation(job)


func pending_ignitions() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var reserved := 0
	var slots := SurfaceScheduler.MAX_SURFACE_CELLS - _surface_scheduler.active_count()
	var checked_delay := -1.0
	for job in _jobs:
		if job.target_cell in cells: continue
		if _surface_scheduler.revision(job.source_cell) != job.source_revision: continue
		var delay := maxf(0, job.due - _time)
		if _surface_scheduler.state_after(job.source_cell, delay) != _surface_scheduler.state_at(job.source_cell): continue
		var state := _surface_scheduler.state_after(job.target_cell, delay)
		if not _surface_manager.would_ignite(job, state): continue
		if state == "dry":
			if reserved >= slots and checked_delay != delay:
				slots = _surface_scheduler.available_cells_after(delay)
				checked_delay = delay
			if reserved >= slots: continue
			reserved += 1
		cells.append(job.target_cell)
	return cells


func _to_string() -> String:
	return "PropagationScheduler(jobs=%d)" % _jobs.size()

func pending_count() -> int:
	return _jobs.size()

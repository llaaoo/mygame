class_name ProductionService
extends RefCounted
## Scheduled intent; no second inventory or prepaid material balance.
var store: InventoryService
var catalog: ProductionCatalog
var seconds_per_hour := 60.0
var _jobs: Dictionary={}
var producer_reason: Callable
func availability(actor_id: String) -> String:
	return str(producer_reason.call(actor_id)) if producer_reason.is_valid() else ""
func cancel_actor(actor_id: String,reason := "producer_dead",publish := true) -> void:
	for id in _jobs.keys():
		if catalog.definition(id).actor_id!=actor_id: continue
		_jobs.erase(id)
		if publish: _publish("production_cancelled",actor_id,{"id":id,"reason":reason})
func configure(items: InventoryService,definitions: ProductionCatalog,hour_seconds: float) -> void:
	store=items; catalog=definitions; seconds_per_hour=hour_seconds
func start(id: String,batches := 1) -> OperationResult:
	var definition:=catalog.definition(id)
	if not definition or not definition.valid() or not store.has_container(definition.actor_id+".pack") or batches<1 or batches>20: return OperationResult.reject("invalid_order")
	var refused:=availability(definition.actor_id)
	if not refused.is_empty(): return OperationResult.reject(refused)
	if _jobs.has(id): return OperationResult.reject("already_scheduled")
	var ready:=store.preview_craft(definition.actor_id,definition.inputs(),definition.outputs())
	_jobs[id]={"due":store.clock_seconds+definition.work_hours*seconds_per_hour,"batches":batches,"blocked":not ready.accepted}
	_publish("production_scheduled",definition.actor_id,{"id":id,"batches":batches})
	return OperationResult.success()
func cancel(id: String) -> bool:
	if not _jobs.has(id): return false
	_jobs.erase(id); _publish("production_cancelled",catalog.definition(id).actor_id,{"id":id})
	return true
func status(id: String) -> Dictionary:
	var definition:=catalog.definition(id)
	if not definition: return {}
	var job: Dictionary=_jobs.get(id,{})
	var inputs:=definition.inputs()
	var missing: Dictionary={}
	var available: Dictionary={}
	for key in inputs:
		var amount:=store.clean_count(definition.actor_id,key)
		available[key]=amount
		if amount<inputs[key]: missing[key]=inputs[key]-amount
	var reason:=availability(definition.actor_id)
	if reason.is_empty():
		reason="materials" if not missing.is_empty() else store.preview_craft(definition.actor_id,inputs,definition.outputs()).reason
	var remaining:=maxf(0,float(job.get("due",store.clock_seconds))-store.clock_seconds)
	return {
		"scheduled":not job.is_empty(),"batches":int(job.get("batches",0)),
		"remaining":remaining,
		# Match advance() at exact deadlines and avoid displaying a spurious extra minute.
		"remaining_minutes":ceili(maxf(0,remaining-.000001)*60/seconds_per_hour),
		"blocked":bool(job.get("blocked",false)),"reason":reason,
		"available":available,"missing":missing,
		"stock":store.clean_count(definition.actor_id,definition.recipe.output_id)
	}

func _reconcile(id: String,at_time: float) -> void:
	var definition:=catalog.definition(id)
	var refused:=availability(definition.actor_id)
	if refused=="producer_dead": cancel_actor(definition.actor_id)
	if not refused.is_empty(): return
	var job: Dictionary=_jobs[id]
	var inputs:=definition.inputs()
	if not store.can_pay(definition.actor_id,inputs):
		if not job.blocked:
			job.blocked=true
			_publish("production_blocked",definition.actor_id,{"id":id,"reason":"materials"})
	elif job.blocked and store.preview_craft(definition.actor_id,inputs,definition.outputs()).accepted:
		job.blocked=false
		job.due=at_time+definition.work_hours*seconds_per_hour
		_publish("production_resumed",definition.actor_id,{"id":id})

func next_deadline() -> float:
	var due:=INF
	for id in _jobs:
		var job: Dictionary=_jobs[id]
		if not job.blocked:due=minf(due,float(job.due))
	return due

func advance() -> void:
	# A long rest must resolve competing orders in the same order as live time.
	# Do not let a later batch in the first submitted job claim stock first.
	for id in _jobs.keys():
		if _jobs.has(id): _reconcile(id,store.clock_seconds)
	while true:
		var next_id:=""
		for id in _jobs:
			var row: Dictionary=_jobs[id]
			if row.blocked or row.due>store.clock_seconds+.000001: continue
			if not availability(catalog.definition(id).actor_id).is_empty(): continue
			if next_id.is_empty() or row.due<_jobs[next_id].due or row.due==_jobs[next_id].due and id<next_id:
				next_id=id
		if next_id.is_empty(): return
		var definition:=catalog.definition(next_id)
		var job: Dictionary=_jobs[next_id]
		var due:=float(job.due)
		store.begin_batch()
		var result:=store.craft_batch(definition.actor_id,definition.inputs(),definition.outputs())
		if result.accepted:
			job.batches-=1
			job.due+=definition.work_hours*seconds_per_hour
			if job.batches==0: _jobs.erase(next_id)
		else:
			job.blocked=true
		store.end_batch()
		if result.accepted:
			_publish("production_completed",definition.actor_id,{"id":next_id,"remaining_batches":job.batches})
			for other in _jobs.keys():
				if _jobs.has(other) and catalog.definition(other).actor_id==definition.actor_id: _reconcile(other,due)
		else:
			_publish("production_blocked",definition.actor_id,{"id":next_id,"reason":result.reason})

func snapshot() -> Dictionary: return {"schema":1,"jobs":_jobs.duplicate(true)}
func restore(data: Dictionary) -> void:
	if valid_snapshot(data):
		_jobs=data.get("jobs",{}).duplicate(true)
		for id in _jobs.keys():
			if not _jobs.has(id): continue
			var actor_id:=catalog.definition(id).actor_id
			if availability(actor_id)=="producer_dead": cancel_actor(actor_id,"producer_dead",false)
static func valid_snapshot(data: Variant) -> bool:
	if not data is Dictionary: return false
	if data.is_empty(): return true
	if data.get("schema")!=1 or not data.get("jobs") is Dictionary or data.jobs.size()>128: return false
	for id in data.jobs:
		var row=data.jobs[id]
		if not id is String or not ProductionCatalog.default_catalog().definition(id) or not row is Dictionary or not row.get("batches") is int or row.batches<1 or row.batches>20 or not row.get("blocked") is bool: return false
		if typeof(row.get("due")) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(row.due)) or row.due<0 or row.due>1000000000: return false
	return true

func _publish(kind: String,actor: String,data: Dictionary) -> void:
	if store.facts: store.facts.publish(kind,actor,data)

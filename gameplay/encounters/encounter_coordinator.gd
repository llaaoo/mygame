class_name EncounterCoordinator
extends RefCounted
## Region-scoped weak roster. Alarm messages carry a past position, never a live target tracker.
var _roster: Array[WeakRef]=[]
func register(context: ActorContext,rules: EncounterTactics) -> EnemyAwareness:
	var awareness:=EnemyAwareness.new(context,rules,self);_roster.append(weakref(awareness));return awareness
func clear() -> void:_roster.clear()

func _partner(body: Enemy,other: EnemyAwareness,radius: float) -> Enemy:
	var ally:=other.actor() if other else null
	if not ally or ally==body or ally.health_component.is_dead or ally.story_truce:return null
	var group:=body.actor_context.encounter_group
	if group.is_empty() or ally.actor_context.encounter_group!=group:return null
	if ally.actor_context.relations.attitude(ally.actor_context.id,"player")!="hostile":return null
	return ally if body.position.distance_to(ally.position)<=radius and body.can_see(ally) else null

func alarm(source: EnemyAwareness,point: Vector2) -> void:
	var body:=source.actor()
	if not body:return
	for handle in _roster:
		var other:=handle.get_ref() as EnemyAwareness
		if _partner(body,other,source.rules.alarm_radius):other.receive_alarm(point)

func cover_position(context: ActorContext,target: Node2D) -> Vector2:
	if not context.awareness or context.awareness.rules.role!=EncounterTactics.Role.BULWARK:return Vector2.INF
	if not is_instance_valid(target) or context.awareness.visible_target()!=target:return Vector2.INF
	var body:=context.actor as Enemy
	var navigation:=context.region.navigation
	if not navigation:return Vector2.INF
	var best:=Vector2.INF
	var cost:=INF
	for handle in _roster:
		var state:=handle.get_ref() as EnemyAwareness
		if not state or state.rules.role!=EncounterTactics.Role.SKIRMISHER:continue
		var ally:=_partner(body,state,300)
		if not ally or state.visible_target()!=target:continue
		var shot:=ally.actor_context.actions.next_attack_profile()
		var distance:=ally.position.distance_to(target.position)
		if shot.ammo_id.is_empty() or distance<140 or distance>shot.reach:continue
		if context.items.ready_uid(ally.actor_context.id,shot.ammo_id).is_empty():continue
		# Screen one shoulder, never the archer's centre line. Prefer the
		# nearer side so a guard already in place does not cross the next shot.
		var forward:=ally.position.direction_to(target.position)
		for angle in [.57,-.57]:
			var point:=ally.position+forward.rotated(angle)*100
			var travel:=body.position.distance_squared_to(point)
			if travel>=cost or body._home_position.distance_to(point)>body._leash_distance:continue
			if navigation.path(body.position,point).is_empty():continue
			best=point
			cost=travel
	return best

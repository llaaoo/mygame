class_name WeaponArrow
extends Node2D
## Real ammunition is committed by the physical executor. One contact, wall-aware.
var context: ActorContext
var profile: AttackProfile
var direction:=Vector2.RIGHT
var family := ""
var tags: Array[String]=["physical","projectile"]
var statuses: Array[Buff]=[]
var travelled := 0.0
var launch_point: Vector2
var generation: int
var receipt: RefCounted
var damage := 0
var enchantment: WeaponEnchantment
var release_technique: MartialTechnique
## Sight, AI and flight all stop at the same first surface, including hurt areas.
static func trace(shooter: CollisionObject2D,start: Vector2,end: Vector2) -> Dictionary:
	var query:=PhysicsRayQueryParameters2D.create(start,end,11,[shooter.get_rid()])
	query.collide_with_areas=true
	var hit:=shooter.get_world_2d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		var body:=hit.collider as Node2D
		if body and not body.has_method("take_damage"): body=body.owner as Node2D
		hit["target"]=body if body and body.has_method("take_damage") else null
	return hit

func _physics_process(delta: float) -> void:
	if is_queued_for_deletion():return
	if not context or not is_instance_valid(context.actor) or not context.region.available(generation) or get_parent()!=context.region.root: queue_free(); return
	var distance:=minf(profile.reach-travelled,profile.projectile_speed*delta)
	var hit:=trace(context.actor,global_position,global_position+direction*distance)
	if not hit.is_empty():
		var target:=hit.target as Node2D
		var result: HitResult
		if target and target.has_method("take_damage"):
			var skill:=SkillData.new(); skill.id="weapon_arrow"; skill.tags=tags.duplicate(); skill.contact_statuses=statuses.duplicate()
			skill.requires_magic=false
			if enchantment:
				skill.weapon_enchantment=enchantment
				skill.enchantment_bonus=enchantment.release_value(context.actor) if release_technique else enchantment.bonus_damage
				skill.enchantment_buildup=enchantment.release_buildup if release_technique else enchantment.buildup
			result=CombatExecutor.report_hit(context.actor,target,damage,hit.position,skill,skill.tags,family,profile.impact,profile,Vector2(hit.position)-direction*8)
			if is_instance_valid(context.actions): context.actions.confirm_weapon_hit(family,result,target)
		if release_technique:
			var wave:=EnchantmentWave.new(); wave.context=context; wave.enchantment=enchantment; wave.technique=release_technique
			wave.direction=direction; wave.family=family
			if target and target.has_method("take_damage"): wave.hit_targets[target.get_instance_id()]=true
			context.region.root.add_child(wave); wave.global_position=Vector2(hit.position)-direction*2
		_finish(hit.position,result)
		return
	global_position+=direction*distance; travelled+=distance
	if travelled>=profile.reach:_finish(global_position,null,true)

func _finish(point: Vector2,result: HitResult,at_range:=false) -> void:
	queue_free()
	if not context.region.available(generation) or get_parent()!=context.region.root:return
	var outcome:="wall"
	var ground:=""
	if at_range:
		outcome="miss"
		var nav:=context.region.navigation
		if receipt and context.persistent and context.reward_eligible and nav and nav.bounds.has_point(point) and not nav.path(launch_point,point).is_empty():
			ground=context.items.land_arrow(receipt,context.region.id,point)
			if not ground.is_empty():outcome="landed"
	elif result:
		if result.parried:outcome="parry"
		elif result.blocked:outcome="block"
		elif result.guard_broken:outcome="guard_break"
		elif not result.rejection.is_empty():outcome=result.rejection
		else:outcome="hit" if result.damage_dealt>0 else "absorbed"
	if context.facts:
		context.facts.publish("arrow_resolved",context.id,{"family":family,"outcome":outcome,"damage":result.damage_dealt if result else 0,"ground":ground,"position":[point.x,point.y]})

func _exit_tree() -> void:
	if receipt and context and context.items:context.items.discard_flight(receipt)

func _draw() -> void:
	draw_line(-direction*12,direction*4,Color("ded1a7"),2,true)
	draw_line(direction*4,direction.rotated(.45)*-3,Color.WHITE,2,true)
	draw_line(direction*4,direction.rotated(-.45)*-3,Color.WHITE,2,true)

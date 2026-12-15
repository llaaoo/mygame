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
	if not context or not is_instance_valid(context.actor) or not context.region.available(): queue_free(); return
	var distance:=minf(profile.reach-travelled,profile.projectile_speed*delta)
	var hit:=trace(context.actor,global_position,global_position+direction*distance)
	if not hit.is_empty():
		var target:=hit.target as Node2D
		if target and target.has_method("take_damage"):
			var skill:=SkillData.new(); skill.id="weapon_arrow"; skill.tags=tags.duplicate(); skill.contact_statuses=statuses.duplicate()
			skill.requires_magic=false
			if enchantment:
				skill.weapon_enchantment=enchantment
				skill.enchantment_bonus=enchantment.release_value(context.actor) if release_technique else enchantment.bonus_damage
				skill.enchantment_buildup=enchantment.release_buildup if release_technique else enchantment.buildup
			var result:=CombatExecutor.report_hit(context.actor,target,damage,hit.position,skill,skill.tags,family,profile.impact,profile,Vector2(hit.position)-direction*8)
			if is_instance_valid(context.actions): context.actions.confirm_weapon_hit(family,result,target)
		if release_technique:
			var wave:=EnchantmentWave.new(); wave.context=context; wave.enchantment=enchantment; wave.technique=release_technique
			wave.direction=direction; wave.family=family
			if target and target.has_method("take_damage"): wave.hit_targets[target.get_instance_id()]=true
			context.region.root.add_child(wave); wave.global_position=Vector2(hit.position)-direction*2
		queue_free(); return
	global_position+=direction*distance; travelled+=distance
	if travelled>=profile.reach: queue_free()
func _draw() -> void:
	draw_line(-direction*12,direction*4,Color("ded1a7"),2,true)
	draw_line(direction*4,direction.rotated(.45)*-3,Color.WHITE,2,true)
	draw_line(direction*4,direction.rotated(-.45)*-3,Color.WHITE,2,true)

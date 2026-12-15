class_name Boss
extends Enemy
## Boss 敌人 — 纯数据驱动，通过 BossData .tres 配置
## 用 enemy.tscn 场景 + boss.gd 脚本 + .tres 数据 = 任意 Boss

## Boss 数据（唯一配置入口）
@export var boss_data: BossData

## 运行时
## 公开访问（供 BossHPBar）
var boss_name: String:
	get:
		return boss_data.boss_name if boss_data else "Boss"

var _pending_skills: Array[String] = []
var _engaged := false
var _skill_timer: float = 0.0
var _rage_mode: bool = false
var _triggered_thresholds: Array[float] = []


func _ready() -> void:
	# 从 BossData 读取所有配置
	if boss_data:
		max_hp = boss_data.max_hp
		attack_damage = boss_data.attack_damage
		detect_range = boss_data.detect_range
		move_speed = boss_data.move_speed
		attack_cooldown = boss_data.attack_cooldown
		enemy_name = boss_data.boss_name
		enemy_color = boss_data.color
		enemy_scale = Vector2(boss_data.scale, boss_data.scale)

	melee_windup = .5
	super._ready()

	# 覆盖 Enemy 预设的视觉（BossData 优先）
	if boss_data:
		enemy_scale = Vector2(boss_data.scale, boss_data.scale)
		enemy_color = boss_data.color
		enemy_name = boss_data.boss_name
	_apply_visuals()
	$Sprite2D.texture = load("res://content/art/pixel/actors/boss.tres") as Texture2D
	$Sprite2D.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	$Sprite2D.modulate = Color.WHITE
	$Sprite2D.scale = Vector2(0.32, 0.32)

	# 免疫组
	for group_name in boss_data.immune_groups:
		add_to_group(group_name)

	health_component.health_changed.connect(_check_phase)
	_setup_boss_skills()


func _show_boss_bar() -> void:
	var bar := get_tree().get_first_node_in_group("boss_bar")
	if bar:
		bar.show_bar(self)


func _hide_boss_bar() -> void:
	if not _engaged: return
	_engaged = false
	var bar := get_tree().get_first_node_in_group("boss_bar")
	if bar: bar.hide_bar(self)


func _setup_boss_skills() -> void:
	if not boss_data:
		return
	if not skill_manager.pool:
		skill_manager.pool = SkillPool.new()

	# 加载阶段技能和主动技能
	var to_load: Array[String] = []
	if not boss_data.active_skill_id.is_empty():
		to_load.append(boss_data.active_skill_id)
	for entry in boss_data.phase_skills:
		var sid: String = entry[1]
		if sid not in to_load:
			to_load.append(sid)

	for sid in to_load:
		if skill_manager.pool.has_skill(sid):
			continue
		var skill := load("res://gameplay/abilities/data/%s_data.tres" % sid) as SkillData
		if skill:
			skill_manager.pool.add_skill(skill)

	skill_manager.pool.build()


## ── Boss AI ──

func _exit_tree() -> void:
	_hide_boss_bar()
	super._exit_tree()


func _begin_return_home() -> void:
	_skill_timer = 0.0
	_pending_skills.clear()
	_hide_boss_bar()
	super._begin_return_home()


func _on_chase_physics(delta: float) -> void:
	_advance_boss_combat(delta)
	super._on_chase_physics(delta)


func _on_attack_physics(delta: float) -> void:
	_advance_boss_combat(delta)
	super._on_attack_physics(delta)


func _advance_boss_combat(delta: float) -> void:
	var target := _get_current_target()
	if not target or _is_out_of_leash(target): return
	if not _engaged:
		_engaged = true
		_show_boss_bar()
	if boss_data and not boss_data.active_skill_id.is_empty():
		_skill_timer += delta
		var interval: float = boss_data.active_skill_interval
		if _rage_mode:
			interval *= 0.6
		if _skill_timer >= interval:
			_skill_timer = 0.0
			_cast_skill(boss_data.active_skill_id)

	if _rage_mode:
		attack_cooldown = 0.6


func _check_phase(_current_hp: int, max_hp: int) -> void:
	if health_component.is_dead:
		_hide_boss_bar()
		return

	var ratio := float(health_component.hp) / float(max_hp)
	if ratio <= 0.0:
		return

	if not boss_data:
		return

	for entry in boss_data.phase_skills:
		var threshold: float = entry[0]
		var skill_id: String = entry[1]
		if ratio < threshold and threshold not in _triggered_thresholds:
			_triggered_thresholds.append(threshold)
			_cast_skill(skill_id)

	if ratio < 0.25 and not _rage_mode:
		_rage_mode = true
		# Change the base once; ongoing freeze/speed effects still rebuild normally.
		(get_node("BuffManager") as BuffManager).set_base_attributes({"move_speed": boss_data.move_speed * 1.8})
		print("👹 [%s] 进入狂暴模式！" % boss_data.boss_name)

	var bar := get_tree().get_first_node_in_group("boss_bar")
	if _engaged and bar:
		bar.update_hp(health_component.hp, max_hp)


func _cast_skill(skill_id: String) -> void:
	if attack_preparation.busy():
		if not _pending_skills.has(skill_id) and _pending_skills.size() < 4: _pending_skills.append(skill_id)
		return
	var skill := skill_manager.pool.get_skill(skill_id)
	if not skill:
		var p := get_tree().get_first_node_in_group("player") as Player
		if p and p.skill_manager and p.skill_manager.pool:
			skill = p.skill_manager.pool.get_skill(skill_id)
	if not skill:
		return

	var target := _get_current_target()
	if not target: return
	# Lock the actual ground point, even when a melee opponent is closer than cast range.
	var offset := (target.global_position - global_position).limit_length(skill.cast_distance)
	var dir := offset.normalized()
	var ctx := CastContext.at_position(self, global_position + offset, skill)
	var size := skill.aoe_visual.radius if skill.aoe_visual else skill.aoe_radius
	var windup := boss_data.active_skill_windup if boss_data and skill_id == boss_data.active_skill_id else .75
	attack_preparation.begin(target, dir, windup, 0, func(): skill_manager.executor.execute(skill, ctx), "aoe", ctx.target_position, size)

func _process(delta: float) -> void:
	super._process(delta)
	if not _pending_skills.is_empty() and not attack_preparation.busy(): _cast_skill(_pending_skills.pop_front())


## ── 火系减伤（从 BossData.resists 读取） ──

func take_damage(amount: int) -> void:
	var actual := amount
	if boss_data and has_meta("_last_hit_tags"):
		var raw = get_meta("_last_hit_tags", [])
		if raw is Array:
			for tag in raw:
				var t: String = str(tag)
				# burning → fire 抗性映射
				var lookup: String = "fire" if t == "burning" else t
				var resist: float = boss_data.resists.get(lookup, 0.0)
				if resist > 0.0:
					actual = maxi(1, int(amount * (1.0 - resist)))
					break
	super.take_damage(actual)


func _on_died() -> void:
	_hide_boss_bar()
	super._on_died()
	if boss_data:
		print("💀 [%s] 已被击败！" % boss_data.boss_name)

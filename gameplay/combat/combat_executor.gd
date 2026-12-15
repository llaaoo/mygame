class_name CombatExecutor
extends Node
signal hit_settled(hit: HitContext, result: HitResult)
signal damage_applied(source: Node2D, target: Node2D, amount: int)
signal harmful_contact_applied(source: Node2D,target: Node2D)
signal defense_resolved(target: Node2D,outcome: Dictionary)
signal enchantment_triggered(target: Node2D,title: String)
## 战斗执行器 — 唯一控制流入口
##
## 原则（Single Authority Rule）：
##   - 只有 CombatExecutor 能发射事件
##   - 只有 CombatExecutor 能跨阶段调度
##   - Modifier/Graph/Projectile/HealthComponent 都必须通过它
##
## 反模式（禁止）：
##   ❌ Projectile._emit_hit_event() 直接调 CombatEventBus
##   ❌ HealthComponent._emit_damage_event() 直接调 CombatEventBus
##   ❌ Modifier.modify() 内部触发副作用
##
## 正确模式：
##   ✅ Projectile → CombatExecutor.report_hit()
##   ✅ HealthComponent → CombatExecutor.report_damage()
##   ✅ CombatExecutor → 检查 phase → CombatEventBus.emit()

## ── 全局静态访问 ──
static var instance: CombatExecutor = null

## ── 阶段跟踪 ──
var current_phase: CombatPhase.Phase = CombatPhase.Phase.IDLE
var _previous_phase: CombatPhase.Phase = CombatPhase.Phase.IDLE
var _phase_violations: int = 0                ## 阶段违规计数器（调试用）
var _phase_violation_limit: int = 3           ## 连续违规上限（触发即重置）

## ── 深度限制（防爆炸） ──
const MAX_EVENT_DEPTH: int = 3
const MAX_GRAPH_DEPTH: int = 10
const MAX_CHAIN_LENGTH: int = 10

## ── 链式计数 ──
var _chain_count: int = 0
var _current_family := ""
var _current_hit: HitContext
var _event_bus: CombatEventBus

## ── TriggeredEffect 冷却表（所有权上交） ──
## key = TriggeredEffect Resource, value = remaining simulated seconds (float)
## TriggeredEffect 自身不再持有任何运行时状态
var _trigger_cooldowns: Dictionary = {}


func _init(bus: CombatEventBus = null) -> void:
	_event_bus = bus


func _exit_tree() -> void:
	if instance == self:
		instance = null


## ── 唯一事件发射入口 ──

## 报告命中 — 唯一伤害入口（事件 + 扣血）
## 所有命中源（Projectile/AoE/近战/陷阱/DOT）只能通过此方法造成伤害
static func same_combat_owner(source: Node2D, target: Node2D) -> bool:
	if not is_instance_valid(source) or not is_instance_valid(target): return false
	var source_owner: Node2D=source.get_combat_owner() if source.has_method("get_combat_owner") else source
	var target_owner: Node2D=target.get_combat_owner() if target.has_method("get_combat_owner") else target
	return is_instance_valid(source_owner) and source_owner==target_owner and (source_owner!=source or target_owner!=target)

static func report_hit(caster: Node2D, target: Node2D, damage: int, position: Vector2, skill: SkillData = null, tags: Array = [], family_id: String = "", impact: float = 0.0, strike: AttackProfile = null, origin:=Vector2.INF) -> HitResult:
	var context := HitContext.new(caster, target, damage, position, skill, tags, family_id)
	context.strike=strike
	if origin.is_finite(): context.origin=origin
	var result := HitResult.new()
	result.attempted_damage = context.damage
	if not is_instance_valid(target) or not target.has_method("take_damage"):
		result.rejection = "invalid_target"
		return result
	if same_combat_owner(caster,target):
		result.rejection="same_owner"
		return result
	var health := target.get_node_or_null("HealthComponent") as HealthComponent
	var immunity:=target.get_node_or_null("BuffManager") as BuffManager
	if skill and skill.enchantment_only and skill.weapon_enchantment and immunity and immunity.is_immune(skill.weapon_enchantment.status.status_id):
		result.rejection="element_immune"
		return result
	if health and health.is_dead:
		result.rejection = "dead"
		return result
	result.damage_accepted = not health or health.can_receive_damage(family_id, context.periodic)
	result.status_accepted = not health or (context.periodic and not health.is_dead) or health.can_receive_status(family_id)
	result.accepted = result.damage_accepted or result.status_accepted
	if not result.accepted:
		result.rejection = "invincible"
		return result
	var capabilities:=target.get("actor_context") as ActorContext if "actor_context" in target else null
	if capabilities and capabilities.actions and result.damage_accepted:
		context.was_preparing=capabilities.actions.is_preparing()
		context.control_protected=capabilities.actions.mode=="stagger" or capabilities.actions.stability.grace>0
		capabilities.actions.defend(context,result,impact if impact>0 else skill.impact_power if skill and skill.impact_power>0 else 35.0 if "impact" in context.tags else 0.0)
		if not result.accepted: return _complete_defense(target,result)
	var before := health.hp if health else 0
	if health:
		health.begin_hit_group(family_id, context.periodic)
	var previous_family := instance._current_family if instance else ""
	var previous_hit: HitContext = instance._current_hit if instance else null
	if instance:
		instance._current_family = family_id
		instance._current_hit = context
	var data := {"damage": context.damage if result.damage_accepted else 0, "position": position, "tags": context.tags, "hit_result": result}
	var target_buffs := target.get_node_or_null("BuffManager") as BuffManager
	var source_buffs := caster.get_node_or_null("BuffManager") as BuffManager if is_instance_valid(caster) else null
	data["target_statuses_before"] = target_buffs.get_active_statuses() if target_buffs else []
	data["source_statuses_before"] = source_buffs.get_active_statuses() if source_buffs else []
	if instance:
		instance._enforce_emit(CombatEvent.Type.ON_HIT, caster, target, data, skill)
	else:
		_emit_direct(CombatEvent.Type.ON_HIT, caster, target, data, skill)
	if not context.periodic and result.status_accepted and target_buffs and skill:
		for status in skill.contact_statuses:
			if target_buffs.apply_buff(status,caster,skill) and status.is_harmful(): result.harmful_contact_applied=true
		if result.harmful_contact_applied and instance: instance.harmful_contact_applied.emit(caster,target)
	if result.damage_accepted and is_instance_valid(target):
		_apply_damage(target, int(round(context.damage * context.incoming_multiplier)), context.tags, caster)
		if not context.periodic and skill and skill.weapon_enchantment and not result.blocked and is_instance_valid(health) and not health.is_dead and health.hp<before:
			var coating:=skill.weapon_enchantment
			if ElementCatalog.can_affect(target,coating.status.status_id):
				var prior:=health.hp
				_apply_damage(target,roundi(skill.enchantment_bonus*context.incoming_multiplier),coating.tags,caster)
				result.elemental_damage=maxi(0,prior-health.hp)
				if result.status_accepted and not health.is_dead:
					result.buildup_triggered=target_buffs.accumulate_enchantment(coating,skill.enchantment_buildup,caster,skill)
	if is_instance_valid(health):
		result.damage_dealt = maxi(0, before - health.hp)
		health.end_hit_group()
	if capabilities and capabilities.actions and result.damage_dealt>0 and is_instance_valid(target) and (not health or not health.is_dead):
		capabilities.actions.resolve_strike(context,result)
	if instance:
		instance._current_family = previous_family
		instance._current_hit = previous_hit
		if result.damage_dealt>0 or result.harmful_contact_applied:
			instance.hit_settled.emit(context,result)
		if result.buildup_triggered and is_instance_valid(target): instance.enchantment_triggered.emit(target,skill.weapon_enchantment.status.display_name)
	return _complete_defense(target,result)


static func _complete_defense(target: Node2D,result: HitResult) -> HitResult:
	# Presentation observes final outcomes after hit-group/resource settlement.
	if instance and (result.blocked or result.guard_broken or result.rejection=="dodge" or result.interrupted or result.pushed):
		var outcome: Dictionary={"parried":result.parried,"interrupted":result.interrupted,"pushed":result.pushed,"blocked":result.blocked,"guard_broken":result.guard_broken,"dodged":result.rejection=="dodge","damage":result.damage_dealt}
		outcome.make_read_only()
		instance.defense_resolved.emit(target,outcome)
	return result


## 内部：安全调用 Damageable.take_damage()
static func _apply_damage(target: Node2D, amount: int, tags: Array = [], source: Node2D = null) -> void:
	if amount <= 0:
		return
	# 存储命中标签（供 MapObject 判断破坏类型）
	if is_instance_valid(target):
		target.set_meta("_last_hit_tags", tags)
	if is_instance_valid(target) and target.has_method("take_damage"):
		var health := target.get_node_or_null("HealthComponent") as HealthComponent
		var before := health.hp if health else 0
		target.take_damage(amount)
		if instance and is_instance_valid(health):
			instance.damage_applied.emit(source, target, maxi(0, before - health.hp))


## 报告伤害（替代 HealthComponent._emit_damage_event）
static func report_damage(target: Node2D, amount: int, remaining_hp: int) -> void:
	if not instance:
		_emit_direct(CombatEvent.Type.ON_DAMAGE, null, target, {"damage": amount, "remaining_hp": remaining_hp}, null)
		return
	instance._enforce_emit(CombatEvent.Type.ON_DAMAGE, null, target, {"damage": amount, "remaining_hp": remaining_hp}, null)


## 报告击杀（替代 HealthComponent._emit_kill_event）
static func report_kill(target: Node2D, overkill: int, position: Vector2) -> void:
	# 读取 _last_hit_tags（由 _apply_damage 在 take_damage 前写入）
	var tags: Array = []
	if target and "get_meta" in target:
		var raw = target.get_meta("_last_hit_tags", [])
		if raw is Array:
			tags = raw
	var reward_eligible := not target or not "rewards_enabled" in target or bool(target.rewards_enabled)
	var data := {"overkill_damage": overkill, "position": position, "tags": tags, "reward_eligible": reward_eligible}
	if not instance:
		_emit_direct(CombatEvent.Type.ON_KILL, null, target, data, null)
		return
	if instance._current_hit and instance._current_hit.target==target:
		instance._current_hit.lethal=true
	instance._enforce_emit(CombatEvent.Type.ON_KILL, instance._current_hit.source if instance._current_hit else null, target, data, instance._current_hit.skill if instance._current_hit else null)


## 报告施法（替代 SkillExecutor._emit_event）
static func report_cast(caster: Node2D, target: Node2D, skill: SkillData, extra_data: Dictionary = {}) -> void:
	if not instance:
		_emit_direct(CombatEvent.Type.ON_CAST, caster, target, extra_data, skill)
		return
	instance._enforce_emit(CombatEvent.Type.ON_CAST, caster, target, extra_data, skill)


## ── 强制执行 ──

func _enforce_emit(type: CombatEvent.Type, source: Node2D, target: Node2D, data: Dictionary, skill: SkillData) -> void:
	# Independent facts do not share a chain budget across frames/actions.
	if CombatEventBus._emit_depth == 0:
		_chain_count = 0
	# 1. 深度防火墙
	if CombatEventBus._emit_depth >= MAX_EVENT_DEPTH:
		_record_firewall("MAX_EVENT_DEPTH=%d" % MAX_EVENT_DEPTH)
		return

	# 2. 链式防火墙
	_chain_count += 1
	if _chain_count > MAX_CHAIN_LENGTH:
		_record_firewall("MAX_CHAIN_LENGTH=%d" % MAX_CHAIN_LENGTH)
		_chain_count = 0
		return

	# 3. 仅在合法阶段发射
	if not _can_emit_in_phase(type):
		_record_firewall("phase=%s not allowed for %s" % [CombatPhase.name_of(current_phase), CombatEvent.Type.keys()[type]])
		return

	# 4. 委托给总线
	var bus := _event_bus if is_instance_valid(_event_bus) else CombatEventBus.instance
	if not is_instance_valid(bus):
		return

	# 记录事件
	_record_trace_event(type, source, target, data)

	var ev := CombatEvent.create(type, source, target)
	ev.skill = skill
	ev.data = data
	bus.emit(ev)


func _record_firewall(reason: String) -> void:
	var trace := CombatDebugger.active()
	if trace:
		trace.record_firewall(reason)


func _record_trace_event(type: CombatEvent.Type, source: Node2D, target: Node2D, data: Dictionary) -> void:
	var trace := CombatDebugger.active()
	if not trace:
		return
	var src_name: String = source.name if source else "?"
	var tgt_name: String = target.name if target else "?"
	trace.record_event(CombatEvent.Type.keys()[type], src_name, tgt_name, data)


## 阶段门控：事件类型只能在指定阶段发射
func _can_emit_in_phase(type: CombatEvent.Type) -> bool:
	var allowed := CombatPhase.allowed_phases_for_event(type)
	return current_phase in allowed


## ── 直发（无 CombatExecutor 时的降级路径） ──
static func _emit_direct(type: CombatEvent.Type, source: Node2D, target: Node2D, data: Dictionary, skill: SkillData) -> void:
	var bus := CombatEventBus.instance
	if not bus:
		return
	var ev := CombatEvent.create(type, source, target)
	ev.skill = skill
	ev.data = data
	bus.emit(ev)


## ── 链式计数重置（每次新技能施放时调用） ──
func reset_chain() -> void:
	_chain_count = 0


## ── 阶段转换（带转移验证） ──

## 进入新阶段 — 验证转移合法性
func enter_phase(phase: CombatPhase.Phase) -> bool:
	if not CombatPhase.is_valid_transition(current_phase, phase):
		_phase_violations += 1
		push_warning("[CombatExecutor] 非法阶段转移: %s → %s (#%d)" % [
			CombatPhase.name_of(current_phase),
			CombatPhase.name_of(phase),
			_phase_violations
		])
		if _phase_violations >= _phase_violation_limit:
			push_error("[CombatExecutor] 阶段违规达上限 (%d)，强制重置为 IDLE" % _phase_violation_limit)
			_force_idle()
		return false

	_previous_phase = current_phase
	current_phase = phase
	_phase_violations = 0

	var trace := CombatDebugger.active()
	if trace:
		trace.record(
			CombatTraceEvent.Category.PHASE_ENTER,
			phase,
			"PHASE: %s" % CombatPhase.name_of(phase),
			"", "",
			{"from": CombatPhase.name_of(_previous_phase)},
			{}
		)
	return true


func _force_idle() -> void:
	_previous_phase = current_phase
	current_phase = CombatPhase.Phase.IDLE
	_phase_violations = 0
	_chain_count = 0


## ── 施法序列（完整阶段生命周期，供 SkillManager 调用） ──

func begin_cast_sequence() -> bool:
	return enter_phase(CombatPhase.Phase.INPUT)


func end_cast_sequence() -> void:
	enter_phase(CombatPhase.Phase.POST)
	enter_phase(CombatPhase.Phase.IDLE)
	_chain_count = 0


## ── 异步命中序列（供 Projectile/FlameStorm.hit 调用） ──

func begin_hit_sequence() -> bool:
	_chain_count = 0  ## 每个命中链独立计数，避免跨链累计阻断 ON_KILL
	return enter_phase(CombatPhase.Phase.EVENT)


func end_hit_sequence() -> void:
	enter_phase(CombatPhase.Phase.IDLE)


## ── TriggeredEffect 冷却管理（唯一权威） ──

## 检查并更新 TriggeredEffect 冷却
## 返回 true = 允许触发，false = 冷却中
func tick(delta: float) -> void:
	for effect in _trigger_cooldowns.keys():
		var remaining := maxf(0.0, float(_trigger_cooldowns[effect]) - delta)
		if remaining <= 0.0:
			_trigger_cooldowns.erase(effect)
		else:
			_trigger_cooldowns[effect] = remaining

func can_trigger(effect: Resource) -> bool:
	return float(_trigger_cooldowns.get(effect, 0.0)) <= 0.0

func claim_trigger_cooldown(effect: Resource, duration: float) -> bool:
	if not can_trigger(effect):
		return false
	if duration > 0:
		_trigger_cooldowns[effect] = duration
	return true

func check_trigger_cooldown(effect: Resource, duration: float) -> bool:
	return claim_trigger_cooldown(effect, duration)


## ── 额外伤害（TriggeredEffect 专用入口，不走事件系统避免递归） ──

## 施加奖金伤害 — 唯一世界写入口
static func report_bonus_damage(source: Node2D, target: Node2D, amount: int, skill: SkillData = null, tags: Array = []) -> void:
	if amount <= 0:
		return
	if not instance:
		# 降级路径：无 Executor 时直接调用
		if is_instance_valid(target) and target.has_method("take_damage"):
			target.take_damage(int(round(amount * HitContext.incoming_factor(target, skill, tags))))
		return
	instance._apply_bonus_damage(source, target, amount, skill, tags)


func _apply_bonus_damage(source: Node2D, target: Node2D, amount: int, skill: SkillData, tags: Array) -> void:
	if not target or not target.has_method("take_damage"):
		return
	# 安全检查：目标已死则跳过
	if "hp" in target and target.hp <= 0:
		return
	# Use the parent's pre-hit snapshot; bonuses still begin from unmitigated base damage.
	var factor := _current_hit.incoming_multiplier if _current_hit and _current_hit.target == target else HitContext.incoming_factor(target, skill, tags)
	amount = int(round(amount * factor))
	if not tags.is_empty():
		target.set_meta("_last_hit_tags", tags)
	var health := target.get_node_or_null("HealthComponent") as HealthComponent
	if health:
		health.begin_hit_group(_current_family)
	_apply_damage(target, amount, tags if not tags.is_empty() else target.get_meta("_last_hit_tags", []), source)
	if is_instance_valid(health):
		health.end_hit_group()

	var trace := CombatDebugger.active()
	if trace:
		var src_name: String = source.name if source else "?"
		trace.record(
			CombatTraceEvent.Category.EVENT_EMIT,
			CombatPhase.Phase.EVENT,
			"BONUS_DAMAGE", src_name, target.name,
			{"damage": amount},
			{"damage": amount, "target": target.name}
		)


## ── 经验奖励（TriggeredEffect 专用入口） ──

## 发放经验 — 唯一世界写入口
static func report_exp_bonus(target: Node2D, amount: int) -> void:
	if amount <= 0 or not target:
		return
	if not instance:
		# 降级路径
		_apply_exp_fallback(target, amount)
		return
	instance._apply_exp_bonus(target, amount)


func _apply_exp_bonus(target: Node2D, amount: int) -> void:
	var stats := target.get_node_or_null("StatsComponent")
	if stats and stats.has_method("add_experience"):
		stats.add_experience(amount)
		return
	_apply_exp_fallback(target, amount)


static func _apply_exp_fallback(target: Node2D, amount: int) -> void:
	if target.has_method("add_experience"):
		target.add_experience(amount)
		return
	var stats := target.get_node_or_null("StatsComponent")
	if stats and stats.has_method("add_experience"):
		stats.add_experience(amount)


## ── 治疗事件（HealthComponent 专用入口） ──

## 报告治疗 — 唯一事件发射入口
static func report_heal(target: Node2D, amount: int) -> void:
	if not instance:
		_emit_direct(CombatEvent.Type.ON_HEAL, null, target, {"amount": amount}, null)
		return
	instance._enforce_emit(CombatEvent.Type.ON_HEAL, null, target, {"amount": amount}, null)


## ── 状态事件（BuffManager 专用入口） ──

## Buff/Debuff 施加
static func report_status_applied(target: Node2D, buff: Buff) -> void:
	var data := {
		"buff_name": buff.display_name,
		"effect": buff.describe(),
		"duration": buff.duration,
	}
	if not instance:
		_emit_direct(CombatEvent.Type.ON_STATUS_APPLIED, null, target, data, null)
		return
	instance._enforce_emit(CombatEvent.Type.ON_STATUS_APPLIED, null, target, data, null)


## Buff/Debuff 移除
static func report_status_removed(target: Node2D, buff: Buff, reason: String = "dispelled") -> void:
	var data := {
		"buff_name": buff.display_name,
		"status_id": buff.status_id,
		"reason": reason,
		"effect": buff.describe(),
	}
	if not instance:
		_emit_direct(CombatEvent.Type.ON_STATUS_REMOVED, null, target, data, null)
		return
	instance._enforce_emit(CombatEvent.Type.ON_STATUS_REMOVED, null, target, data, null)

static func report_status_changed(target: Node2D, buff: Buff, amount: int, stacks: int, reason: String) -> void:
	var data := {"status_id": buff.status_id, "buff_name": buff.display_name, "amount": amount, "stacks": stacks, "reason": reason}
	if instance:
		instance._enforce_emit(CombatEvent.Type.ON_STATUS_CHANGED, null, target, data, null)
	else:
		_emit_direct(CombatEvent.Type.ON_STATUS_CHANGED, null, target, data, null)

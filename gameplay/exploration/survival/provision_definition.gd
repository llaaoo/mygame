class_name ProvisionDefinition
extends Resource
## Immutable food/drink definition. BuffManager owns the effect's live clock.
@export var id := ""
@export var nutrition := 0.0
@export var hydration := 0.0
@export var fatigue := 0.0
@export var seconds := 1.0
@export_multiline var description := ""
@export var effect: Buff

func use_hint(awakened: bool) -> String:
	if not effect or effect.provision_group.is_empty(): return description
	var changes: Array[String]=[]
	if nutrition: changes.append("饱食%+.0f"%nutrition)
	if hydration: changes.append("饮水%+.0f"%hydration)
	if fatigue: changes.append("疲劳%+.0f"%fatigue)
	if "poison" in effect.cleanse_statuses: changes.append("解除当前中毒，不提供毒免疫")
	var bonuses: Array[String]=[]
	if effect.stat_modifiers.has("endurance"): bonuses.append("耐力%+d"%effect.stat_modifiers.endurance)
	if effect.stamina_recovery_bonus>0: bonuses.append("体力回复+%.1f/秒"%effect.stamina_recovery_bonus)
	if effect.health_recovery_bonus>0: bonuses.append("生命回复+%.1f/秒"%effect.health_recovery_bonus)
	if awakened and effect.mana_recovery_bonus>0: bonuses.append("法力回复+%.1f/秒"%effect.mana_recovery_bonus)
	var hint:="、".join(changes)+"。"
	if not bonuses.is_empty():
		hint+="%.0f秒内%s。"%[effect.duration,"、".join(bonuses)]
		hint+="替换原餐食。" if effect.provision_group=="meal" else "同类刷新，不叠加。"
	return hint

func valid() -> bool:
	if id.is_empty() or not is_finite(seconds) or seconds<=0: return false
	for value in [nutrition,hydration,fatigue]:
		if not is_finite(value): return false
	if not effect: return true
	if not is_finite(effect.duration) or effect.duration<=0 or effect.duration>86400 or effect.provision_group not in ["","meal","water","tea"]: return false
	for value in [effect.health_recovery_bonus,effect.mana_recovery_bonus,effect.stamina_recovery_bonus]:
		if not is_finite(value) or value<0: return false
	if not effect.provision_group.is_empty() and (effect.max_stacks!=1 or effect.stack_behavior==Buff.StackBehavior.INDEPENDENT): return false
	return effect.provision_group.is_empty() or not effect.exclusive_group.is_empty()

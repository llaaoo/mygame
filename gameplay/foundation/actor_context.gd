class_name ActorContext
extends RefCounted
## Explicit capabilities, injected by a scene composition root. No game reference.
var actor: CharacterBody2D
var id := ""
var rules: RulesetDefinition
var region: RegionContext
var items: InventoryService
var facts: GameplayFacts
var relations: RelationService
var item_actions: Node
var spray: Node
var actions: ActorActionController
var martial:=MartialArts.new()
var magic:=ActorMagicState.new()
var fieldcraft: FieldcraftKnowledge
var awareness: EnemyAwareness
var encounter_group := ""
var body_moveset: WeaponMoveset
var guard_allowed := true
var learning_query: ConditionQuery
var preparation_query: Callable
var cancel_preparation: Callable
var nearby_allies: Callable
var inspect_requested: Callable
var hostile_requested: Callable
var panel_requested: Callable
var reward_eligible := true
var restored_inventory := false
var persistent := true
var loot_eligible := false
# Snapshot hostility before a harmful contact can change the relationship.
func practice_opponent(other: Node2D) -> bool:
	if not reward_eligible or not is_instance_valid(other) or not "actor_context" in other: return false
	var peer:=other.get("actor_context") as ActorContext
	if not peer or peer==self or not peer.reward_eligible or peer.relations!=relations or not relations: return false
	if "rewards_enabled" in other and not other.rewards_enabled: return false
	return relations.attitude(peer.id,id)=="hostile"

func world() -> Node:
	return region.root if region and region.available() else null
func dispose() -> void:
	if cancel_preparation.is_valid(): cancel_preparation.call()
	if actions: actions.cancel("scope_left")
	if item_actions: item_actions.cancel()
	if spray: spray.stop()
	preparation_query=Callable(); cancel_preparation=Callable()
	nearby_allies=Callable()
	inspect_requested=Callable()
	hostile_requested=Callable()
	panel_requested=Callable()
	actor=null

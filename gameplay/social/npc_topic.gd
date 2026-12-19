class_name NpcTopic
extends Resource
## Authored, immutable conversation knowledge. Service execution stays in its owner.
enum Kind { INFORMATION, SERVICE, FAVOR }
@export var id := ""
@export var title := ""
@export_multiline var response := ""
## Mutually exclusive entries in a story share a thread. Each has its own
## permanent topic ID, so hearing one reply never rewrites an earlier visit.
@export var story_thread := ""
@export var story_stage := ""
@export var category := "闲谈"
@export var kind: Kind = Kind.INFORMATION
@export var service := ""
@export var required_claims: PackedStringArray=[]
@export var conditions: Array[WorldCondition]=[]
@export var required_attributes: Dictionary={}
@export var minimum_disposition := -100
@export var recognition := 0
@export var requested_items: Dictionary={}
@export var payment: Dictionary={}
@export var trust_reward := 10
@export var repeat_hours := 0.0
@export var maximum_deliveries := 1
@export var successor_actor_id := ""
## Optional workshop link for a delivery. Never starts a job or reserves stock.
@export var supply_order_id := ""
@export var navigation_hints: Array[ExplorationNavigationHint]=[]

func validation_errors() -> Array[String]:
	var errors: Array[String]=[]
	if id.is_empty() or "/" in id or title.is_empty() or response.is_empty() or kind not in Kind.values() or minimum_disposition < -100 or minimum_disposition>100: errors.append("Invalid NPC topic")
	if story_thread.is_empty()!=story_stage.is_empty() or not story_thread.is_empty() and kind!=Kind.INFORMATION:
		errors.append("Invalid story topic: "+id)
	if not is_finite(repeat_hours) or repeat_hours<0 or repeat_hours>72 or maximum_deliveries<1 or maximum_deliveries>20 or maximum_deliveries>1 and repeat_hours<=0:errors.append("Invalid favor cadence: "+id)
	if not StatsComponent.valid_requirements(required_attributes): errors.append("Invalid dialogue attributes: "+id)
	for condition in conditions:
		if not condition or not condition.valid(): errors.append("Invalid dialogue condition: "+id)
	if kind==Kind.SERVICE and service not in ["trade","training","production","quests","progression","charters","mediation"]: errors.append("Unknown NPC service: "+id)
	if recognition<0 or recognition>10 or recognition>0 and (kind!=Kind.INFORMATION or required_claims.is_empty()): errors.append("Recognition requires an actual world deed: "+id)
	if kind==Kind.FAVOR:
		if requested_items.is_empty() or payment.is_empty() or trust_reward<0 or trust_reward>25: errors.append("Invalid NPC favor: "+id)
		for amounts in [requested_items,payment]:
			for key in amounts:
				if not key is String or not ItemCatalog.default_catalog().definition(key) or not amounts[key] is int or amounts[key]<1 or amounts[key]>99: errors.append("Invalid favor inventory: "+id)
	elif not requested_items.is_empty() or not payment.is_empty(): errors.append("Only favors exchange inventory: "+id)
	if not supply_order_id.is_empty() and kind!=Kind.FAVOR: errors.append("Only favors link supply orders: "+id)
	return errors

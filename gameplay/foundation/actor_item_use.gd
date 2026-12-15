class_name ActorItemUse
extends Node
var context: ActorContext
var item_id := ""
var remaining := 0.0
var origin := Vector2.ZERO
var interrupted := false
var generation := 0
var operation_id := 0
func _ready() -> void:
	operation_id=context.actions.operation_id
	origin=context.actor.position
	var health:=context.actor.get_node("HealthComponent") as HealthComponent
	health.damaged.connect(_on_damage)
	generation=context.region.generation
	remaining=SurvivalCatalog.FOODS[item_id].seconds
func _on_damage(_loss: int,periodic: bool) -> void:
	if not periodic or context.actor.get_node("HealthComponent").hp<=0: interrupted=true

func _physics_process(delta: float) -> void:
	if not is_instance_valid(context.actor) or not context.region.available(generation): queue_free(); return
	if interrupted or context.actor.get_node("HealthComponent").is_dead or context.actor.position.distance_to(origin)>12 or context.actions.operation_id!=operation_id or context.actions.busy() and context.actions.mode!="item": queue_free(); return
	remaining-=delta
	if remaining>0: return
	if context.items.pay(context.id,{item_id:1},true):
		context.actions.needs.consume(item_id)
		NeedsRecovery.apply(context.actor,context.actions.needs)
		context.facts.publish("item_used",context.id,{"item":item_id})
	queue_free()

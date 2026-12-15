class_name ActorComponents
extends Node2D
@onready var stamina: StaminaComponent=$Stamina
@onready var stability: StabilityComponent=$Stability
@onready var actions: ActorActionController=$Actions
func configure(context: ActorContext) -> void:
	actions.context=context
	actions.stamina=stamina
	actions.stability=stability
	context.actions=actions
	if not context.items.changed.is_connected(actions.inventory_changed): context.items.changed.connect(actions.inventory_changed)
	context.item_actions=$Items; $Items.context=context
	var health:=context.actor.get_node("HealthComponent") as HealthComponent
	if not health.damaged.is_connected($Items.on_damage): health.damaged.connect($Items.on_damage)
	context.spray=$Spray; $Spray.context=context

class_name ExpeditionRules
extends Resource
@export var base_point:=Vector2(-3700,2100)
@export var hours_per_thousand := .5
@export var minimum_hours := .5
@export var maximum_hours := 6.0
@export var rescue_hours := 2.0
@export var lose_pack_on_defeat := true
func quote(distance: float,interior := false) -> Dictionary:
	var hours:=clampf(ceil((distance*hours_per_thousand/1000.0+(1.0 if interior else 0.0))*2)/2,minimum_hours,maximum_hours)
	return {"hours":hours,"portions":maxi(1,ceili(hours/3.0))}

## Costs, duration and arrival effects are quoted together. Keep the no-cost
## route available even if the player has exhausted every carried provision.
func return_options(estimate: Dictionary) -> Array[Dictionary]:
	var hours:=float(estimate.hours)
	var portions:=int(estimate.portions)
	return [
		{"id":"journey:prepared","name":"备粮返程","hours":hours,"costs":{"ration":portions,"clean_water":portions},"fatigue":5,"seconds":3.0},
		{"id":"journey:water","name":"携水赶路","hours":hours*1.5,"costs":{"clean_water":portions},"fatigue":15,"seconds":4.0},
		{"id":"journey:slow","name":"徒步求援","hours":hours*2.0,"costs":{},"fatigue":25,"seconds":5.0}
	]

func valid() -> bool:
	return base_point.is_finite() and is_finite(hours_per_thousand) and hours_per_thousand>0 and is_finite(minimum_hours) and minimum_hours>0 and is_finite(maximum_hours) and maximum_hours>=minimum_hours and maximum_hours<=12 and is_finite(rescue_hours) and rescue_hours>0 and rescue_hours<=12

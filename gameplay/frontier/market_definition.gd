class_name MarketDefinition
extends Resource
@export var actor_id := ""
@export var region_id := "camp"
@export var position := Vector2(-3210,2200)
@export var service_range := 150.0
@export var initial_stock: Dictionary={}
## The market may offer one town-funded replacement from its live stock.
@export var issue_weapon := ""
@export var replacements: PackedStringArray=[]
@export var ammunition_count := 0
@export var demand: Dictionary={}
@export var equipment_services := true
@export var production_services := true
func valid() -> bool:
	if actor_id.is_empty() or region_id.is_empty() or not position.is_finite() or not is_finite(service_range) or service_range<=0 or initial_stock.is_empty(): return false
	for key in initial_stock:
		if not key is String or not ItemCatalog.default_catalog().definition(key) or not initial_stock[key] is int or initial_stock[key]<1 or initial_stock[key]>999: return false
	if not replacements.is_empty():
		var original:=ItemCatalog.default_catalog().definition(issue_weapon) as EquipmentData
		if not original or original.slot_type!=EquipmentData.SlotType.RIGHT_HAND: return false
		for id in replacements:
			var gear:=ItemCatalog.default_catalog().definition(id) as EquipmentData
			if not gear or gear.slot_type!=original.slot_type or not gear.moveset or not gear.opener() or id==issue_weapon or replacements.count(id)!=1 or not initial_stock.has(id): return false
			var ammo:=gear.opener().ammo_id
			if not ammo.is_empty() and (ammunition_count<1 or ammunition_count>initial_stock.get(ammo,0)): return false
	for key in demand:
		var rule: Variant=demand[key]
		var item:=ItemCatalog.default_catalog().definition(str(key))
		if not item or not rule is Dictionary or not rule.get("target") is int or rule.target<1 or rule.target>99 or not rule.get("premium") is int or rule.premium<1 or rule.premium>=maxi(1,item.sell_price):return false
	return true

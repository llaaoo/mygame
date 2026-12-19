class_name InventoryService
extends RefCounted
## Authoritative instance/container store. Legacy inventories are views over this store.
signal changed
var definitions: Dictionary = {}
var next_uid := 1
var clock_seconds := 0.0
var _containers: Dictionary = {}
var _instances: Dictionary={}
var _locations: Dictionary={}
# Only a paid, unresolved launch can return an arrow. Never persisted.
var _flying: Dictionary={}
var _pending_facts: Array[Dictionary]=[]
var facts: GameplayFacts
var rules: RulesetDefinition
var perk_query: Callable
func perk_value(actor: String,key: String) -> float:
	return float(perk_query.call(actor,key)) if perk_query.is_valid() else 0.0
var _batch_depth := 0
var _dirty := false
func register_definition(item: ItemData) -> void:
	if item and not item.id.is_empty(): definitions[item.id]=item
func ensure_container(id: String,owner: String,kind: String,capacity: int) -> void:
	if _containers.has(id): return
	_containers[id]={"owner":owner,"kind":kind,"capacity":capacity,"revision":0,"items":[],"equipped":{},"region":"","position":[],"attached":true}
func ensure_actor(id: String) -> void:
	ensure_container(id+".pocket",id,"pocket",rules.pocket_capacity if rules else 12)
	ensure_container(id+".pack",id,"pack",rules.pack_capacity if rules else 30)
	ensure_container(id+".gear",id,"gear",9)
func actor_containers(actor: String,pocket_only := false) -> Array[String]:
	var ids: Array[String]=[actor+".pocket"]
	if not pocket_only and _containers.has(actor+".pack") and _containers[actor+".pack"].attached: ids.append(actor+".pack")
	return ids


func has_container(id: String) -> bool:
	return _containers.has(id)


func is_attached(id: String) -> bool:
	return _containers.get(id, {}).get("attached", false)


func container_revision(id: String) -> int:
	return _containers.get(id, {}).get("revision", -1)


func dropped_pack_ids(region: String) -> Array[String]:
	var result: Array[String] = []
	for id: String in _containers:
		var record: Dictionary = _containers[id]
		if record.kind == "pack" and not record.attached and record.region == region:
			result.append(id)
	return result


func dropped_pack_region(id: String) -> String:
	return str(_containers.get(id,{}).get("region",""))

func dropped_pack_position(id: String) -> Vector2:
	var position: Array = _containers.get(id, {}).get("position", [])
	return Vector2(position[0], position[1]) if position.size() == 2 else Vector2.ZERO


func drop_pack(actor: String, region: String, position: Vector2) -> bool:
	var id := actor + ".pack"
	if not is_attached(id) or region.is_empty() or not position.is_finite() or absf(position.x)>100000 or absf(position.y)>100000:
		return false
	var record: Dictionary = _containers[id]
	if record.owner != actor or record.kind != "pack":
		return false
	record.attached = false
	record.region = region
	record.position = [position.x, position.y]
	_touch(id)
	return true


## Water to remove from the pocket before reattaching this actor's dropped pack.
func pack_water_excess(actor: String) -> int:
	var id := actor + ".pack"
	if is_attached(id): return 0
	var packed := count_in(id, "clean_water") + count_in(id, "dirty_water")
	if packed == 0: return 0
	var pocket := count_in(actor + ".pocket", "clean_water") + count_in(actor + ".pocket", "dirty_water")
	var limit := rules.maximum_water if rules else SurvivalCatalog.WATER_CAPACITY
	# A legacy pack may already exceed the limit. Its contents cannot be used until recovered.
	return clampi(packed + pocket - limit, 0, pocket)


func recover_pack(actor: String, id: String) -> bool:
	if id != actor + ".pack" or not has_container(id) or is_attached(id):
		return false
	var record: Dictionary = _containers[id]
	if record.owner != actor or record.kind != "pack" or pack_water_excess(actor) > 0:
		return false
	record.attached = true
	record.region = ""
	record.position = []
	_touch(id)
	return true


func ground_ids(region: String) -> Array[String]:
	var result: Array[String]=[]
	for id: String in _containers:
		var record: Dictionary=_containers[id]
		if record.kind=="cache" and id.begins_with("ground.") and record.region==region and not record.items.is_empty(): result.append(id)
	return result
func ground_position(id: String) -> Vector2:
	var point: Array=_containers.get(id,{}).get("position",[])
	return Vector2(point[0],point[1]) if point.size()==2 else Vector2.INF
func drop_item(actor: String,uid: String,quantity: int,region: String,position: Vector2) -> OperationResult:
	var source:=locate(uid)
	var instance:=_instance(uid)
	var owned:=actor_containers(actor); owned.append(actor+".gear")
	if not instance or source not in owned or quantity<1 or quantity>instance.quantity or region.is_empty() or not position.is_finite() or absf(position.x)>100000 or absf(position.y)>100000: return OperationResult.reject("invalid_drop")
	var destination:=_ground_destination(instance,quantity,region,position)
	if destination.is_empty():return OperationResult.reject("world_capacity")
	var created:=occupied_slots(destination)==0
	var result:=commit(preview(source,destination,uid,quantity))
	if not result.accepted and created: _containers.erase(destination)
	return result
func _ground_destination(instance: ItemInstance,quantity: int,region: String,position: Vector2) -> String:
	var destination:=""
	for id in ground_ids(region):
		if ground_position(id).distance_to(position)<24 and space(id,instance.definition_id,instance.properties)>=quantity: destination=id; break
	if destination.is_empty():
		if _containers.size()>=4096: return ""
		var serial:=next_uid
		while _containers.has("ground.%d"%serial): serial+=1
		next_uid=serial+1
		destination="ground.%d"%serial
		ensure_container(destination,"world","cache",256)
		_containers[destination].region=region
		_containers[destination].position=[position.x,position.y]
	return destination

## A single physical unit leaves its stack on release. An unsplit last unit keeps its UID.
## The transient unit never appears in save data. Landing consumes it exactly once.
func discard_flight(receipt: RefCounted) -> void:
	_flying.erase(receipt)

func land_arrow(receipt: RefCounted,region: String,point: Vector2) -> String:
	var unit:=_flying.get(receipt) as ItemInstance
	if not unit:return ""
	discard_flight(receipt)
	if unit.uid.is_empty() or _instances.has(unit.uid) or region.is_empty() or not point.is_finite() or absf(point.x)>100000 or absf(point.y)>100000:return ""
	var destination:=_ground_destination(unit,1,region,point)
	if destination.is_empty():return ""
	_insert(destination,"arrow",1,unit.uid,unit.properties)
	return destination

func split_stack(actor: String,uid: String,quantity: int) -> OperationResult:
	var source:=locate(uid)
	var instance:=_instance(uid)
	if not instance or source not in actor_containers(actor) or quantity<1 or quantity>=instance.quantity: return OperationResult.reject("invalid_quantity")
	if _containers[source].items.size()>=int(_containers[source].capacity): return OperationResult.reject("capacity")
	var split:=ItemInstance.from_snapshot(instance.snapshot())
	split.uid="item.%d"%next_uid; next_uid+=1
	split.quantity=quantity; instance.quantity-=quantity
	_containers[source].items.append(split)
	_index(source,split); _touch(source)
	var result:=OperationResult.success(quantity)
	result.item_uids=[split.uid]
	return result

func discard_actor_containers(actor: String) -> void:
	for id: String in _containers.keys():
		if _containers[id].owner != actor:
			continue
		for entry: ItemInstance in _containers[id].items:
			_unindex(entry)
		_containers.erase(id)


func swap_slots(id: String, from_index: int, to_index: int) -> void:
	var items: Array = _containers.get(id, {}).get("items", [])
	if from_index == to_index or from_index < 0 or to_index < 0:
		return
	if from_index >= items.size() or to_index >= items.size():
		return
	var original: ItemInstance = items[from_index]
	items[from_index] = items[to_index]
	items[to_index] = original
	_touch(id)


## Exchange two entire stacks without a temporary free slot, splitting or
## merging. Validate both revisions before changing either UID's location.
func swap_carried(actor: String,plan: TransferPlan,other_uid: String) -> OperationResult:
	var pocket:=actor+".pocket"
	var pack:=actor+".pack"
	if not plan or plan.source!=pack or plan.destination!=pocket or not is_attached(pack):return OperationResult.reject("not_owned")
	if plan.source_revision!=container_revision(pack) or plan.destination_revision!=container_revision(pocket):return OperationResult.reject("stale_plan")
	if locate(plan.item_uid)!=pack or locate(other_uid)!=pocket:return OperationResult.reject("not_owned")
	var incoming:=_instance(plan.item_uid)
	var outgoing:=_instance(other_uid)
	if plan.quantity!=incoming.quantity:return OperationResult.reject("invalid_quantity")
	begin_batch()
	_exchange_slots(pack,incoming,pocket,outgoing)
	_touch(pack)
	_touch(pocket)
	_publish("carried_stacks_swapped",actor,{"ready_uid":incoming.uid,"stowed_uid":outgoing.uid})
	end_batch()
	return OperationResult.success(incoming.quantity)

func _exchange_slots(left: String,a: ItemInstance,right: String,b: ItemInstance) -> void:
	var first: Array=_containers[left].items
	var second: Array=_containers[right].items
	first[first.find(a)]=b
	second[second.find(b)]=a
	_index(left,b)
	_index(right,a)

func entries(id: String) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	for item: ItemInstance in _containers.get(id,{}).get("items",[]): result.append(item.snapshot())
	return result
func occupied_slots(id: String) -> int:
	return _containers[id].items.size() if _containers.has(id) else 0
func item(uid: String) -> ItemInstance:
	var value:=_instance(uid)
	return ItemInstance.from_snapshot(value.snapshot()) if value else null
func _instance(uid: String) -> ItemInstance: return _instances.get(uid) as ItemInstance
func locate(uid: String) -> String: return str(_locations.get(uid,""))
func _index(id: String,entry: ItemInstance) -> void:
	_instances[entry.uid]=entry
	_locations[entry.uid]=id
func _unindex(entry: ItemInstance) -> void:
	_instances.erase(entry.uid)
	_locations.erase(entry.uid)
func count_in(id: String,key: String) -> int:
	var count:=0
	for entry: ItemInstance in _containers.get(id,{}).get("items",[]):
		if entry.definition_id==key: count+=entry.quantity
	return count
func count(actor: String,key: String,include_equipped := false,pocket_only := false) -> int:
	var total:=0
	var ids:=actor_containers(actor,pocket_only)
	if include_equipped: ids.append(actor+".gear")
	for id in ids: total+=count_in(id,key)
	return total
func material_amounts(actor: String) -> Dictionary:
	var result: Dictionary={}
	for id in actor_containers(actor):
		for entry: ItemInstance in _containers.get(id,{}).get("items",[]):
			if CastingSupplies.known_item(entry.definition_id): result[entry.definition_id]=int(result.get(entry.definition_id,0))+entry.quantity
	return result
func set_materials(actor: String,amounts: Dictionary) -> void:
	ensure_actor(actor)
	begin_batch()
	for id in [actor+".pocket",actor+".pack"]:
		var remove: Array=[]
		for entry: ItemInstance in _containers[id].items:
			if CastingSupplies.known_item(entry.definition_id): remove.append(entry)
		for entry in remove:
			_containers[id].items.erase(entry)
			_unindex(entry)
		_touch(id)
	for key in amounts:
		if CastingSupplies.known_item(key) and int(amounts[key])>0: receive(actor,key,int(amounts[key]),true)
	end_batch()
func _stack_limit(key: String) -> int:
	var data:=definitions.get(key) as ItemData
	if data and data.use_profile and data.use_profile.kind==ItemUseDefinition.Kind.SPRAY: return 1
	return 1 if data is EquipmentData else maxi(1,data.max_stack) if data and data.stackable else 99 if CastingSupplies.known_item(key) else 1
func space(id: String,key: String,properties: Dictionary = {}) -> int:
	if not _containers.has(id): return 0
	# Keep legacy overflow intact, but do not add to its stacks until it fits.
	if _containers[id].items.size()>int(_containers[id].capacity):return 0
	var limit:=_stack_limit(key)
	var total:=maxi(0,int(_containers[id].capacity)-_containers[id].items.size())*limit
	for entry: ItemInstance in _containers[id].items:
		if entry.definition_id==key and entry.properties==properties: total+=maxi(0,limit-entry.quantity)
	return total
func receive(actor: String,key: String,amount: int,migration := false) -> int:
	if amount<=0 or not definitions.has(key): return 0
	ensure_actor(actor)
	var data:=definitions[key] as ItemData
	var ids: Array[String]=[]
	if data is EquipmentData or not CastingSupplies.known_item(key): ids.append(actor+".pack")
	else: ids=actor_containers(actor)
	if ids==[actor+".pack"] and not _containers[actor+".pack"].attached and not migration: return 0
	if key in ["clean_water","dirty_water"]:
		amount=mini(amount,maxi(0,(rules.maximum_water if rules else 4)-count(actor,"clean_water")-count(actor,"dirty_water")))
	var added:=0
	begin_batch()
	for id in ids:
		var accept:=amount-added if migration else mini(amount-added,space(id,key))
		if accept>0:
			_insert(id,key,accept)
			added+=accept
		if added==amount: break
	end_batch()
	return added
func _insert(id: String,key: String,amount: int,uid := "",properties: Dictionary = {}) -> Array[String]:
	var data:=definitions.get(key) as ItemData
	if properties.is_empty() and data and data.use_profile and data.use_profile.kind==ItemUseDefinition.Kind.SPRAY:
		properties={"doses":data.use_profile.capacity}
	var uids: Array[String]=[]
	var limit:=_stack_limit(key)
	if limit>1:
		for entry: ItemInstance in _containers[id].items:
			if entry.definition_id!=key or entry.properties!=properties: continue
			var add:=mini(amount,maxi(0,limit-entry.quantity))
			entry.quantity+=add
			amount-=add
			if add>0: uids.append(entry.uid)
			if amount<=0: break
	while amount>0:
		var entry:=ItemInstance.new()
		entry.uid=uid if not uid.is_empty() else "item.%d"%next_uid
		if uid.is_empty(): next_uid+=1
		entry.definition_id=key
		entry.quantity=mini(amount,limit)
		entry.properties=properties.duplicate(true)
		_containers[id].items.append(entry)
		_index(id,entry)
		uids.append(entry.uid)
		amount-=entry.quantity
		uid=""
	_touch(id)
	return uids
func with_property(key: String,value: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary]=[]
	for container in _containers:
		for row in entries(container):
			if row.properties.get(key)==value:result.append(row)
	return result
func clean_count(actor: String,key: String,pocket_only := false) -> int:
	var total:=0
	for id in actor_containers(actor,pocket_only):
		for entry: ItemInstance in _containers.get(id,{}).get("items",[]):
			if entry.definition_id==key and not entry.properties.has("stolen_from"):total+=entry.quantity
	return total
## A work quote covers the relevant accessible stacks in payment order.
## Do not let a replacement with the same count satisfy an older quote.
func cost_sources(actor: String,costs: Dictionary) -> Array[Dictionary]:
	var sources: Array[Dictionary]=[]
	if costs.is_empty(): return sources
	for id in actor_containers(actor):
		for entry: ItemInstance in _containers.get(id,{}).get("items",[]):
			if costs.has(entry.definition_id) and not entry.properties.has("stolen_from"):
				sources.append({"container":id,"item":entry.snapshot()})
	return sources

## Resolve a request by type once. An explicit stack must never fall back to another.
func clean_pocket_uid(actor: String,key: String,requested_uid := "") -> String:
	var pocket:=actor+".pocket"
	if not requested_uid.is_empty():
		var entry:=_instance(requested_uid)
		if not entry or locate(requested_uid)!=pocket or entry.definition_id!=key or entry.quantity<=0 or entry.properties.has("stolen_from"): return ""
		return requested_uid
	for entry: ItemInstance in _containers.get(pocket,{}).get("items",[]):
		if entry.definition_id==key and entry.quantity>0 and not entry.properties.has("stolen_from"): return entry.uid
	return ""

func pay_pocket_unit(actor: String,key: String,uid: String) -> bool:
	if uid.is_empty() or clean_pocket_uid(actor,key,uid).is_empty(): return false
	_deduct_quantity(actor+".pocket",_instance(uid),1)
	return true

func _deduct_quantity(id: String,entry: ItemInstance,amount: int) -> void:
	entry.quantity-=amount
	if entry.quantity==0:
		_containers[id].items.erase(entry)
		_unindex(entry)
	_touch(id)

func can_pay(actor: String,costs: Dictionary,pocket_only := false) -> bool:
	for key in costs:
		if int(costs[key])<0 or clean_count(actor,key,pocket_only)<int(costs[key]): return false
	return true
func pay(actor: String,costs: Dictionary,pocket_only := false) -> bool:
	if not can_pay(actor,costs,pocket_only): return false
	begin_batch()
	for key in costs:
		var remaining:=int(costs[key])
		for id in actor_containers(actor,pocket_only):
			for entry: ItemInstance in _containers[id].items.duplicate():
				if entry.definition_id!=key or entry.properties.has("stolen_from"): continue
				var amount:=mini(remaining,entry.quantity)
				_deduct_quantity(id,entry,amount)
				remaining-=amount
				if remaining==0: break
			if remaining==0: break
	end_batch()
	return true
func preview(source: String,destination: String,uid: String,quantity: int,partial := false) -> TransferPlan:
	var plan:=TransferPlan.new()
	plan.source=source; plan.destination=destination; plan.item_uid=uid; plan.quantity=quantity; plan.partial=partial
	plan.source_revision=int(_containers.get(source,{}).get("revision",-1))
	plan.destination_revision=int(_containers.get(destination,{}).get("revision",-1))
	return plan
func commit(plan: TransferPlan,received_annotations: Dictionary={}) -> OperationResult:
	if not plan or plan.source==plan.destination or not _containers.has(plan.source) or not _containers.has(plan.destination): return OperationResult.reject("invalid_container")
	if _containers[plan.source].revision!=plan.source_revision or _containers[plan.destination].revision!=plan.destination_revision: return OperationResult.reject("stale_plan")
	var entry:=_instance(plan.item_uid)
	if not entry or locate(entry.uid)!=plan.source or plan.quantity<=0 or plan.quantity>entry.quantity: return OperationResult.reject("invalid_quantity")
	var properties:=entry.properties.duplicate(true);properties.merge(received_annotations,true)
	var accepted:=mini(plan.quantity,space(plan.destination,entry.definition_id,properties))
	if entry.definition_id in ["clean_water","dirty_water"] and _containers[plan.source].owner!=_containers[plan.destination].owner:
		var owner: String=_containers[plan.destination].owner
		accepted=mini(accepted,maxi(0,(rules.maximum_water if rules else 4)-count(owner,"clean_water")-count(owner,"dirty_water")))
	if accepted<=0 or not plan.partial and accepted!=plan.quantity: return OperationResult.reject("capacity")
	var key:=entry.definition_id
	var source_owner: String=_containers[plan.source].owner
	var uid:=entry.uid if accepted==entry.quantity else ""
	begin_batch()
	entry.quantity-=accepted
	if entry.quantity==0:
		_containers[plan.source].items.erase(entry)
		_unindex(entry)
		for slot in _containers[plan.source].equipped.keys():
			if _containers[plan.source].equipped[slot]==entry.uid: _containers[plan.source].equipped.erase(slot)
	_touch(plan.source)
	var result:=OperationResult.success(accepted)
	result.item_uids=_insert(plan.destination,key,accepted,uid,properties)
	if plan.source.begins_with("ground.") and _containers[plan.source].kind=="cache" and _containers[plan.source].items.is_empty(): _containers.erase(plan.source)
	end_batch()
	_publish("item_transferred",source_owner,{"from":plan.source,"to":plan.destination,"definition":key,"quantity":accepted,"uids":result.item_uids})
	return result
## Simulate all stacks together. Restoring owners one at a time after a
## partial transfer can erase a UID already restored to its original owner.
func return_property(actor: String,owner: String,case_id: String,expected_quantity: int) -> OperationResult:
	var items:=with_property("property_case",case_id)
	if actor==owner or case_id.is_empty() or items.is_empty():return OperationResult.reject("invalid_return")
	var total:=0
	var sources:=actor_containers(actor)
	for row in items:
		if locate(row.uid) not in sources:return OperationResult.reject("inaccessible")
		if row.properties.get("stolen_from")!=owner:return OperationResult.reject("invalid_return")
		total+=int(row.quantity)
	if expected_quantity>0 and total!=expected_quantity:return OperationResult.reject("incomplete")
	var owners: Array[String]=[actor,owner]
	var scratch:=_scratch(owners)
	scratch.begin_batch()
	for row in items:
		var source:=scratch.locate(row.uid)
		var properties: Dictionary=row.properties.duplicate(true)
		properties.erase("property_case")
		properties.erase("stolen_from")
		scratch.set_properties(row.uid,properties)
		var transfer:=scratch.commit(scratch.preview(source,owner+".pack",row.uid,row.quantity))
		if not transfer.accepted:return transfer
	# Keep the exact transfer receipts, including UIDs merged into existing stacks.
	begin_batch()
	_adopt(scratch,owners)
	_pending_facts.append_array(scratch._pending_facts)
	scratch.end_batch(false)
	end_batch()
	return OperationResult.success(items.size())

func exchange(a: String,b: String,costs: Dictionary,returns: Dictionary,return_uid := "") -> OperationResult:
	if a==b or not can_pay(a,costs) or not can_pay(b,returns): return OperationResult.reject("insufficient_items")
	if not return_uid.is_empty():
		var exact:=item(return_uid)
		if not exact or locate(return_uid) not in actor_containers(b) or returns.size()!=1 or not returns.has(exact.definition_id) or int(returns[exact.definition_id])<1 or int(returns[exact.definition_id])>exact.quantity: return OperationResult.reject("not_owned")
	# Simulate both outgoing sides before receiving either side: full containers can swap.
	var scratch:=InventoryService.new()
	scratch.rules=rules; scratch.definitions=definitions
	scratch.restore(snapshot_owners([a,b]))
	var outgoing: Array[Dictionary]=[]
	for pair in [[a,b,costs],[b,a,returns]]:
		for key in pair[2]:
			var remaining:=int(pair[2][key])
			for source in scratch.actor_containers(pair[0]):
				for row in scratch.entries(source):
					if row.definition!=key or row.properties.has("stolen_from"): continue
					if pair[0]==b and not return_uid.is_empty() and row.uid!=return_uid: continue
					var take:=mini(remaining,int(row.quantity))
					if take<=0: continue
					var entry:=scratch._instance(row.uid)
					var uid: String=entry.uid
					if take==entry.quantity:
						scratch._containers[source].items.erase(entry)
						scratch._unindex(entry)
					else:
						entry.quantity-=take
						uid="item.%d"%scratch.next_uid
						scratch.next_uid+=1
					scratch._touch(source)
					outgoing.append({"source":source,"actor":pair[1],"uid":uid,"quantity":take,"key":key,"properties":row.properties})
					remaining-=take
					if remaining==0: break
				if remaining==0: break
	for row in outgoing:
		var destinations: Array[String]=[]
		if definitions[row.key] is EquipmentData:
			if str(row.actor)+".pack" in scratch.actor_containers(row.actor): destinations.append(str(row.actor)+".pack")
		else: destinations=scratch.actor_containers(row.actor)
		var remaining:=int(row.quantity)
		var uid: String=row.uid
		for destination in destinations:
			var accepted:=mini(remaining,scratch.space(destination,row.key,row.properties))
			if row.key in ["clean_water","dirty_water"]: accepted=mini(accepted,maxi(0,(rules.maximum_water if rules else 4)-scratch.count(row.actor,"clean_water")-scratch.count(row.actor,"dirty_water")))
			if accepted>0:
				scratch._insert(destination,row.key,accepted,uid,row.properties)
				uid=""
				remaining-=accepted
			if remaining==0: break
		if remaining>0: return OperationResult.reject("capacity")
	var committed:=scratch.snapshot()
	begin_batch()
	discard_actor_containers(a); discard_actor_containers(b)
	restore_actor(a,committed); restore_actor(b,committed)
	for id in committed.containers: _touch(id)
	for row in outgoing: _publish("item_transferred",_containers[row.source].owner,{"from":row.source,"to_actor":row.actor,"definition":row.key,"quantity":row.quantity,"uid":row.uid})
	_publish("trade_committed",a,{"partner":b,"costs":costs,"returns":returns})
	end_batch()
	return OperationResult.success()
func equipped(actor: String) -> Dictionary:
	return _containers.get(actor+".gear",{}).get("equipped",{}).duplicate()
func equip(actor: String,uid: String) -> OperationResult:
	var entry:=_instance(uid)
	var data:=definitions.get(entry.definition_id) as EquipmentData if entry else null
	var source:=locate(uid)
	if not data or source not in actor_containers(actor): return OperationResult.reject("not_owned")
	var gear:=actor+".gear"
	var old_uid: String=_containers[gear].equipped.get(str(data.slot_type),"")
	begin_batch()
	if not old_uid.is_empty():
		var old:=_instance(old_uid)
		if space(source,old.definition_id)==0 and _containers[source].items.size()>=int(_containers[source].capacity):
			# Incoming item frees its own slot before the displaced one is returned.
			_containers[source].items.erase(entry)
			_containers[gear].items.erase(old)
			_containers[gear].items.append(entry)
			_containers[source].items.append(old)
		else:
			_containers[gear].items.erase(old)
			_containers[source].items.append(old)
			_containers[source].items.erase(entry)
			_containers[gear].items.append(entry)
	else:
		_containers[source].items.erase(entry)
		_containers[gear].items.append(entry)
	_index(gear,entry)
	if not old_uid.is_empty(): _locations[old_uid]=source
	_containers[gear].equipped[str(data.slot_type)]=uid
	_touch(source); _touch(gear)
	end_batch()
	_publish("equipment_changed",actor,{"uid":uid,"slot":data.slot_type})
	return OperationResult.success(1)
func unequip(actor: String,slot: int) -> OperationResult:
	if not is_attached(actor+".pack"): return OperationResult.reject("背包已放下，无法远程收起装备。")
	var gear:=actor+".gear"
	var uid: String=_containers.get(gear,{}).get("equipped",{}).get(str(slot),"")
	if uid.is_empty(): return OperationResult.reject("empty_slot")
	return commit(preview(gear,actor+".pack",uid,1))
func find_owned(actor: String,key: String) -> String:
	for id in actor_containers(actor):
		for entry: ItemInstance in _containers.get(id,{}).get("items",[]):
			if entry.definition_id==key: return entry.uid
	return ""
func weight(actor: String) -> float:
	var total:=0.0
	var ids:=actor_containers(actor)
	ids.append(actor+".gear")
	for id in ids:
		for entry: ItemInstance in _containers.get(id,{}).get("items",[]):
			var data:=definitions.get(entry.definition_id) as ItemData
			if data: total+=data.weight*entry.quantity
	return total
func snapshot() -> Dictionary:
	var saved: Dictionary={}
	for id in _containers:
		var record: Dictionary=_containers[id].duplicate(true)
		record.items=entries(id)
		saved[id]=record
	return {"next_uid":next_uid,"containers":saved}
func restore(data: Dictionary) -> void:
	_flying.clear()
	_containers.clear()
	_instances.clear(); _locations.clear()
	next_uid=int(data.get("next_uid",1))
	for id in data.get("containers",{}):
		var record: Dictionary=data.containers[id].duplicate(true)
		if id.begins_with("ground.") and record.kind=="cache" and record.items.is_empty(): continue
		var instances: Array=[]
		for raw in record.items:
			var entry:=ItemInstance.from_snapshot(raw)
			instances.append(entry)
			_index(id,entry)
		record.items=instances
		_containers[id]=record
func restore_actor(actor: String,data: Dictionary) -> void:
	for id in _containers.keys():
		if _containers[id].owner==actor:
			for entry: ItemInstance in _containers[id].items: _unindex(entry)
			_containers.erase(id)
	for id in data.containers:
		if data.containers[id].owner!=actor: continue
		var record: Dictionary=data.containers[id].duplicate(true)
		var instances: Array=[]
		for raw in record.items:
			var entry:=ItemInstance.from_snapshot(raw)
			instances.append(entry)
			_index(id,entry)
		record.items=instances
		_containers[id]=record
	# Never rewind the allocator: an interrupted operation may have issued IDs.
	next_uid=maxi(next_uid,int(data.next_uid))
func begin_batch() -> void: _batch_depth+=1
func end_batch(publish := true) -> void:
	_batch_depth=maxi(0,_batch_depth-1)
	if _batch_depth==0:
		var notify:=_dirty and publish
		_dirty=false
		if notify:
			var pending:=_pending_facts.duplicate(true)
			_pending_facts.clear()
			for fact in pending:
				if facts: facts.publish(fact.kind,fact.source,fact.data)
			changed.emit()
		elif not publish: _pending_facts.clear()
func _touch(id: String) -> void:
	_containers[id].revision+=1
	_dirty=true
	if _batch_depth==0: end_batch()
static func _valid_location(id: String,c: Dictionary,regions: Dictionary) -> bool:
	# Ground caches keep the normal cache attachment flag. Only dropped
	# backpacks are detached. Both kinds require a real location.
	if c.owner.is_empty():return false
	if c.kind!="cache" and id!=c.owner+"."+c.kind:return false
	if c.kind=="cache" and id in [c.owner+".gear",c.owner+".pocket",c.owner+".pack"]:return false
	if id.begins_with("ground."):
		if c.kind!="cache" or c.owner!="world" or not c.attached:return false
	elif c.attached:
		return c.region.is_empty() and c.position.is_empty()
	elif c.kind!="pack":return false
	if c.region.is_empty() or c.position.size()!=2 or not regions.is_empty() and not regions.has(c.region):return false
	for n in c.position:
		if typeof(n) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(n)) or absf(float(n))>100000:return false
	return true

static func valid_snapshot(data: Variant,regions: Dictionary={}) -> bool:
	if not data is Dictionary or not data.get("next_uid") is int or data.next_uid<1 or data.next_uid>1000000000 or not data.get("containers") is Dictionary or data.containers.size()>4096: return false
	var seen: Dictionary={}
	var highest:=0
	for id in data.containers:
		var c=data.containers[id]
		if not id is String or id.is_empty() or not c is Dictionary or not c.get("owner") is String or c.get("kind","") not in ["pocket","pack","gear","cache"] or not c.get("capacity") is int or c.capacity<1 or c.capacity>100000 or not c.get("items") is Array or c.items.size()>100000 or not c.get("equipped") is Dictionary: return false
		if not c.get("revision") is int or c.revision<0 or not c.get("attached") is bool or not c.get("region") is String or not c.get("position") is Array: return false
		if not _valid_location(id,c,regions):return false
		for raw in c.items:
			if not raw is Dictionary or not raw.get("uid") is String or not raw.uid.begins_with("item.") or not raw.uid.trim_prefix("item.").is_valid_int() or seen.has(raw.uid) or not raw.get("definition") is String or raw.definition.is_empty() or not raw.get("quantity") is int or raw.quantity<1 or raw.quantity>1000000 or not raw.get("properties",{}) is Dictionary: return false
			var instance_properties: Dictionary=raw.get("properties",{})
			if instance_properties.has("harvest"):
				if id!=c.owner+".anatomy" or c.kind!="cache" or raw.quantity!=1 or not HarvestPart.valid(instance_properties.harvest) or instance_properties.harvest.raw_item!=raw.definition: return false
			if instance_properties.has("upgrade_path") and (not instance_properties.upgrade_path is String or not EquipmentRefit.definition(instance_properties.upgrade_path)):return false
			if instance_properties.has("upgrade_level") and (not instance_properties.upgrade_level is int or instance_properties.upgrade_level<0 or instance_properties.upgrade_level>3): return false
			var number:=int(raw.uid.trim_prefix("item."))
			if number<1: return false
			highest=maxi(highest,number)
			seen[raw.uid]=id
		var used: Dictionary={}
		for slot in c.equipped:
			var uid=c.equipped[slot]
			if c.kind!="gear" or not slot is String or not slot.is_valid_int() or int(slot)<0 or int(slot)>8 or not uid is String or seen.get(uid,"")!=id or used.has(uid): return false
			used[uid]=true
	return data.next_uid>highest
func receive_into(id: String,key: String,amount: int,migration := false) -> int:
	if not _containers.has(id) or not definitions.has(key) or amount<=0: return 0
	var accepted:=amount if migration else mini(amount,space(id,key))
	if accepted>0: _insert(id,key,accepted)
	return accepted
func remove_from(id: String,key: String,amount: int) -> int:
	if amount<=0 or not _containers.has(id): return 0
	var removed:=0
	begin_batch()
	for entry: ItemInstance in _containers[id].items.duplicate():
		if entry.definition_id!=key: continue
		var taken:=mini(amount-removed,entry.quantity)
		entry.quantity-=taken; removed+=taken
		if entry.quantity==0:
			_containers[id].items.erase(entry)
			_unindex(entry)
		_touch(id)
		if removed==amount: break
	end_batch()
	return removed

func snapshot_owners(owners: Array) -> Dictionary:
	var saved: Dictionary={}
	for id in _containers:
		if _containers[id].owner not in owners: continue
		var record: Dictionary=_containers[id].duplicate(true)
		record.items=entries(id)
		saved[id]=record
	return {"next_uid":next_uid,"containers":saved}
func _publish(kind: String,source: String,data: Dictionary) -> void:
	if _batch_depth>0: _pending_facts.append({"kind":kind,"source":source,"data":data.duplicate(true)})
	elif facts: facts.publish(kind,source,data)

func valid_definitions(data: Dictionary) -> bool:
	if not valid_snapshot(data): return false
	for container in data.containers.values():
		var slots: Dictionary={}
		for row in container.items:
			var definition:=definitions.get(row.definition) as ItemData
			if not definition or row.quantity>_stack_limit(row.definition): return false
			var props: Dictionary=row.get("properties",{})
			if props.has("upgrade_level") and not definition is EquipmentData: return false
			if props.has("upgrade_path") and (not definition is EquipmentData or not EquipmentRefit.definition(props.upgrade_path).supports(definition)):return false
			if definition.use_profile and definition.use_profile.kind==ItemUseDefinition.Kind.SPRAY:
				if not props.get("doses") is int or props.doses<1 or props.doses>definition.use_profile.capacity: return false
			if props.has("coating"):
				var state=props.coating
				if not definition is EquipmentData or not state is Dictionary: return false
				var material:=definitions.get(state.get("id","")) as ItemData
				if not material or not material.use_profile or material.use_profile.kind!=ItemUseDefinition.Kind.COATING: return false
				if typeof(state.get("expires_at")) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(state.expires_at)) or state.expires_at<0: return false
			if container.kind=="gear":
				if not definition is EquipmentData or container.equipped.get(str(definition.slot_type),"")!=row.uid: return false
				slots[str(definition.slot_type)]=row.uid
		if container.kind == "gear" and slots != container.equipped:
			return false
	return true

func ready_uid(actor: String,key: String) -> String:
	for row in entries(actor+".pocket"):
		if row.definition==key and int(row.properties.get("doses",1))>0: return row.uid
	return ""
func spend_instance(actor: String,uid: String,property: String,amount: int,revision := -1) -> bool:
	var source:=locate(uid)
	var entry:=_instance(uid)
	if not entry or source!=actor+".pocket" or amount<=0 or revision>=0 and _containers[source].revision!=revision: return false
	var value:=entry.quantity if property=="quantity" else int(entry.properties.get(property,0))
	if value<amount: return false
	if property=="quantity": entry.quantity-=amount
	elif property=="doses": entry.properties.doses=value-amount
	else: return false
	if value==amount:
		_containers[source].items.erase(entry)
		_unindex(entry)
	_touch(source)
	_publish("item_used",actor,{"uid":uid,"property":property,"amount":amount})
	return true
func set_properties(uid: String,properties: Dictionary) -> bool:
	var entry:=_instance(uid)
	if not entry: return false
	entry.properties=properties.duplicate(true)
	_touch(locate(uid))
	return true
func coating(uid: String) -> ItemUseDefinition:
	var entry:=_instance(uid)
	if not entry: return null
	var state: Dictionary=entry.properties.get("coating",{})
	if float(state.get("expires_at",0))<=clock_seconds: return null
	var definition:=definitions.get(state.get("id","")) as ItemData
	return definition.use_profile if definition else null

func coating_state(uid: String) -> Dictionary:
	var entry:=item(uid)
	return entry.properties.get("coating",{}).duplicate(true) if entry and coating(uid) else {}

## Validate all costs before publishing either the arrow or the consumed coating.
func commit_weapon_release(actor: String,uid: String,ammo_uid: String,expected: Dictionary,consume: bool,ammo_id := "",released: RefCounted=null) -> bool:
	if str(equipped(actor).get(str(EquipmentData.SlotType.RIGHT_HAND),""))!=uid: return false
	if not expected.is_empty() and coating_state(uid)!=expected: return false
	if consume and expected.is_empty(): return false
	if ammo_uid.is_empty()!=ammo_id.is_empty():return false
	if not ammo_uid.is_empty():
		var ammo:=item(ammo_uid)
		if not ammo or locate(ammo_uid)!=actor+".pocket" or ammo.quantity<1 or ammo.definition_id!=ammo_id: return false
		if released and ammo_id=="arrow":
			if _flying.has(released):return false
			if ammo.quantity>1:
				ammo.uid="item.%d"%next_uid
				next_uid+=1
			ammo.quantity=1
			_flying[released]=ammo
	begin_batch()
	if not ammo_uid.is_empty(): spend_instance(actor,ammo_uid,"quantity",1)
	if consume:
		var props:=item(uid).properties.duplicate(true)
		props.erase("coating")
		set_properties(uid,props)
		_publish("enchantment_released",actor,{"weapon_uid":uid,"coating":expected.id})
	end_batch()
	return true
func state_text(uid: String) -> String:
	var owned:=item(uid)
	var legal:="他人财物 · 先归还/赔偿 · " if owned and owned.properties.has("stolen_from") else ""
	var entry:=_instance(uid)
	if not entry: return ""
	if entry.properties.has("doses"): return legal+"剩余%d剂"%int(entry.properties.doses)
	var upgrade:=legal+"强化 +%d"%int(entry.properties.upgrade_level) if entry.properties.has("upgrade_level") else legal
	var active:=coating(uid)
	if active:
		var definition:=definitions.get(active.id) as ItemData
		return upgrade+(" · " if not upgrade.is_empty() else "")+"%s · 剩余%.0f秒"%[definition.display_name if definition else "涂层",float(entry.properties.coating.expires_at)-clock_seconds]
	return upgrade

## Exact exchanges use the two existing slots. Accompanying ammunition must
## fit the pocket in the same transaction, even when both packs are full.
func trade_worn(actor: String,partner: String,worn: String,stock: String,ammo_count: int,apply: bool) -> OperationResult:
	var current:=equipment_definition(worn)
	var incoming:=equipment_definition(stock)
	if actor==partner or not current or not incoming or current.slot_type!=incoming.slot_type: return OperationResult.reject("not_owned")
	var gear:=actor+".gear"
	var source:=locate(stock)
	if equipped(actor).get(str(current.slot_type))!=worn or locate(worn)!=gear or source!=partner+".pack" or not is_attached(source): return OperationResult.reject("not_owned")
	for uid in [stock,worn]:
		if item(uid).properties.has("stolen_from"): return OperationResult.reject("赃物不可交易，先归还或赔偿")
	var scratch:=_scratch([actor,partner])
	var old:=scratch._instance(worn)
	var new_item:=scratch._instance(stock)
	scratch._exchange_slots(source,new_item,gear,old)
	scratch._containers[gear].equipped[str(current.slot_type)]=stock
	var ammo:=incoming.opener().ammo_id if incoming.opener() else ""
	if ammo_count<0 or (ammo_count>0 and ammo.is_empty()): return OperationResult.reject("invalid_quantity")
	var needed:=ammo_count
	for container in scratch.actor_containers(partner):
		for row in scratch.entries(container):
			if needed==0: break
			if row.definition!=ammo or row.properties.has("stolen_from"): continue
			var transfer:=scratch.commit(scratch.preview(container,actor+".pocket",row.uid,mini(needed,row.quantity)))
			if not transfer.accepted: return transfer
			needed-=transfer.moved
	if needed>0: return OperationResult.reject("店里的弹药不足。")
	if apply:
		_adopt(scratch,[actor,partner])
		_publish("trade_committed",actor,{"partner":partner,"given_uid":worn,"received_uid":stock,"ammunition":ammo_count})
		_publish("equipment_changed",actor,{"uid":stock,"slot":current.slot_type})
	return OperationResult.success(1)

## A specific instance changes owner, including its coating, doses and upgrade level.
## Work on a private inventory first; observers see only the final atomic state.
func preview_trade_instance(buyer: String,seller: String,uid: String,quantity: int,price: int) -> OperationResult:
	return _trade_instance(buyer,seller,uid,quantity,price,false)
func trade_instance(buyer: String,seller: String,uid: String,quantity: int,price: int) -> OperationResult:
	return _trade_instance(buyer,seller,uid,quantity,price,true)
func _trade_instance(buyer: String,seller: String,uid: String,quantity: int,price: int,commit_result: bool) -> OperationResult:
	var entry:=item(uid)
	if entry and entry.properties.has("stolen_from"):return OperationResult.reject("赃物不可交易，先归还或赔偿")
	if buyer==seller or not entry or quantity<=0 or quantity>entry.quantity or price<0 or locate(uid) not in actor_containers(seller): return OperationResult.reject("not_owned")
	if count(buyer,"coin")<price: return OperationResult.reject("currency")
	var scratch:=_scratch([buyer,seller])
	var result:=scratch.exchange(buyer,seller,{"coin":price} if price>0 else {},{entry.definition_id:quantity},uid)
	if not result.accepted: return result
	if commit_result:
		_adopt(scratch,[buyer,seller])
		_publish("trade_committed",buyer,{"partner":seller,"uid":uid,"quantity":quantity,"price":price})
	return OperationResult.success(quantity)

func preview_craft(actor: String,costs: Dictionary,outputs: Dictionary) -> OperationResult:
	return _craft(actor,costs,outputs,false)
func preview_receive(actor: String,outputs: Dictionary) -> OperationResult:
	if not has_container(actor+".pack") or outputs.is_empty(): return OperationResult.reject("invalid_output")
	return _try_outputs(_scratch([actor]),actor,outputs)
func _try_outputs(scratch: InventoryService,actor: String,outputs: Dictionary) -> OperationResult:
	for key in outputs:
		if not key is String or not definitions.has(key) or not outputs[key] is int or outputs[key]<1 or outputs[key]>999: return OperationResult.reject("invalid_output")
		if scratch.receive(actor,key,outputs[key])!=outputs[key]: return OperationResult.reject("capacity")
	return OperationResult.success()
func craft_batch(actor: String,costs: Dictionary,outputs: Dictionary) -> OperationResult:
	return _craft(actor,costs,outputs,true)
func _craft(actor: String,costs: Dictionary,outputs: Dictionary,commit_result: bool) -> OperationResult:
	if not has_container(actor+".pack") or costs.is_empty() or outputs.is_empty(): return OperationResult.reject("invalid_recipe")
	for group in [costs,outputs]:
		for key in group:
			if not key is String or not definitions.has(key) or not group[key] is int or group[key]<1 or group[key]>999: return OperationResult.reject("invalid_recipe")
	var scratch:=_scratch([actor])
	if not scratch.pay(actor,costs): return OperationResult.reject("materials")
	var result:=_try_outputs(scratch,actor,outputs)
	if not result.accepted: return result
	if commit_result:
		_adopt(scratch,[actor])
		_publish("craft_committed",actor,{"inputs":costs.duplicate(),"outputs":outputs.duplicate()})
	return OperationResult.success()

func dismantle_instance(actor: String,uid: String,apply := true) -> OperationResult:
	var entry:=item(uid)
	if entry and entry.properties.has("stolen_from"):return OperationResult.reject("先解决物品归属")
	if not entry or not definitions.get(entry.definition_id) is EquipmentData or locate(uid) not in actor_containers(actor): return OperationResult.reject("unequip_first")
	var scratch:=_scratch([actor])
	var source:=scratch.locate(uid)
	var actual:=scratch._instance(uid)
	scratch._containers[source].items.erase(actual); scratch._unindex(actual); scratch._touch(source)
	var amount:=dismantle_yield(actor,uid)
	if scratch.receive(actor,"metal_scrap",amount)!=amount: return OperationResult.reject("capacity")
	if apply:
		_adopt(scratch,[actor])
		_publish("equipment_dismantled",actor,{"uid":uid,"scrap":amount})
	return OperationResult.success(amount)

func anatomy_outputs(actor: String,part: Dictionary) -> Dictionary:
	var result: Dictionary=part.outputs.duplicate(true)
	var bonus:=clampi(int(perk_value(actor,"harvest.anatomy")),0,1)
	for key in result: result[key]=int(result[key])+bonus
	return result

func process_anatomy(actor: String,owner_id: String,uid: String,commit_result := true) -> OperationResult:
	var source:=owner_id+".anatomy"
	var entry:=item(uid)
	if actor==owner_id or not entry or locate(uid)!=source or not has_container(source) or _containers[source].owner!=owner_id or entry.quantity!=1: return OperationResult.reject("source")
	var part: Variant=entry.properties.get("harvest")
	if not HarvestPart.valid(part) or part.raw_item!=entry.definition_id: return OperationResult.reject("part")
	var scratch:=_scratch([actor,owner_id])
	var raw:=scratch._instance(uid)
	scratch._containers[source].items.erase(raw);scratch._unindex(raw);scratch._touch(source)
	var amount:=0
	var outputs:=anatomy_outputs(actor,part)
	for key in outputs:
		if scratch.receive(actor,key,int(outputs[key]))!=int(outputs[key]): return OperationResult.reject("capacity")
		amount+=int(outputs[key])
	if commit_result:
		_adopt(scratch,[actor,owner_id])
		_publish("corpse_harvested",actor,{"corpse":owner_id,"part":part.id,"skill":part.skill,"raw_uid":uid,"family":uid,"outputs":outputs})
	return OperationResult.success(amount)

func upgrade_instance(actor: String,uid: String,path := "") -> OperationResult:
	return refit_instance(actor,uid,path,"",{},true)

## A reservation protects ingredients for a known recipe during this job only.
## Count clean, accessible supplies without moving anything at preview time.
func refit_materials(actor: String,uid: String,path: String,reserve: Dictionary) -> Dictionary:
	var costs:=upgrade_cost(actor,uid,path)
	var own: Dictionary={}
	var buy: Dictionary={}
	for key: String in costs:
		if key=="coin":continue
		var available:=maxi(0,clean_count(actor,key)-int(reserve.get(key,0)))
		var count:=mini(int(costs[key]),available)
		if count>0:own[key]=count
		if count<costs[key]:buy[key]=int(costs[key])-count
	return {"costs":costs,"own":own,"buy":buy}

## Only missing material can be bought, and only at an explicitly quoted unit price.
## Use it directly at the bench. No intermediate player slots or partial purchases.
func refit_instance(actor: String,uid: String,path: String,supplier: String,prices: Dictionary,apply: bool,reserve: Dictionary={}) -> OperationResult:
	var entry:=item(uid)
	if entry and entry.properties.has("stolen_from"):return OperationResult.reject("先解决物品归属")
	if not entry or not definitions.get(entry.definition_id) is EquipmentData:return OperationResult.reject("not_owned")
	var slot:=str((definitions[entry.definition_id] as EquipmentData).slot_type)
	var worn: bool=locate(uid)==actor+".gear" and equipped(actor).get(slot)==uid
	if not worn and locate(uid) not in actor_containers(actor):return OperationResult.reject("not_owned")
	var level:=clampi(int(entry.properties.get("upgrade_level",0)),0,3)
	var chosen:=path if not path.is_empty() else str(entry.properties.get("upgrade_path","balanced"))
	var refit:=EquipmentRefit.definition(chosen)
	if not refit or not refit.supports(definitions[entry.definition_id] as EquipmentData):return OperationResult.reject("此装备不适用该整修方向")
	if level>0 and chosen!=str(entry.properties.get("upgrade_path","balanced")):return OperationResult.reject("整修方向已固定")
	if level>=3: return OperationResult.reject("maximum_level")
	if reserve.has("coin") or not can_pay(actor,reserve):return OperationResult.reject("materials")
	var pack:=refit_materials(actor,uid,chosen,reserve)
	var costs: Dictionary=pack.costs
	var own: Dictionary=pack.own
	var supplied: Dictionary=pack.buy
	var purchase:=0
	if supplied.size()!=prices.size():return OperationResult.reject("stale_plan" if not prices.is_empty() else "materials")
	for key: String in supplied:
		if supplier.is_empty() or supplier==actor or not prices.get(key) is int or prices[key]<=0:
			return OperationResult.reject("materials")
		purchase+=int(supplied[key])*int(prices[key])
	own.coin=int(costs.coin)+purchase
	var owners: Array[String]=[actor]
	if not supplied.is_empty():owners.append(supplier)
	var scratch:=_scratch(owners)
	if not scratch.pay(actor,own):return OperationResult.reject("materials")
	if not supplied.is_empty():
		if not scratch.pay(supplier,supplied):return OperationResult.reject("店家备料不足。")
		if scratch.receive(supplier,"coin",purchase)!=purchase:return OperationResult.reject("payment_capacity")
	if not apply:return OperationResult.success(level+1)
	var properties:=entry.properties.duplicate(true)
	properties.upgrade_level=level+1
	properties.upgrade_path=chosen
	scratch.set_properties(uid,properties)
	begin_batch()
	_adopt(scratch,owners)
	_publish("equipment_upgraded",actor,{"uid":uid,"level":level+1,"path":chosen,"costs":costs,"supplied":supplied,"supplier":supplier if purchase>0 else "","purchase":purchase})
	end_batch()
	return OperationResult.success(level+1)

func equipment_definition(uid: String) -> EquipmentData:
	var entry:=item(uid)
	var definition:=definitions.get(entry.definition_id) as EquipmentData if entry else null
	if not definition: return null
	var level:=clampi(int(entry.properties.get("upgrade_level",0)),0,3)
	return _refitted(definition,level,str(entry.properties.get("upgrade_path","balanced")))

func next_refit(uid: String,path: String) -> EquipmentData:
	var entry:=item(uid)
	var definition:=definitions.get(entry.definition_id) as EquipmentData if entry else null
	var choice:=EquipmentRefit.definition(path)
	if not definition or not choice or not choice.supports(definition):return null
	var level:=int(entry.properties.get("upgrade_level",0))
	if level>=3 or level>0 and path!=str(entry.properties.get("upgrade_path","balanced")):return null
	return _refitted(definition,level+1,path)

func _refitted(definition: EquipmentData,level: int,path_id: String) -> EquipmentData:
	if level==0:return definition
	# Upgrades change instance-derived stats, never shared moveset/affix definitions.
	var copy:=definition.duplicate() as EquipmentData
	copy.stat_modifiers=definition.stat_modifiers.duplicate(true)
	copy.combat_modifiers=definition.combat_modifiers.duplicate(true)
	copy.display_name+=" +%d"%level
	var path:=EquipmentRefit.definition(path_id)
	if path and path.id!="balanced":
		copy.display_name+=" · "+path.title
		for key in path.stat_per_level:copy.stat_modifiers[key]=float(copy.stat_modifiers.get(key,0))+level*float(path.stat_per_level[key])
		for key in path.combat_per_level:copy.combat_modifiers[key]=float(copy.combat_modifiers.get(key,0))+level*float(path.combat_per_level[key])
	else:
		var key:="attack_damage" if copy.slot_type==EquipmentData.SlotType.RIGHT_HAND else "max_hp"
		copy.stat_modifiers[key]=float(copy.stat_modifiers.get(key,0))+level*(1 if key=="attack_damage" else 4)
	return copy

func _scratch(owners: Array) -> InventoryService:
	var scratch:=InventoryService.new()
	scratch.rules=rules; scratch.definitions=definitions
	scratch.restore(snapshot_owners(owners))
	return scratch

func _adopt(scratch: InventoryService,owners: Array) -> void:
	var committed:=scratch.snapshot()
	begin_batch()
	for owner_id: String in owners: discard_actor_containers(owner_id)
	for owner_id: String in owners: restore_actor(owner_id,committed)
	for container_id in committed.containers: _touch(container_id)
	end_batch()

func dismantle_yield(actor: String,uid: String) -> int:
	var entry:=item(uid)
	return 2+clampi(int(entry.properties.get("upgrade_level",0)),0,3)+clampi(int(perk_value(actor,"salvage.scrap")),0,2) if entry else 0
func upgrade_cost(actor: String,uid: String,path := "") -> Dictionary:
	var entry:=item(uid)
	var level:=clampi(int(entry.properties.get("upgrade_level",0)),0,3) if entry else 0
	var result: Dictionary={"coin":maxi(1,5*(level+1)-clampi(int(perk_value(actor,"upgrade.coin_discount")),0,2)),"metal_scrap":2*(level+1)}
	var refit:=EquipmentRefit.definition(path if not path.is_empty() else str(entry.properties.get("upgrade_path","balanced")) if entry else "balanced")
	if refit:
		for key in refit.extra_costs:result[key]=int(result.get(key,0))+int(refit.extra_costs[key])
	return result

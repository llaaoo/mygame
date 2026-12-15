class_name GrayriverStories
extends RefCounted
## Named people retain their actual stock; diplomacy never awards their equipment.
const Prison:=preload("res://gameplay/frontier/prison_reckoning.gd")
const KEEPER := "river.enemy.camp.bridge_keeper"
const BRIDGE := "river.bridge_settled"
const PEOPLE := {
 KEEPER:{"key":"bridge","claim":BRIDGE,"title":"与旧驿路上的洛恩交涉，或结束冲突","region":"camp"},
 "river.enemy.river_mine.quartermaster":{"key":"mine","claim":"river.mine_settled","title":"处理运料官的欠货","region":"river_mine"},
 Prison.VETERAN:{"key":"veteran","claim":Prison.DUTY,"title":"结束老兵的守岗","region":"river_prison"}}
var game: GrayriverGame
var actors: Dictionary = {}
func _init(owner_game: GrayriverGame) -> void: game=owner_game
## The original settlement and the actor's later fate are different facts.
## A loaded game can have a settlement without ever recording its method.
func story_stage(thread: String) -> String:
 if thread=="pump_shifts":
  if game.progress.claims.has("demo.water_restored"): return "restore"
  if game.progress.claims.has("demo.pressure_contained"): return "contain"
  if game.progress.claims.has("demo.cistern.shift"): return "debate"
  if game.progress.claims.has("demo.bell.receipt") or game.progress.claims.has("demo.cistern.entry") or game.progress.claims.has("demo.wateryard.sign"): return "lead"
  return ""
 if thread=="mine_supply":
  if not game.progress.claims.has("river.mine_settled"): return "lead"
  var receipt: Variant=game.progress.choices.get("river.mine_settled","")
  return receipt if receipt in ["recovered","empty"] else "closed"
 if thread!="road_grain": return ""
 var progress:=game.progress
 var settled:=progress.claims.has(BRIDGE)
 var method: Variant=progress.choices.get(BRIDGE,"") if settled else ""
 var past_combat: bool=progress.claims.has(KEEPER) and progress.choices.get("river.rehearsal","")!="yes"
 if method=="combat" or past_combat or progress.loot_records.has(KEEPER) or game.session.actor_records.get(KEEPER,{}).get("dead",false):
  return "death"
 # A bystander's hit can break the AI's truce. Only an explicit personal
 # hostility means a quarrel with the traveler, not default faction enmity.
 if game.session.relations.personal_attitude(KEEPER,"player")=="hostile": return "conflict"
 if not settled: return "waiting"
 return method if method in ["food","evidence"] else "unknown"

func road_record() -> String:
 var stage:=story_stage("road_grain")
 if stage=="waiting" and game.progress.claims.has("river.caravan_manifest"):
  return "运料单在手。洛恩在翻车处东北，靠南边的空粮袋接近他，避开北面的追猎者。"
 var result: String={
  "food":"洛恩收下一份烤饼，答应放行。巡路队的欠粮仍挂在镇里的账上。",
  "evidence":"洛恩认出了车夫的押记，未收口粮就让开了路。运料单仍可向索砾作证。",
  "death":"洛恩死在旧驿路上。巡路队的欠粮无人签收。",
  "conflict":"洛恩已与你敌对。别把上一次谈话当作通行保证。",
  "unknown":"旧驿路的拦路纠纷已了。没有留下当时的交涉细节。",
  "waiting":"沿镇东北的驿路找翻车处，运料单压在车北的空粮袋旁。"
 }[stage]
 if game.progress.claims.has(BRIDGE) and not game.progress.claims.has("river.caravan_manifest"):
  result+=" 回头找运料单，驿站还要核对货物。"
 return result

func objective(id: String) -> Dictionary:
 for actor_id in PEOPLE:
  var person: Dictionary=PEOPLE[actor_id]
  if person.claim!=id: continue
  var region:=game.catalog.regions[person.region] as ExplorationRegionData
  for encounter in region.encounters:
   if "river.enemy."+encounter.persistent_id==actor_id:
    return {"title":person.title,"region":person.region,"position":encounter.pos,"known":game.guidance.known(person.region,encounter.pos)}
 return {}
func mount(enemy: Enemy) -> void:
 var id:=str(enemy.get_meta("frontier_claim",""))
 if not PEOPLE.has(id) or game.practice_active or game.progress.choices.get("river.rehearsal","")=="yes": return
 actors[id]=enemy
 var state: Dictionary=game.progress.story_actors.get(id,{})
 if not game.session.actor_records.has(id): enemy.story_truce=state.get("attitude","watching")!="hostile"
 enemy.set_meta("story_loot_eligible",true)
 if state.has("materials") and not enemy.actor_context.restored_inventory:
  enemy.skill_manager.combinations.supplies.amounts=state.materials.duplicate()
  enemy.health_component.hp=clampi(int(state.hp),1,enemy.health_component.max_hp)
 if game.progress.claims.has(PEOPLE[id].claim):
  enemy.rewards_enabled=false
  if enemy.story_truce: game.active_enemies.erase(enemy)
 enemy.actor_context.reward_eligible=enemy.rewards_enabled
func sync() -> void:
 for id in actors:
  if not is_instance_valid(actors[id]): continue
  var enemy:=actors[id] as Enemy
  if not is_instance_valid(enemy) or enemy.is_queued_for_deletion() or enemy.health_component.is_dead: continue
  var state: Dictionary=game.progress.story_actors.get(id,{})
  state["attitude"]="peaceful" if game.progress.claims.has(PEOPLE[id].claim) and enemy.story_truce else "watching" if enemy.story_truce else "hostile"
  state["materials"]=GrayriverLoot.snapshot(enemy).materials
  state["hp"]=enemy.health_component.hp
  game.progress.story_actors[id]=state
func _near(enemy: Enemy) -> bool:
 return not game._switching and is_instance_valid(enemy) and not enemy.is_queued_for_deletion() and enemy.can_see(game.player) and not enemy.health_component.is_dead and not game.player.health_component.is_dead and enemy.get_parent()==game.region_root and enemy.global_position.distance_to(game.player.global_position)<PlayerInputController.INTERACT_RANGE
func _keeper_dialogue(enemy: Enemy,settled: bool) -> String:
 if not enemy.story_truce: return "洛恩正与人交战，先退到安全的地方。"
 if not settled:
  var request:="洛恩把盾抵在路中。「巡路队两周没领粮了。镇里说车翻了，我只认车夫的押记。西南边翻车处，找得到运料单就拿来。要是赶路，给下一班留一份烤饼也行。」"
  var proof:="运料单在手，出示后仍可保留。" if game.progress.claims.has("river.caravan_manifest") else "还没找到运料单。"
  return request+"\n\n"+proof+" 可交付烤饼 %d 份。"%game.session.inventory.clean_count("player","ration")
 match story_stage("road_grain"):
  "food": return road_record()+"\n「这份我带给换班的人。跟苇娘说，别再等到灯油烧干了。」"
  "evidence": return road_record()+"\n「这道歪钩是车夫的押记。跟苇娘说，欠粮那一行先别划。」"
 return road_record()

func inspect(enemy: Enemy) -> bool:
 var id:=str(enemy.get_meta("frontier_claim",""))
 if not PEOPLE.has(id) or not _near(enemy) or game.practice_active or not enemy.has_meta("story_loot_eligible"): return false
 var person: Dictionary=PEOPLE[id]
 var settled:=game.progress.claims.has(person.claim)
 var carried:=GrayriverLoot.snapshot(enemy)
 var text: String
 match person.key:
  "bridge": text=_keeper_dialogue(enemy,settled)
  "mine":
   text="「账上的事清了。还有余砂的话，两份烤饼换一袋。」" if settled else "芮克攥着袋口。「拿矿工的账来，有剩的我就还一袋晶砂。另一袋是我的工钱，两份烤饼换。矛和甲不在货单里。」"
  "veteran":
   text=Prison.dialogue(self,enemy)
 var kit:=PackedStringArray()
 var goods:=PackedStringArray()
 for item_id in carried.equipment: kit.append(game.catalog.equipment[item_id].display_name)
 for item_id in carried.materials: goods.append("%s ×%d"%[game.survival.supplies.title(item_id),carried.materials[item_id]])
 if not kit.is_empty(): text+="\n\n穿戴　"+" · ".join(kit)
 if not goods.is_empty(): text+="\n随身　"+" · ".join(goods)
 text+="\n生命　%d/%d　攻击会打破停战。交涉后装备仍归本人。"%[enemy.health_component.hp,enemy.health_component.max_hp]
 var buttons: Array[Dictionary]=[]
 if not settled and (id!=KEEPER or enemy.story_truce):
  match person.key:
   "bridge":
    buttons.append({"title":"出示翻车运料单","disabled":not game.progress.claims.has("river.caravan_manifest"),"callback":act.bind(enemy,"evidence")})
    buttons.append({"title":"交出一份烤饼","disabled":not game.survival.supplies.can_pay({"ration":1}),"callback":act.bind(enemy,"food")})
   "mine": buttons.append({"title":"出示欠货账，确认剩余欠货","disabled":not game.progress.claims.has("river.quartermaster_note"),"callback":act.bind(enemy,"evidence")})
   "veteran":
    if enemy.story_truce:
     buttons.append({"title":"出示档案窖名册","disabled":not game.progress.claims.has("river.dossier"),"callback":act.bind(enemy,"evidence")})
     buttons.append({"title":"对照巡哨名册与回执","disabled":not Prison.witnesses(game.progress),"callback":act.bind(enemy,"testimony")})
    if not enemy.story_truce or enemy.health_component.hp<=enemy.health_component.max_hp*.35:
     buttons.append({"title":"接受认输，停止交战","disabled":enemy.health_component.hp>enemy.health_component.max_hp*.35,"callback":act.bind(enemy,"surrender")})
 if id==Prison.VETERAN and enemy.story_truce and Prison.can_close(game.progress):
  buttons.append({"title":"请赫铎停下风箱","callback":act.bind(enemy,"damper")})
 if person.key=="mine": buttons.append({"title":"两份烤饼换一份晶砂","disabled":not game.survival.supplies.can_pay({"ration":2}) or not enemy.skill_manager.combinations.supplies.can_pay({"crystal":1}),"callback":act.bind(enemy,"trade")})
 buttons.append({"title":"离开","callback":game.ui.close_modal})
 if enemy.story_truce: buttons.append({"title":"结束停战，准备交战","callback":act.bind(enemy,"fight")})
 game.ui.show_panel(enemy.enemy_name+" · 交涉",text,buttons)
 return true
func act(enemy: Enemy, method: String) -> bool:
 if not _near(enemy) or game.practice_active or game.progress.choices.get("river.rehearsal","")=="yes": return false
 var id:=str(enemy.get_meta("frontier_claim",""))
 if not PEOPLE.has(id) or not enemy.has_meta("story_loot_eligible"): return false
 var person: Dictionary=PEOPLE[id]
 if id==KEEPER and not enemy.story_truce: return false
 if id==Prison.VETERAN and not enemy.story_truce and method!="surrender": return false
 if method=="damper" and id==Prison.VETERAN:
  if not Prison.can_close(game.progress): return false
  var lord:=game.session.actor_for_id(Prison.LORD) as Boss
  if not is_instance_valid(lord) or lord.health_component.is_dead: return false
  if not game.progress.claim(Prison.DAMPER,"炉场停风","赫铎卸下拉索，领主唤火的前兆变长。避开地上的火圈。",[],[]): return false
  Prison.configure(lord)
  game.progress_service.changed.emit()
  game._save_progress()
  inspect(enemy)
  return true
 if method=="fight":
  if not enemy.story_truce: return false
  enemy.story_truce=false
  if not game.active_enemies.has(enemy): game.active_enemies.append(enemy)
  game.progress.cleared.erase(game.region_id)
  sync()
  game.session.relations.set_attitude(id,"player","hostile")
  game.ui.close_modal()
  game._save_progress()
  return true
 var settled:=game.progress.claims.has(person.claim)
 if settled and method!="trade": return false
 var costs: Dictionary={}
 var reward: Dictionary={}
 if method=="evidence":
  var clue: String={"bridge":"river.caravan_manifest","mine":"river.quartermaster_note","veteran":"river.dossier"}[person.key]
  if not game.progress.claims.has(clue): return false
  if person.key=="mine" and stock_count(enemy,"crystal")>0: reward={"crystal":1}
 elif method=="testimony" and id==Prison.VETERAN:
  if not Prison.witnesses(game.progress): return false
 elif method=="food" and person.key=="bridge": costs={"ration":1}
 elif method=="trade" and person.key=="mine": costs={"ration":2}; reward={"crystal":1}
 elif method=="surrender" and person.key=="veteran":
  if enemy.health_component.hp>enemy.health_component.max_hp*.35: return false
 else: return false
 var own:=game.survival.supplies
 var stock:=enemy.skill_manager.combinations.supplies
 if not own.can_pay(costs) or not stock.can_pay(reward): return false
 var notify: Callable
 var other_notify: Callable
 var store:=own.inventory_store
 var transfer:=not costs.is_empty() or not reward.is_empty()
 # A document alone must not emit an empty trade.
 if transfer and store:
  if stock.inventory_store!=store: return false
  store.begin_batch()
  if not store.exchange(own.actor_id,stock.actor_id,costs,reward).accepted:
   store.end_batch(false)
   game.ui.notify("行囊没有足够空间，双方都保留了物资。")
   return false
  notify=own.changed.emit
  other_notify=stock.changed.emit
 elif transfer:
  own.begin_transaction(); stock.begin_transaction()
  own.pay(costs); stock.pay(reward); own.grant(reward); stock.grant(costs)
  notify=own.finish_transaction(true)
  other_notify=stock.finish_transaction(true)
 if method!="trade":
  var record: String="你与"+enemy.enemy_name+"达成协议。其装备与剩余物资仍归本人持有。"
  if id==KEEPER:
   game.progress.choices[BRIDGE]=method
   record="洛恩收下你的一份烤饼，答应放行。" if method=="food" else "洛恩看过运料单上的押记，答应放行。你保留了运料单。"
   record+=" 灰苇客栈的苇娘一直在等消息。"
  elif person.key=="mine":
   game.progress.choices[person.claim]="empty" if reward.is_empty() else "recovered"
   record="芮克认了账，袋里已没有晶砂可交。" if reward.is_empty() else "芮克按账交出一份晶砂。可自留修复承梁，或到萨芙的整修铺查看霜盐用料。"
  elif id==Prison.VETERAN:
   game.progress.choices[person.claim]=method
   record=Prison.METHODS[method]
  game.progress.claim(person.claim,person.title,record,[],[])
  enemy.story_truce=true
  enemy._revenge_target=null
  enemy.attack_preparation.cancel()
  enemy.skill_manager.combinations.cancel("停战")
  enemy.rewards_enabled=false
  game.active_enemies.erase(enemy)
  if game.active_enemies.is_empty(): game.progress.cleared[game.region_id]=true
 sync()
 if method!="trade": game.session.relations.set_attitude(id,"player","friendly")
 if transfer and store: store.end_batch()
 if notify.is_valid(): notify.call()
 if other_notify.is_valid(): other_notify.call()
 game._save_progress()
 inspect(enemy)
 return true
func died(enemy: Enemy) -> void:
 var id:=str(enemy.get_meta("frontier_claim",""))
 if not PEOPLE.has(id) or not enemy.has_meta("story_loot_eligible"): return
 if id==KEEPER:
  if game.progress.claim(BRIDGE,PEOPLE[id].title,"洛恩死在旧驿路上。灰苇客栈的苇娘还在等他。",[],[]):
   game.progress.choices[BRIDGE]="combat"
  else:
   game.progress_service.record_service_result("river.bridge_aftermath","旧驿路的死讯","达成协议后，洛恩仍死在了旧驿路上。")
 elif id==Prison.VETERAN:
  if game.progress.claim(Prison.DUTY,PEOPLE[id].title,"赫铎死在守岗的地方。",[],[]):
   game.progress.choices[Prison.DUTY]="combat"
  else:
   game.progress_service.record_service_result("river.veteran_aftermath","北闸的死讯","赫铎在停战后死于旧监狱。")
 else:
  game.progress.claim(PEOPLE[id].claim,PEOPLE[id].title,"你选择以战斗结束纠纷。可取走死者实际装备和剩余物资。",[],[])
 game.progress.story_actors.erase(id)
 actors.erase(id)
static func valid_states(value: Variant) -> bool:
 if not value is Dictionary or value.size()>3: return false
 for id in value:
  var state=value[id]
  if not PEOPLE.has(id) or not state is Dictionary or state.get("attitude","") not in ["watching","hostile","peaceful"]: return false
  if not state.get("hp") is int or state.hp<1 or state.hp>100000 or not state.get("materials") is Dictionary: return false
  for key in state.materials:
   if not key is String or not CastingSupplies.known_item(key) or not state.materials[key] is int or state.materials[key]<1 or state.materials[key]>999: return false
 return true

func stock_count(enemy: Enemy, id: String) -> int:
 return enemy.skill_manager.combinations.supplies.count(id)

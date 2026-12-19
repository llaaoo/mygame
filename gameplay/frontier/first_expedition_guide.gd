class_name FirstExpeditionGuide
extends RefCounted
## Read-only journey projection: inventory, knowledge, quests and NPCs stay authoritative.
const QUEST := "river.first_expedition"
const BUNDLE := "river.material.cloth_bundle.v1"
const PRESS := "archive.index_press"
const REPORT := "quest."+QUEST
var game: GrayriverGame
func _init(owner_game: GrayriverGame) -> void: game=owner_game

func fact_goal(id: String,title: String) -> Dictionary:
 var goal:=game.guidance.prerequisite_objective(id)
 goal.title=title
 return goal

func npc_goal(id: String,title: String) -> Dictionary:
 var profile:=game.session.conversations.catalog.profile(id)
 if not profile: return {}
 var actor:=game.session.actor_for_id(id)
 if game.session.actor_records.get(id,{}).get("dead",false) or is_instance_valid(actor) and actor.get_node("HealthComponent").is_dead:
  return {"title":profile.character.title+"已死亡，原服务不可用","region":profile.region_id,"position":profile.work_location(),"known":false,"terminal":true}
 var point: Vector2=actor.position if is_instance_valid(actor) else profile.work_location()
 return {"title":title,"region":profile.region_id,"position":point,"known":true}

func quest() -> ExplorationQuestData:
 for entry in game.quests:
  if entry.id==QUEST: return entry
 return null

func _point(title: String,region: String,point: Vector2) -> Dictionary:
 return {"title":title,"region":region,"position":point,"known":game.guidance.known(region,point)}

func _clean_cloth(container: String) -> bool:
 for item in game.session.inventory.entries(container):
  if item.definition=="cloth" and not item.properties.has("stolen_from"): return true
 return false

# Query only observed, usable sources. A receipt does not mean the reward fit.
func cloth_goal() -> Dictionary:
 var store:=game.session.inventory
 if game.progress.claims.has(PRESS) or store.can_pay("player",{"cloth":1}):return {}
 if not store.is_attached("player.pack") and _clean_cloth("player.pack"):
  return _point("取回装有布料的背包",store.dropped_pack_region("player.pack"),store.dropped_pack_position("player.pack"))
 for id in store.ground_ids(game.region_id):
  if _clean_cloth(id) and game.guidance.known(game.region_id,store.ground_position(id)):
   return _point("拾回落地的布料",game.region_id,store.ground_position(id))
 var inn:=game.catalog.regions.river_inn as ExplorationRegionData
 var common: WorldStorageData
 for spec in inn.storage:
  if spec.id=="storage.town.inn.player" and _clean_cloth(spec.id):
   return _point("取回寄存的布料",inn.id,spec.pos)
  if spec.id=="storage.town.inn.common": common=spec
 if not game.progress.claims.has(BUNDLE):
  return fact_goal(BUNDLE,"领取布料，留1份检修")
 var cache_id:="cache."+BUNDLE
 var cache: Dictionary=game.progress.loot_records.get(cache_id,{})
 if not cache.is_empty() and store.clean_count(cache_id,"cloth")>0:
  return _point("腾出空间，取回包旁留存的布料",cache.region,GrayriverDefinition.vector(cache.position))
 if common and _clean_cloth(common.id):
  return _point("去灰苇客栈公柜取布",inn.id,common.pos)
 var supplies:=game.survival.supplies
 var recipe:=supplies.crafting_recipes.get("hide_bindings") as CraftingRecipe
 if recipe:
  var preview:=supplies.preview_craft(recipe.id)
  if preview.accepted:return _point("镇中工作台 · 鞣制兽皮取布","camp",GrayriverGame.WORKBENCH)
  if preview.reason=="capacity":return {"title":"I整理行囊，腾出空间再鞣布","known":true,"region":"","navigate":false}
 var market_goal:=_cloth_market()
 if market_goal.get("navigate",false):return market_goal
 if common and not store.has_container(common.id):
  for door in game.catalog.regions.camp.exits:
   if door.target==inn.id:return _point("灰苇客栈公柜或有余布","camp",door.pos)
 if not market_goal.is_empty():return market_goal
 var advice:="收集完整兽皮与铭刻灰，回工作台鞣布" if recipe and supplies.knows_recipe(recipe.id) else "到整修作坊找剥皮入门书，用完整兽皮和铭刻灰鞣布"
 return {"title":advice,"known":false,"region":"","navigate":false}

func _cloth_market() -> Dictionary:
 var market:=game.town_services.market
 if not market:return {}
 var store:=game.session.inventory
 var merchant:=game.session.actor_for_id(market.actor_id) as ServiceNPC
 if game.session.actor_records.get(market.actor_id,{}).get("dead",false):return {}
 if merchant and merchant.health_component.is_dead:return {}
 if not game.session.law.service_reason(market.actor_id).is_empty() or game.session.relations.attitude(market.actor_id,"player")=="hostile":return {}
 var profile:=game.session.conversations.catalog.profile(market.actor_id)
 var routine:=profile.daily_schedule().get_entry_for_hour(float(game.session.hour_query.call()))
 var working: bool=merchant.on_duty() if merchant else routine!=null and routine.target_marker=="work"
 if store.clean_count(market.actor_id,"cloth")==0:
  return _cloth_order(profile,working)
 if not working:return {"title":"萨芙歇业中，可休息后问布价","known":false,"region":"","navigate":false}
 var price:=game.town_services.catalogue_price(store.definitions["cloth"],true)
 if not store.can_pay("player",{"coin":price}):
  return {"title":"萨芙卖布要%d币，可卖余物筹钱"%price,"known":false,"region":"","navigate":false}
 var goal:=_point("找萨芙买布 · 每份%d币"%price,market.region_id,market.position)
 goal.navigate=true
 return goal

func _cloth_order(profile: NpcProfile,working: bool) -> Dictionary:
 var market:=profile.market
 if not market or not market.production_services:return {}
 var production:=game.session.production
 var topic:=profile.topic("hides")
 if not topic or topic.supply_order_id.is_empty():return {}
 var order:=production.catalog.definition(topic.supply_order_id)
 if not order or order.actor_id!=market.actor_id or order.recipe.output_id!="cloth":return {}
 var state:=production.status(order.id)
 if not state.scheduled and state.available.get("beast_hide",0)==0:return {}
 var message:=""
 var visit:=false
 if not state.missing.is_empty():
  var needs: PackedStringArray=[]
  visit=true
  for key in state.missing:
   needs.append("%s ×%d"%[game.survival.supplies.title(key),state.missing[key]])
   if game.session.inventory.clean_count("player",key)<state.missing[key]:visit=false
  message="萨芙制布缺"+"、".join(needs)+("，带去整修铺核价" if visit else "")
 elif state.reason=="capacity":message="萨芙库位不足，先腾出店内空间"
 elif state.scheduled and not state.blocked:
  message="店内制布还需%d游戏分钟，完工后另购"%ceili(state.remaining*60/production.seconds_per_hour)
 else:
  visit=true
  message="找萨芙安排制布，成品另购" if not state.scheduled else "找萨芙核对停工的制布订单"
 if visit and working:
  var goal:=_point(message,market.region_id,market.position)
  goal.navigate=true
  return goal
 if visit:message="萨芙歇业中，当值后再去整修铺"
 return {"title":message,"known":false,"region":"","navigate":false}

func next_journey() -> Dictionary:
 if not game.progress.claims.has(REPORT):return {}
 var claims:=game.progress.claims
 var leads: Array[String]=[]
 if claims.has("demo.dispatch"): leads.append("river_watch_survey")
 if not claims.has("river.veteran_settled"): leads.append("river_old_oath")
 leads.append_array(["river_bell_inquiry","river_cistern_survey","river_demo_finale"])
 for id in leads:
  for task in game.quests:
   if task.id==id and task.available(game.progress) and not claims.has("quest."+id):
    return {"id":id,"title":task.title}
 return {}

func return_text() -> String:
 var claims:=game.progress.claims
 var result:="封锁名册已誊录。"
 if not claims.has("river.veteran_settled") and not claims.has("demo.dispatch"):
  result+="赫铎那一栏至今没有接班人的签字。带着名册去旧监狱，或许他愿意听你说话。"
 if not claims.has("demo.dispatch"):
  result+="\n巡河调度令另存于档案窖西南角，日后可以再取。"
 elif not claims.has("demo.watch.signal"):
  result+="\n调度令也带回来了。失联的那一班去了北岸灰脊烽堡，风井的灯再没亮过。"
 else:result+="\n北岸的信号已经恢复。"
 return result

func _provisions(pocket_only: bool) -> Vector2i:
 var store:=game.session.inventory
 var meals:=store.clean_count("player","ration",pocket_only)+store.clean_count("player","broth",pocket_only)
 return Vector2i(meals,store.clean_count("player","clean_water",pocket_only))

func rows() -> Array[Dictionary]:
 var store:=game.session.inventory
 var progress:=game.progress
 var reported:=progress.claims.has("quest."+QUEST)
 var weapon:=main_hand()
 var carried:=_provisions(false)
 var pocket:=_provisions(true)
 var cloth:=store.clean_count("player","cloth")
 var cloth_source:=cloth_goal()
 var health:=game.player.health_component
 var needs:=game.survival.needs
 var quest_data:=quest()
 var complete: bool=quest_data!=null and quest_data.is_complete(progress)
 var result: Array[Dictionary]=[
  {"id":"handbook","title":"了解这趟远征","done":progress.claims.has("river.handbook"),"detail":"手册记录北路、手工压印和返程。未觉醒也可完成；首次调查会学到真实配方。","goal":fact_goal("river.handbook","读行路手册")},
  {"id":"pack","title":"领取一次性离镇补给","done":progress.claims.has("river.pack"),"detail":"回收短刀、口粮与水只领一次，返镇不会补满。","goal":fact_goal("river.pack","领取离镇口粮旧械包")},
  _weapon_row(weapon),
  {"id":"provisions","title":"检查口袋补给","done":pocket.x>0 and pocket.y>0,"detail":"可用餐食%d份、清水%d份。口袋中有餐食%d份、清水%d份。N把补给放入口袋，在安全处站定使用。放下的背包和归属有争议的物品不计入。镇中水井能装水或就地喝水。谷粮可在镇中炉灶烤成饼，也可去灰苇客栈问苇娘有没有现货。"%[carried.x,carried.y,pocket.x,pocket.y],"action":"supplies"},
  {"id":"cloth","title":"留出手工检修材料","done":progress.claims.has(PRESS) or cloth>0,"detail":"压印台已修复。" if progress.claims.has(PRESS) else "手工检修要留 1 份布，可用 %d 份。%s"%[cloth,cloth_source.get("title","")],"goal":cloth_source},
  _training_row(weapon),
  {"id":"expedition","title":"北路调查与手工修复","done":complete,"detail":"从西侧读猎营记录，在安全空地整备再接敌。档案窖可随时撤回，借书架分开应对；受伤先撤退补给，不必连续打完所有敌人。东侧压印台用布料1检修，再取名册。","goal":game.guidance.next_step(quest_data) if quest_data else {}},
  {"id":"report","title":"带成果返镇报告","done":reported,"detail":"取得记录不等于交付；回镇报告首次出征，获得原有1属性点，不要求觉醒。","goal":game.guidance.report_goal()},
  {"id":"growth","title":"把成果变成下一程能力","done":reported and game.player.stats_component.attribute_points==0 and game.player.mastery_manager.get_available_perk_points()==0,"detail":InputBindings.menu_help("现有%d属性点、%dPerk点。P查看实际加点效果与前置；学会的武技仍需K核对连招配置。没有点数也可通过训练和装备成长。"%[game.player.stats_component.attribute_points,game.player.mastery_manager.get_available_perk_points()]),"action":"progression"},
  {"id":"return","title":"处理实物，再准备下一程","done":false,"optional":true,"detail":"先保留趁手武器和合适防具，多余装备到萨芙处比较出售、拆解或强化；报价和空间以现场为准。制作或购买食水补充真实消耗，客床休息按小时耗粮水；不必觉醒也可继续探索。","goal":npc_goal(TownServices.MERCHANT,"找萨芙处理多余战利品"),"action":"supplies"}
 ]
 # Current readiness is deliberately not a permanent tutorial completion flag.
 result.push_front({"id":"recovery","title":"先安全恢复，再接敌","done":health.hp>=health.max_hp*.65 and needs.fatigue<60 and needs.nutrition>20 and needs.hydration>20,"detail":"生命%d/%d，疲劳%.0f。吃喝、休息与撤退都需实际操作；休息会结算时间和补给，菜单不暂停危险。"%[health.hp,health.max_hp,needs.fatigue],"goal":{"title":"到镇中篝火整休，检查粮水","region":"camp","position":Vector2(-3500,2100),"known":true},"action":"supplies"})
 return result

func town_goal() -> Dictionary:
 if not game.is_at_base() or not game.progress.waypoint.is_empty(): return {}
 if game.progress.tracked_quest not in ["",QUEST]: return {}
 var store:=game.session.inventory
 var progress:=game.progress
 var health:=game.player.health_component
 var needs:=game.survival.needs
 var expedition:=quest()
 if expedition and not progress.claims.has(REPORT) and expedition.is_complete(progress):
  return game.guidance.report_goal()
 var goal: Dictionary={}
 if health.hp<health.max_hp*.65 or needs.fatigue>=60 or needs.nutrition<=20 or needs.hydration<=20:
  goal={"title":"先检查食水与伤势，再出发","region":"camp","position":Vector2(-3500,2100),"known":true}
 else:
  for id in ["river.handbook","river.pack"]:
   if not progress.claims.has(id):
    goal=fact_goal(id,"读行路手册" if id=="river.handbook" else "领取离镇口粮旧械包")
    break
 if goal.is_empty():
  var weapon:=main_hand()
  var hint:=_missing_weapon(weapon)
  if not hint.is_empty() and weapon and weapon.opener():
   var recipe:=game.survival.supplies.known_recipe_for(weapon.opener().ammo_id)
   if recipe and store.count_in("player.pack",recipe.output_id)==0:
    var preview:=game.survival.supplies.preview_craft(recipe.id)
    if preview.accepted:
     goal=_point("镇中工作台 · 制作"+game.survival.supplies.title(recipe.output_id),"camp",GrayriverGame.WORKBENCH)
     hint=""
    elif preview.reason=="capacity":
     hint="I先腾出一格，再去工作台制箭"
  if not hint.is_empty(): goal={"title":InputBindings.menu_help(hint),"region":"","known":true,"navigate":false}
 if goal.is_empty():
  var pocket:=_provisions(true)
  if pocket.x==0 or pocket.y==0:
   var carried:=_provisions(false)
   var advice:="N把餐食和清水放入口袋" if carried.x>0 and carried.y>0 else "N检查可携食水，Tab查看补给途径"
   goal={"title":InputBindings.menu_help(advice),"region":"","known":true,"navigate":false}
 if goal.is_empty() and not game.player.actor_context.magic.awakened:
  goal=cloth_goal()
 if goal.is_empty() and progress.claims.has(REPORT) and (game.player.stats_component.attribute_points>0 or game.player.mastery_manager.get_available_perk_points()>0):
  goal={"title":InputBindings.menu_help("远征已交付：P分配已有成长点数"),"region":"","known":true,"navigate":false}
 if goal.is_empty() and progress.claims.has(REPORT):
  var lead:=next_journey()
  if not lead.is_empty():goal={"journal_id":lead.id,"title":InputBindings.menu_help("J · "+lead.title),"region":"","known":false,"navigate":false,"followup":true}
 if not goal.is_empty():goal["journey"]=true
 return goal

func main_hand() -> EquipmentData:
 var store:=game.session.inventory
 var uid:=str(store.equipped("player").get(str(EquipmentData.SlotType.RIGHT_HAND),""))
 return store.equipment_definition(uid)

func _missing_weapon(weapon: EquipmentData) -> String:
 var store:=game.session.inventory
 if not weapon or not weapon.opener(): return "O穿戴主手武器，再出发"
 var ammo:=weapon.opener().ammo_id
 if ammo.is_empty() or not store.ready_uid("player",ammo).is_empty(): return ""
 var name:=str(store.definitions[ammo].display_name)
 if store.count("player",ammo)>0:
  var packed:=store.find_owned("player",ammo)
  if not packed.is_empty() and store.space("player.pocket",ammo,store.item(packed).properties)==0:
   return "I选背包里的%s，整叠换位"%name
  return "I将%s从背包移至口袋"%name
 if store.count_in("player.pack",ammo)>0: return "取回装有%s的背包"%name
 return "口袋缺%s，Tab查看补给或按O换装"%name

func _weapon_row(weapon: EquipmentData) -> Dictionary:
 var missing:=_missing_weapon(weapon)
 var text:=missing
 var title:="穿戴主手武器"
 var action:="equipment"
 if weapon and weapon.opener():
  var stroke:=weapon.opener()
  var actions:=game.player.actor_context.actions
  title=weapon.display_name+" · "+("可以出发" if missing.is_empty() else "缺少弹药")
  text="左键短按轻击、长按重击。"+("右键格挡。" if actions.can_guard() else "无法格挡，留体力闪避。")
  text+=" 起手体力 %.1f。"%actions.attack_stamina_cost(stroke)
  if weapon.moveset: text+="\n"+weapon.moveset.description
  if not stroke.ammo_id.is_empty():
   var store:=game.session.inventory
   text+="\n口袋%s ×%d。%s"%[store.definitions[stroke.ammo_id].display_name,store.count_in("player.pocket",stroke.ammo_id),missing]
   if not missing.is_empty():
    action="inventory"
   if store.count_in("player.pocket",stroke.ammo_id)<=2:
    var supplies:=game.survival.supplies
    var recipe:=supplies.known_recipe_for(stroke.ammo_id)
    if recipe:
     text+=" 工作台制%d支需%s。"%[supplies.craft_output(recipe),supplies.describe_cost(recipe.inputs)]
     if store.clean_count("player","metal_scrap")<int(recipe.inputs.get("metal_scrap",0)):
      text+=" 可去整修铺拆解多余装备取金属碎料。"
  var market:=game.town_services.market
  if market and weapon.id==market.issue_weapon and preload("res://gameplay/frontier/expedition_exchange.gd").new(game.town_services).available():
   text+="\n交卷前可到整修铺看一次旧械换领。"
 return {"id":"weapon","title":title,"done":missing.is_empty(),"detail":InputBindings.menu_help(text),"action":action}

func _training_row(weapon: EquipmentData) -> Dictionary:
 var trainer:=game.town_services.training
 var context:=game.player.actor_context
 var kind:=weapon.moveset.weapon_type if weapon and weapon.moveset else ""
 var row:={"id":"training","title":"可选 · 武技","optional":true,"done":false,"action":"techniques","detail":"穿上主手武器可查看对应课程。"}
 if not trainer:
  row.detail="当地没有武技课程，可留意旅途中找到的武技书。"
  return row
 for offer in trainer.offers:
  var technique:=offer.technique
  if technique.weapon_type!=kind: continue
  row.title="可选 · "+technique.title
  row.done=context.martial.learned.has(technique.id)
  if row.done:
   row.detail=InputBindings.menu_help("已学会，K 编组一条连招后才能接招。")
   for choice in context.martial.route_choices():
    if choice.technique==technique.id and context.martial.route_equipped(technique.id,choice.route):
     row.detail=InputBindings.menu_help("已学会 · %s　%s，收招后 %.1f 秒内 Ctrl+左键接招。K 查看其他连招。"%[choice.title,choice.definition.describe(),choice.definition.window])
     break
   return row
  var store:=game.session.inventory
  for source in store.actor_containers("player"):
   for item in store.entries(source):
    var data:=store.definitions[item.definition] as ItemData
    if data.use_profile and data.use_profile.technique_id==technique.id:
     row.detail=InputBindings.menu_help("已带%s。按 I %s，读完消耗此书，省下学费。"%[data.display_name,"使用一份" if source=="player.pocket" else "移至口袋后使用"])
     row.action="inventory"
     return row
  var reason:=TechniqueLearning.reason(offer,context)
  row.detail="课程需"+game.survival.supplies.describe_cost(offer.costs)+"。"+(reason if not reason.is_empty() else "当值时可向训练师学习。")
  row.goal=npc_goal(trainer.actor_id,"向训练师学习"+technique.title)
  if store.clean_count("player","coin")<int(offer.costs.get("coin",0)):
   row.detail+=" 可问镇民还有哪些差事。"
   row.links=funding_links()
  return row
 return row

func funding_links() -> Array[Dictionary]:
 var result: Array[Dictionary]=[]
 for pair in [[TownServices.MERCHANT,"charcoal"],["river.aida","herbs"],["river.innkeeper","grain_errand"]]:
  var profile:=game.session.conversations.catalog.profile(pair[0])
  var topic:=profile.topic(pair[1]) if profile else null
  if not topic: continue
  var state:=game.session.conversations.favor_state(pair[0],pair[1])
  var status: String="已结清" if state=="completed" else "已接受" if state=="accepted" else "可咨询"
  result.append({"actor":pair[0],"title":profile.character.title+" · "+topic.title+"（"+status+"）","goal":npc_goal(pair[0],profile.character.title+" · "+topic.title)})
 return result

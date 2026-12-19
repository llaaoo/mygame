extends "res://tests/support/input_scene_probe.gd"
## Controlled route fixture: actual UI requests/transactions, fixed travel and quiet AI.
const Fixture=preload("res://tests/support/grayriver_fixture.gd")
func read_record(id: String) -> void:
 game.ui.close_modal()
 for entry in game.current_data.discoveries:
  if entry.id==id:
   game.player.position=entry.pos
   check(game.progress_service.discover(entry),"Authored discovery refused: "+id)
   return
 check(false,"Missing discovery: "+id)
func talk(id: String) -> void:
 game.ui.close_modal()
 var npc:=game.session.actor_for_id(id) as ServiceNPC
 check(npc!=null,"Missing real NPC: "+id)
 if not npc:return
 npc.set_physics_process(false)
 game.player.position=npc.position+Vector2(0,35)
 game.residents.open(id)
 await frames()
func favor(id: String,topic: String) -> void:
 await talk(id)
 await click_identity({"ui_action":"npc_topic","actor_id":id,"topic":topic})
 await click("接受委托")
 await click("交付物资并领取报酬")
func row(id: String) -> Dictionary:
 for entry in game.guidance.journey.rows():
  if entry.id==id:return entry
 return {}
func test_leads_and_cloth() -> void:
 var fixture:=Fixture.new(self);game=await fixture.boot()
 var store:=game.session.inventory
 var guide:=game.guidance.journey
 store.receive_into("player.pack","clean_water",1)
 store.receive_into("player.pack","ration",1)
 check(not row("provisions").done and row("provisions").detail.contains("口袋中有餐食0份、清水0份"),"Pack provisions were advertised as ready to consume")
 for id in ["ration","clean_water"]:
  var provision: Dictionary=store.entries("player.pack").filter(func(part):return part.definition==id)[0]
  check(store.commit(store.preview("player.pack","player.pocket",provision.uid,1)).accepted,"Could not prepare pocket provisions")
 check(row("provisions").done,"Pocket provisions did not complete the checklist")
 store.pay("player",{"ration":1,"clean_water":1})
 var leads:=game.hub.entries()
 check(leads.size()==1 and leads[0].id=="river_relief","New journal exposed distant objectives")
 var legacy:=ExplorationProgress.new()
 legacy.deserialize_save_data({"tracked_quest":"river_bridge"})
 for quest in game.quests:
  if quest.id=="river_bridge":check(quest.available(legacy),"Existing tracked quest disappeared")
 var reverse:=ExplorationProgress.new()
 reverse.claims["river.fire"]=true
 check(guide.quest().available(reverse),"Independent field discovery failed to open expedition")
 await talk("river.aida")
 await click_identity({"ui_action":"npc_topic","actor_id":"river.aida","topic":"routes"})
 check(guide.quest().available(game.progress) and not game.progress.claims.has("river.fire") and not game.progress.claims.has("river.handbook"),"Asking directions failed to introduce a lead independently of evidence")
 read_record(FirstExpeditionGuide.BUNDLE)
 check(store.pay("player",{"cloth":4}) and not row("cloth").done,"Spent cloth still counts as prepared")
 check("或有" in row("cloth").goal.title,"Unvisited inn promised stock or guide targeted spent bundle")
 await fixture.travel("river_inn")
 var public_id:="storage.town.inn.common"
 var locker:="storage.town.inn.player"
 check("公柜取布" in row("cloth").goal.title,"Available common cloth not suggested")
 var uid:=""
 for item in store.entries(public_id):
  if item.definition=="cloth":uid=item.uid
 check(store.commit(store.preview(public_id,locker,uid,1)).accepted and "寄存" in row("cloth").goal.title,"Stashed cloth not located")
 check(store.commit(store.preview(locker,"player.pack",uid,1)).accepted and row("cloth").done,"Recovered cloth not counted")
 check(store.drop_pack("player",game.region_id,game.player.position) and "背包" in row("cloth").goal.title,"Detached pack still counted as available")
 check(store.recover_pack("player","player.pack") and store.drop_item("player",uid,1,game.region_id,game.player.position).accepted and "落地" in row("cloth").goal.title,"Ground cloth not located")
 await fixture.travel("camp")
 check(not row("cloth").done and "公柜" not in row("cloth").goal.title and "领取" not in row("cloth").goal.title,"Exhausted source suggested on return")
 store.receive("player","coin",20)
 check("买布" in row("cloth").goal.title,"Open shop with affordable cloth ignored")
 var stock:=store.clean_count(TownServices.MERCHANT,"cloth")
 check(store.pay(TownServices.MERCHANT,{"cloth":stock}) and "买布" not in row("cloth").goal.title,"Sold out shop still suggested")
 store.receive(TownServices.MERCHANT,"beast_hide",1)
 check("铭刻灰" in row("cloth").goal.title and not row("cloth").goal.navigate,"Missing ash prompted an impossible trip")
 store.receive(TownServices.MERCHANT,"ash",1)
 check("安排制布" in row("cloth").goal.title and row("cloth").goal.navigate,"Ready workshop ignored")
 check(game.session.production.start("town.hide_bindings").accepted and "游戏分钟" in row("cloth").goal.title and not row("cloth").goal.navigate,"Pending cloth was offered for sale")
 check(game.session.production.cancel("town.hide_bindings") and "安排制布" in row("cloth").goal.title,"Stale guidance after cancelling order")
 store.receive("player","beast_hide",1);store.receive("player","ash",1)
 check(game.session.fieldcraft.learn("player","skinning") and row("cloth").goal.get("position")==GrayriverGame.WORKBENCH,"Learned recipe with ingredients did not point to workbench")
 check(game.survival.supplies.craft("hide_bindings") and row("cloth").done,"Crafted cloth did not resolve shortage")
 await fixture.close()
func run() -> void:
 root.size=Vector2i(1152,648)
 await test_leads_and_cloth()
 var fixture:=Fixture.new(self);game=await fixture.boot(true)
 var store:=game.session.inventory
 var before:=store.snapshot();var progress:=game.progress.serialize_save_data()
 for i in range(10):game.guidance.journey.rows();game.guidance.journey.town_goal()
 check(store.snapshot()==before and game.progress.serialize_save_data()==progress,"Reading guide changed inventory/progress")
 check(not game.player.actor_context.magic.awakened and not row("pack").done,"Fresh journey already prepared/awakened")
 await key(KEY_TAB,true);await key(KEY_TAB,false)
 await click("首次远征 · 整备与成长")
 await capture("first-loop-checklist")
 read_record("river.handbook");read_record("river.pack");read_record("river.material.cloth_bundle.v1")
 var sword:=store.find_owned("player","river_sabre")
 check(store.equip("player",sword).accepted and row("weapon").done and row("cloth").done,"Real starter preparation did not update guide")
 check(game.progress.tracked_quest.is_empty() and game.guidance.current_goal().title==game.guidance.objective("river.fire").title,"Prepared traveler lost the trail or was auto-tracked")
 game.ui.close_modal();game.hub.open_journey();await frames()
 var profile:=game.session.conversations.catalog.profile("river.innkeeper")
 await click(profile.character.title+" · "+profile.topic("grain_errand").title+"（可咨询）")
 check(game.progress.waypoint.get("region","")=="camp","Inn navigation attempted to mark unreachable interior coordinates from outside")
 game.ui.close_modal();root.size=Vector2i(960,600);game.hub.open_journey();await frames()
 await capture("first-loop-small-window")
 await click("追踪首次出征")
 root.size=Vector2i(1152,648);await frames()
 check(game.progress.tracked_quest==FirstExpeditionGuide.QUEST and game.progress.waypoint.is_empty(),"Tracking revealed unexplored coordinates or selected wrong quest")
 # Alternate honest funding: two finite NPC purses, using only authored starter goods.
 var herb:=store.count("player","herb");var aida_money:=store.count("river.aida","coin")
 await favor("river.aida","herbs")
 check(store.count("player","coin")==6 and store.count("player","herb")==herb-2 and store.count("river.aida","coin")==aida_money-6,"Herb favor did not conserve starting materials/payment")
 await fixture.travel("river_inn")
 var grain:=store.count("player","grain");var inn_money:=store.count("river.innkeeper","coin")
 await favor("river.innkeeper","grain_errand")
 check(store.count("player","coin")==8 and store.count("player","grain")==grain-1 and store.count("river.innkeeper","coin")==inn_money-2,"New inn errand did not transfer actual grain/coins")
 var handle:=game.session.conversations.begin("river.innkeeper")
 before=store.snapshot()
 check(not game.session.conversations.choose(handle.token,"grain_errand","deliver").accepted and store.snapshot()==before,"Errand paid twice")
 await fixture.travel("camp")
 var trainer:=game.town_services.training.actor_id
 var teacher_money:=store.count(trainer,"coin")
 await talk(trainer)
 await click_identity({"ui_action":"npc_topic","actor_id":trainer,"topic":"training"})
 await click_identity({"ui_action":"learn_technique","actor_id":trainer,"course_id":"blade_breaker"})
 check(row("training").done and store.count("player","coin")==0 and store.count(trainer,"coin")==teacher_money+8,"Real course did not teach or conserve tuition")
 check(game.player.mana_component.max_mp==0 and game.player.actor_context.martial.route_choices().size()>0,"Warrior training granted magic or no usable routes")
 game.ui.close_modal();game.player.position=Vector2(-4000,800)
 var actions:=game.player.actor_context.actions
 actions.cancel()
 for heavy in [false,true]:
  var request:=Action.melee(game.player);request.direction=Vector2.RIGHT
  if heavy:request.action_type=Action.ActionType.HEAVY_ATTACK
  check(actions.try_action(request).accepted,"Newly trained ordinary actor could not perform sequence")
  if heavy:actions.advance(actions.profile.windup+.01)
  actions.advance(actions.remaining)
 var art:=actions.capture_weapon_art(Vector2.RIGHT)
 var stamina:=actions.stamina.current
 check(actions.try_action(art).accepted and actions.stamina.current<stamina and game.player.mana_component.mp==0,"Learned ordinary combo art did not spend stamina without MP")
 actions.cancel()
 game.player.position=Vector2(-3100,1835)
 game.workshop.show_crafts();await frames()
 var charcoal:=store.count("player","charcoal");var ash:=store.count("player","ash")
 await click(game.player.skill_manager.combinations.supplies.title("ash"))
 await click("加工："+game.player.skill_manager.combinations.supplies.title("ash"))
 check(store.count("player","charcoal")==charcoal-1 and store.count("player","ash")==ash+1,"Workbench did not use real retained starter materials")
 read_record("river.fire")
 await fixture.travel("river_archive")
 # Controlled separation from combat: move foes, do not grant claims or rewards.
 for enemy in game.active_enemies:enemy.position=Vector2(10000,10000)
 read_record("river.dossier")
 var press: SpellWorldObject
 for node in game.region_root.get_children():
  if node is SpellWorldObject and node.spec.id=="archive.index_press":press=node
 check(press!=null,"Missing actual manual mechanism")
 if press:
  game.ui.close_modal();game.player.position=press.position-Vector2(40,0)
  await key(KEY_F,true);await key(KEY_F,false)
  await key(KEY_F,true);await key(KEY_F,false)
  game.player.field_work.tick(5)
  check(game.progress.claims.has("archive.index_press"),"Manual action did not complete expedition evidence")
 await fixture.travel("camp")
 game.player.position=Vector2(-2900,2200)
 var quest:=game.guidance.journey.quest();var points:=game.player.stats_component.attribute_points
 var aida:=game.session.conversations.catalog.profile("river.aida")
 check(game.session.conversations.topic_reason("river.aida",aida.topic("name_roll")).is_empty() and not game.session.conversations.topic_reason("river.aida",aida.topic("dispatch")).is_empty(),"Aida confused the two documents")
 game.hub.remember_record("river.dossier")
 root.size=Vector2i(960,600)
 await key(KEY_J,true);await key(KEY_J,false)
 check(game.hub.selected==quest.id and game.hub.page=="quests","First return did not focus the available report")
 await capture("first-report-ready")
 var rewards: Array[int]=[]
 var watch:=func(fact: Dictionary):
  if fact.kind=="quest_reported" and fact.data.quest==quest.id:
   rewards.append(game.player.stats_component.attribute_points)
 game.session.facts.committed.connect(watch)
 await click("在镇中报告")
 game.session.facts.committed.disconnect(watch)
 check(rewards==[points+quest.attribute_points],"First report notified before awarding its point")
 check(game.progress.claims.has(FirstExpeditionGuide.REPORT) and game.progress.tracked_quest.is_empty() and game.hub.selected==quest.id and game.hub.filter_index==2,"Report did not leave a readable receipt")
 await capture("first-report-receipt")
 check(game.player.stats_component.attribute_points==points+1 and not game.progress_service.claim_quest(quest),"Report duplicated or lost earned growth")
 check(row("report").done and game.guidance.journey.town_goal().get("journey",false),"Report did not surface remaining growth")
 check(game.progress.journal.any(func(entry):return entry.id=="quest."+FirstExpeditionGuide.QUEST and "下一条委托" in entry.text),"Next-step guidance absent from persistent report")
 check(game.guidance.journey.next_journey().get("id","")=="river_old_oath","Missing dispatch suggested an unearned lead")
 await click("追踪：不再守候的命令")
 check(game.progress.tracked_quest=="river_old_oath" and game.hub.filter_index==0,"Follow-up did not open active quests")
 root.size=Vector2i(1152,648)
 game.ui.close_modal();await key(KEY_P,true);await key(KEY_P,false)
 await click("属性与派生");await click("耐力 +1")
 check(game.player.stats_component.attribute_points==points and game.player.stats_component.endurance==11,"Earned report point was not spent through actual growth UI")
 game.ui.close_modal()
 var saved:=store.snapshot_owners(["player",trainer,"river.innkeeper","river.aida"])
 game._save_progress();await fixture.close()
 game=await fixture.boot(true)
 check(game.progress.tracked_quest=="river_old_oath","Cold reentry lost selected lead")
 check(game.session.inventory.snapshot_owners(["player",trainer,"river.innkeeper","river.aida"])==saved,"Cold reentry refilled course/errand/craft inventory")
 check(row("training").done and row("report").done and game.player.stats_component.endurance==11 and game.player.mana_component.max_mp==0,"Cold reentry lost ordinary growth/knowledge or granted magic")
 check(game.session.conversations.favor_state("river.innkeeper","grain_errand")=="completed","New errand completion not preserved")
 await fixture.close()
 if failures.is_empty():print("PASS first expedition loop: pure guide, real finite errands/tuition, retained-material craft, manual evidence, report/point input and cold reentry; controlled navigation/AI")
 quit(0 if failures.is_empty() else 1)

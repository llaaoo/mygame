class_name StatusPresentation
extends RefCounted
const HARMFUL := [Buff.Category.DEBUFF,Buff.Category.DOT,Buff.Category.CONTROL]
static func title(id: String,fallback: String) -> String:
 return {"burning":"燃烧","poison":"中毒","frozen":"冻结","wet":"浸湿","electrified":"感电"}.get(id,fallback)
## Read-only language shared by near-range enemy labels and the player HUD.
static func buildup_text(manager: BuffManager) -> String:
 var parts: PackedStringArray=[]
 var entries:=manager.buildup.snapshot()
 for id in entries:
  var definition:=WeaponEnchantment.definition(id)
  var value:=float(entries[id].value)
  parts.append("%s %.0f%%"%[title(definition.status.status_id,definition.status.display_name),100*value/definition.threshold])
 return "" if parts.is_empty() else "积累 · "+" / ".join(parts)+"（未生效）"
static func harmful_text(manager: BuffManager) -> String:
 var parts: PackedStringArray=[]
 for entry in manager.get_active_buff_entries():
  if entry.category not in HARMFUL: continue
  parts.append(title(str(entry.status_id),str(entry.name))+(" %d秒"%ceili(float(entry.remaining)) if entry.remaining>0 else ""))
 return "" if parts.is_empty() else "已生效 · "+" / ".join(parts)

## Only real, carried remedies. A pack item still needs to be moved into a pocket.
static func remedy_hint(player: Player,status: String) -> String:
 var context:=player.actor_context
 if not context or not context.rules.physical_inventory:return ""
 var store:=context.items
 var fallback:=""
 var effect:="解毒" if status=="poison" else "可解"
 for container in store.actor_containers(context.id):
  for row in store.entries(container):
   var item:=store.definitions.get(row.definition) as ItemData
   if not item or not _cleanses(item,status):continue
   var provision:=ProvisionCatalog.default_catalog().definition(item.id)
   if provision and row.properties.has("stolen_from"): continue
   if container!=context.id+".pocket":
    if fallback.is_empty():fallback=InputBindings.menu_help("N · "+item.display_name+"移入口袋")
    continue
   for source in QuickslotLoadout.SOURCES:
    var binding:=player.skill_manager.shortcuts.binding(source)
    if binding.get("item_id","")!=item.id or binding.get("uid","") not in ["",row.uid]:continue
    var key:=InputBindings.label(InputBindings.action_for_source(source))
    if key!="—":return key+" · "+item.display_name+effect
   if fallback.is_empty():fallback=InputBindings.menu_help("N · "+item.display_name+effect)
 if status=="burning" and context.actions and context.actions.active():
  var actions:=context.actions
  var buffs:=player.get_node_or_null("BuffManager") as BuffManager
  if actions.mode=="dodge":return "干地落脚才可扑火"
  if not buffs or buffs.prevents_actions() or actions.busy() or player.ui_blocked:return fallback
  if not actions.stamina.can_spend(actions.dodge_cost()):return "体力不足 · 离开火地" if fallback.is_empty() else fallback
  var dodge:=InputBindings.label("dodge")
  if dodge!="—":return dodge+" · 闪到干地减1层"
 return fallback

static func _cleanses(item: ItemData,status: String) -> bool:
 var use:=item.use_profile
 if use:
  if use.kind!=ItemUseDefinition.Kind.CONSUMABLE or not use.payload:return false
  for effect in use.payload.statuses:
   if status in effect.cleanse_statuses:return true
  return false
 var food:=ProvisionCatalog.default_catalog().definition(item.id)
 return food!=null and food.effect!=null and status in food.effect.cleanse_statuses

class_name RelationService
extends RefCounted
const ATTITUDES := ["neutral","friendly","hostile"]
var personal: Dictionary = {}
var factions: Dictionary = {}
var memberships: Dictionary = {}
var _dispositions: Dictionary={}
var _affiliations: Dictionary={}
func affiliation(actor_id: String) -> String:return str(_affiliations.get(actor_id,""))
func join_affiliation(actor_id: String,id: String) -> bool:
	if actor_id.is_empty() or not affiliation(actor_id).is_empty() or not CharterCatalog.default_catalog().definition(id):return false
	_affiliations[actor_id]=id
	return true
var facts: GameplayFacts
func personal_attitude(a: String,b: String) -> String:
	return str(personal.get(a+"|"+b,""))

func attitude(a: String,b: String) -> String:
	if a==b: return "friendly"
	var override:=personal_attitude(a,b)
	if not override.is_empty(): return override
	var fa: String=memberships.get(a,"")
	var fb: String=memberships.get(b,"")
	return "friendly" if not fa.is_empty() and fa==fb else str(factions.get(fa+"|"+fb,"neutral"))
func set_attitude(a: String,b: String,value: String) -> bool:
	if a.is_empty() or b.is_empty() or value not in ATTITUDES: return false
	personal[a+"|"+b]=value
	if facts: facts.publish("relation_changed",a,{"target":b,"attitude":value})
	return true
func snapshot() -> Dictionary:
	return {"personal":personal.duplicate(),"factions":factions.duplicate(),"memberships":memberships.duplicate(),"dispositions":_dispositions.duplicate(),"affiliations":_affiliations.duplicate()}
func restore(data: Dictionary) -> void:
	personal=data.get("personal",{}).duplicate()
	factions=data.get("factions",{}).duplicate()
	memberships=data.get("memberships",{}).duplicate()
	_dispositions=data.get("dispositions",{}).duplicate()
	_affiliations=data.get("affiliations",{}).duplicate()
func disposition(a: String,b: String) -> int:
	return int(_dispositions.get(a+"|"+b,0))
func adjust_disposition(a: String,b: String,amount: int) -> void:
	adjust_dispositions(b,{a:amount})

## Apply every participant's change before synchronous observers see the first one.
func adjust_dispositions(target: String,changes: Dictionary) -> void:
	if target.is_empty():return
	var applied: Dictionary={}
	for actor: String in changes:
		if actor.is_empty() or actor==target:continue
		var value:=clampi(disposition(actor,target)+int(changes[actor]),-100,100)
		_dispositions[actor+"|"+target]=value
		applied[actor]=value
	if facts:
		for actor: String in applied:
			facts.publish("disposition_changed",actor,{"target":target,"value":applied[actor]})
func disposition_title(a: String,b: String) -> String:
	var value:=disposition(a,b)
	return "不信任" if value<0 else "信任" if value>=25 else "熟悉" if value>=10 else "初识"
static func valid_dispositions(data: Variant) -> bool:
	if not data is Dictionary or data.size()>1024: return false
	for key in data:
		if not key is String or key.count("|")!=1 or not data[key] is int or data[key]<-100 or data[key]>100: return false
	return true

static func valid_affiliations(data: Variant) -> bool:
	if not data is Dictionary or data.size()>4096:return false
	for key in data:
		if not key is String or key.is_empty() or not data[key] is String or not CharterCatalog.default_catalog().definition(data[key]):return false
	return true

class_name SpellPuzzleData
extends Resource

@export var id: String
@export var presentation_profile: WorldAnimationProfile
@export var title: String
@export var pos: Vector2 = Vector2.ZERO
@export var routes: Array[SpellPuzzleRoute] = []
@export var chimes: Array[PuzzleChime] = []
@export var hint: String
@export var materials: Dictionary = {}
@export var required_claims: PackedStringArray = []
@export var work_methods: Array[FieldWorkMethod] = []
@export var pickup_claim: String = ""
@export var pickup_title: String = ""
@export_multiline var completion_text: String = ""

func chime_error() -> String:
	if chimes.is_empty(): return ""
	if routes.size()!=1 or not routes[0] or not routes[0].required_surface.is_empty():
		return "Chimes require one ordered route without a surface condition"
	var steps:=routes[0].steps
	if steps.size()!=PuzzleChime.TONES.size() or steps.size()!=chimes.size() or routes[0].id==PuzzleChime.METHOD:
		return "Chimes need one step per tone and a distinct method ID"
	for method in work_methods:
		if method and method.id==PuzzleChime.METHOD: return "Reserved chime method ID"
	var seen: Dictionary={}
	for chime in chimes:
		if not chime or not PuzzleChime.TONES.has(chime.element) or seen.has(chime.element) or chime.element not in steps:
			return "Invalid, duplicate or unmatched chime"
		seen[chime.element]=true
	return ""

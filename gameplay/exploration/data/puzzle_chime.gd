class_name PuzzleChime
extends Resource
## A local, physical input. The route supplies the order, not the array of bells.
const METHOD:="chime_sequence"
const TONES:={
	"ice":{"title":"霜纹 · 高音 · 三道","cue":&"bell_high","marks":3,"color":Color("9fd4f2")},
	"fire":{"title":"炭纹 · 低音 · 一道","cue":&"bell_low","marks":1,"color":Color("ef9866")},
	"impact":{"title":"槌纹 · 中音 · 两道","cue":&"bell_mid","marks":2,"color":Color("ecd282")}
}
@export var element: String
@export var pos: Vector2

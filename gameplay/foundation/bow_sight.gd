class_name BowSight
extends RefCounted
## Snapshot from the current physics tick. Never keeps a target or steers a shot.
var endpoint:=Vector2.ZERO
var contact: StringName=&""
var progress:=0.0
var _heading:=Vector2.ZERO
var _local:=false

func clear() -> void:
	contact=&""
	endpoint=Vector2.ZERO
	progress=0

func update(context: ActorContext,direction: Vector2,reach: float,tension: float,local: bool) -> void:
	var start:=context.actor.global_position
	_heading=direction.normalized()
	progress=clampf(tension,0,1)
	_local=local
	endpoint=start+_heading*reach
	var hit:=WeaponArrow.trace(context.actor,start,endpoint)
	contact=&"open"
	if hit.is_empty():return
	endpoint=hit.position
	contact=&"blocked"
	var body:=hit.target as Node2D
	if not body:return
	contact=&"body"
	if "actor_context" in body and context.relations:
		var peer:=body.get("actor_context") as ActorContext
		if peer and context.relations.attitude(peer.id,context.id)!="hostile":contact=&"bystander"

func paint(canvas: Node2D) -> void:
	if contact==&"":return
	var end:=canvas.to_local(endpoint)
	var color:=Color("ff845d")
	if _local:
		color=Color("ffda86") if progress>=1 else Color("e9dfc3")
		if contact in [&"blocked",&"bystander"]:color=Color("ff956d")
	# Enemy cues show the line of fire close to the shooter only.
	var length:=end.length() if _local else minf(180,end.length())
	if length>34:
		canvas.draw_dashed_line(_heading*30,_heading*length,Color(color,.66),1.5,8)
	var angle:=_heading.angle()
	canvas.draw_arc(Vector2.ZERO,26,angle-1,angle+1,28,Color("151d25cc"),5,true)
	if progress>0:
		canvas.draw_arc(Vector2.ZERO,26,angle-progress,angle+progress,28,color,2.5,true)
	if not _local:return
	if contact in [&"blocked",&"bystander"]:
		for offset in [Vector2(5,5),Vector2(5,-5)]:canvas.draw_line(end-offset,end+offset,color,2.5,true)
	elif contact==&"body":
		canvas.draw_circle(end,5,color,false,2,true)
	else:
		canvas.draw_line(end-_heading.orthogonal()*5,end+_heading.orthogonal()*5,color,2,true)

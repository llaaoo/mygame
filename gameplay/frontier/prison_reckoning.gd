extends RefCounted
## Facts from other districts can release the watch. Signing off and
## shutting the bellows are separate acts, even if the watch later turns.
const VETERAN:="river.enemy.river_prison.veteran"
const DUTY:="river.veteran_settled"
const DAMPER:="river.bellows_closed"
const LORD:="river.enemy.river_prison.river_prison.3"
const ENDING:="demo.ending_seen"
const METHODS:={
	"testimony":"赫铎认出奥伦的笔迹，在点名簿的空栏里补上了他的名字。",
	"evidence":"赫铎核对过档案窖的名册，划掉了自己明天的班。",
	"surrender":"赫铎负伤认输，交出了当值牌。"
}

static func witnesses(progress: ExplorationProgress) -> bool:
	return progress.claims.has("demo.watch.roll") and progress.claims.has("demo.bell.receipt")

static func can_close(progress: ExplorationProgress) -> bool:
	return progress.claims.has(DUTY) and not progress.claims.has(DAMPER) and not progress.claims.has(LORD)

static func configure(lord: Boss) -> void:
	# Each spawn owns its own BossData. Never retime a cast already in flight.
	lord.boss_data.active_skill_windup=1.4

static func mine_record(stories: GrayriverStories) -> String:
	match stories.story_stage("mine_supply"):
		"recovered": return "芮克退了一袋晶砂，另一袋算他的工钱。"
		"empty": return "芮克认了账，交不出砂。"
		"closed": return "矿道的纠纷已结，账上没写追回几袋。"
	return "矿道欠账还得找芮克对质。" if stories.game.progress.claims.has("river.quartermaster_note") else "矿道的欠货账还没带回来。"

static func dialogue(stories: GrayriverStories, enemy: Enemy) -> String:
	var progress:=stories.game.progress
	if not enemy.story_truce:
		return "赫铎已举盾迎战。等他负伤低头时，还能接受认输。" if not progress.claims.has(DUTY) else "赫铎又举起了盾。旧约已破。"
	if progress.claims.has(DUTY):
		var result:=str(METHODS.get(progress.choices.get(DUTY,""),"赫铎已经卸下守岗的责任。"))
		if progress.claims.has(LORD): return result+"\n\n「东厅静了。往西走，担架也能原路出去。」"
		if progress.claims.has(DAMPER): return result+"\n\n风箱沉了下去。「他还能唤火，只是得多等一口气。看清火圈就离开。」"
		return result+"\n\n「领主说，少了他炉场就得停。可这些年拉风箱的都是欠账的人。要我落闸吗？没了鼓风，他唤火会慢些。」"
	var text:="「他们说泵工逃了，得拿人抵矿上的账。可那天分明有个巡哨来接人。带档案窖的名册来，或帮我把烽堡撕掉的名字和钟下的签字对上。」"
	if witnesses(progress): text+="\n\n巡哨名册上刮掉了「奥伦」。回执上，接走葵和麦生的那个人签了一个「奥」字。"
	elif progress.claims.has("demo.watch.roll"): text+="\n\n已有巡哨名册，缺遗钟墓封室的回执。"
	elif progress.claims.has("demo.bell.receipt"): text+="\n\n已有回执，缺烽堡巡哨名册。"
	if progress.claims.has("river.quartermaster_note"): text+="\n"+mine_record(stories)
	return text

static func duty_record(game: GrayriverGame) -> String:
	var progress:=game.progress
	var method:=str(progress.choices.get(DUTY,""))
	var dead: bool=method=="combat" or progress.loot_records.has(VETERAN) or game.session.actor_records.get(VETERAN,{}).get("dead",false) or (progress.claims.has(VETERAN) and progress.choices.get("river.rehearsal","")!="yes")
	var result:="赫铎还守着北闸。"
	if dead:
		result="赫铎在停战后死于旧监狱。当年的旧令还压在值房里。" if METHODS.has(method) else "赫铎死在北闸。谁让他年年续写那张旧令，已无从问起。"
	elif game.session.relations.personal_attitude(VETERAN,"player")=="hostile":
		result="赫铎已与你翻脸。"
	elif progress.claims.has(DUTY):
		result=str(METHODS.get(method,"北闸的守岗已经结束，交接一栏空着。"))
	if progress.claims.has(DAMPER): result+=" 北闸风箱的拉索已经卸下。"
	return result

static func file(game: GrayriverGame) -> bool:
	var progress:=game.progress
	if not progress.claims.has("quest.river_demo_finale") or progress.claims.has(ENDING): return false
	var title:="未署名的水账"
	var water:="镇里收到了泵站的决定，抄本上却没写水往哪走。"
	match game.stories.story_stage("pump_shifts"):
		"restore":
			title="水声重归"
			water="东岸的灶又生起了火。挑水的扁担挂上了墙，井梯和维护箱沉进了水里。"
		"contain":
			title="留下的井梯"
			water="压力封在井下。担架可以沿东岸井梯下去，挑水的人还要走原路。"
	var names:="泵工那晚跟谁走的，镇上还缺能对上的两页纸。"
	if witnesses(progress): names="奥伦把葵和麦生送回了东岸。镇里把巡哨名册和回执缝在一起。"
	elif progress.claims.has("demo.bell.receipt"): names="葵和麦生的回执只签了一个「奥」字。烽堡的巡哨名册或许能补全它。"
	elif progress.claims.has("demo.watch.roll"): names="巡哨名册上的奥伦去了遗钟墓。钟下的回执还没带回来。"
	var text:="东岸　"+water+"\n\n北闸　"+duty_record(game)+"\n\n账房　"+names+mine_record(game.stories)
	return progress.claim(ENDING,"灰河谷："+title,text,[],[])

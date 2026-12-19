extends SceneTree
## Use the registered campaign provider, real slot files and the ordinary boot path.
const Fixture:=preload("res://tests/support/grayriver_fixture.gd")
const SLOT:="user://save_3.sav"
var failures: Array[String]=[]

func _init() -> void:call_deferred("run")

func check(ok: bool,message: String) -> void:
	if not ok:
		failures.append(message)
		push_error(message)

func write_raw(path: String,record: Dictionary) -> void:
	var file:=FileAccess.open(path,FileAccess.WRITE)
	file.store_var(record)
	file.close()

func run() -> void:
	var fixture:=Fixture.new(self)
	var game:=await fixture.boot(true,true)
	var store:=game.session.inventory
	store.receive("player","resin_sprayer",1)
	var uid:=store.find_owned("player","resin_sprayer")
	check(store.spend_instance("player",uid,"doses",1) and game.inventory_actions.drop(uid,1).accepted,"Could not drop a partially used bottle")
	var ground:=store.locate(uid)
	check(game.session.drop_pack("player"),"Pack setup failed")
	check(SaveManager.instance.save_game(3),"Valid ground and pack could not be saved")
	var all:=SaveManager.instance.read_slot(3).data
	var section: Dictionary=all.extensions[game.save_section]
	var foundation: Dictionary=section.foundation
	var merchant:=TownServices.MERCHANT
	check(foundation.actors.has(merchant) and ground.begins_with("ground."),"Missing actor/ground fixture")
	var samples: Array[Array]=[
		["actor","mp","5"],["actor","mp",false],["actor","mp",2.5],["actor","mp",-1],["actor","mp",100001],
		["actor","truce","false"],["actor","truce",1],["actor","dead",true],["actor","hp",0],
		["actor","region","nowhere"],["actor","position",[1,1e50]],
		[ground,"region","nowhere"],[ground,"attached",false],[ground,"owner","player"],
		["player.pack","attached",true],["player.pack","region","nowhere"],["player.pack","owner",merchant],
		["player.pocket","position",[10,12]],["player.pocket","region","camp"],["player.gear","kind","cache"]
	]
	var before:=store.snapshot()
	for sample in samples:
		var candidate:=section.duplicate(true)
		var target: Dictionary=candidate.foundation.actors[merchant] if sample[0]=="actor" else candidate.foundation.inventory.containers[sample[0]]
		target[sample[1]]=sample[2]
		check(not game.progress.validate_save_data(candidate),"Invalid record accepted: "+str(sample))
		check(not game.session.restore(candidate.foundation),"Direct restore accepted: "+str(sample))
		check(store.snapshot()==before,"Rejected restoration mutated inventory: "+str(sample))
	var mundane:=section.duplicate(true)
	mundane.foundation.actors.player.mp=1
	check(not game.progress.validate_save_data(mundane),"Unawakened character retained spendable mana")
	var legacy:=section.duplicate(true)
	legacy.foundation.actors[merchant].erase("mp")
	legacy.foundation.actors[merchant].erase("truce")
	check(game.progress.validate_save_data(legacy),"Missing optional legacy actor values rejected")

	var bad:=all.duplicate(true)
	bad.extensions[game.save_section].foundation.inventory.containers[ground].region="missing.region"
	write_raw(SLOT,bad)
	write_raw(SLOT+".bak",all)
	check(SaveManager.instance.read_slot(3).status==SaveRepository.Status.RECOVERED,"Invalid ground destination bypassed valid backup")
	await fixture.close()
	game=await fixture.boot(true,true)
	store=game.session.inventory
	check(store.locate(uid)==ground and store.item(uid).properties.doses==2 and game.session.ground_available(game.player,ground),"Backup did not remount the same partial bottle")
	check(not store.is_attached("player.pack") and game.session.recover_pack("player","player.pack"),"Backup lost the dropped pack or made it inaccessible")
	check(game.inventory_actions.take(ground,uid,1).accepted and store.item(uid).properties.doses==2,"Recovered bottle was not usable or was refilled")
	check(SaveManager.instance.save_game(3),"Could not save recovered campaign")
	# Migration can retain more than the slot limit. Keep every UID, even
	# when a partial stack could otherwise accept another unit.
	var pack:="player.pack"
	store.receive_into(pack,"charcoal",1,true)
	store.receive_into(pack,"river_sabre",game.rules.pack_capacity,true)
	var overflow:=store.entries(pack)
	check(overflow.size()>game.rules.pack_capacity and SaveManager.instance.save_game(3),"Overflow migration could not save")
	await fixture.close()
	game=await fixture.boot(true,true)
	store=game.session.inventory
	check(store.entries(pack)==overflow and store.item(uid).properties.doses==2,"Overflow migration lost identity or refilled a bottle")
	before=store.snapshot()
	check(store.receive_into(pack,"charcoal",1)==0 and store.receive_into(pack,"river_sabre",1)==0 and store.snapshot()==before,"Legacy overflow accepted new stock")
	store.remove_from(pack,"river_sabre",overflow.size()-game.rules.pack_capacity)
	check(store.occupied_slots(pack)==game.rules.pack_capacity and store.receive_into(pack,"charcoal",1)==1,"Legal stack merge stayed disabled after clearing overflow")
	check(SaveManager.instance.save_game(3),"Could not save after clearing overflow")
	all=SaveManager.instance.read_slot(3).data
	before=store.snapshot()
	bad=all.duplicate(true)
	bad.extensions[game.save_section].foundation.actors[merchant].truce="false"
	write_raw(SLOT,bad)
	write_raw(SLOT+".bak",bad)
	var protected_bytes:=FileAccess.get_file_as_bytes(SLOT)
	var region:=game.region_root
	game.reload_progress()
	check(SaveManager.instance.last_read.status==SaveRepository.Status.INVALID and game.region_root==region and store.snapshot()==before,"Invalid pair partially restored through reload")
	check(not SaveManager.instance.save_game(3) and FileAccess.get_file_as_bytes(SLOT)==protected_bytes and FileAccess.get_file_as_bytes(SLOT+".bak")==protected_bytes,"Save overwrote corrupt files")
	write_raw(SLOT+".bak",all)
	var backup_bytes:=FileAccess.get_file_as_bytes(SLOT+".bak")
	for path in ["magic_schema","foundation.schema","foundation.shortcut_schema","actor.provision_schema","magic.schema","effects.schema","production.schema","conversations.schema"]:
		var future:=all.duplicate(true)
		var progress: Dictionary=future.extensions[game.save_section]
		var domain: Dictionary=progress.foundation
		var actor: Dictionary=domain.actors[merchant]
		match path:
			"magic_schema":progress.magic_schema=2
			"foundation.schema":domain.schema=2
			"foundation.shortcut_schema":domain.shortcut_schema=2
			"actor.provision_schema":actor.provision_schema=2
			"magic.schema":actor.magic.schema=2
			"effects.schema":actor.effects.schema=2
			"production.schema":domain.production.schema=2
			"conversations.schema":domain.conversations.schema=2
		write_raw(SLOT,future)
		protected_bytes=FileAccess.get_file_as_bytes(SLOT)
		check(SaveManager.instance.read_slot(3).status==SaveRepository.Status.UNSUPPORTED_VERSION,"Newer schema fell back to an older backup: "+path)
		check(not SaveManager.instance.save_game(3) and FileAccess.get_file_as_bytes(SLOT)==protected_bytes,"Overwrote future campaign: "+path)
		check(FileAccess.get_file_as_bytes(SLOT+".bak")==backup_bytes,"Modified backup with newer primary: "+path)
	write_raw(SLOT,all)
	var newer_backup:=all.duplicate(true)
	newer_backup.extensions[game.save_section].foundation.production.schema=2
	write_raw(SLOT+".bak",newer_backup)
	protected_bytes=FileAccess.get_file_as_bytes(SLOT)
	backup_bytes=FileAccess.get_file_as_bytes(SLOT+".bak")
	check(SaveManager.instance.read_slot(3).status==SaveRepository.Status.VALID,"Newer backup prevented reading a valid primary")
	check(not SaveManager.instance.save_game(3) and FileAccess.get_file_as_bytes(SLOT)==protected_bytes and FileAccess.get_file_as_bytes(SLOT+".bak")==backup_bytes,"Replaced newer backup on save")
	await fixture.close()
	if failures.is_empty():print("PASS save integrity: typed actor values, physical locations, recovery, failed reload and future campaign schemas")
	quit(0 if failures.is_empty() else 1)

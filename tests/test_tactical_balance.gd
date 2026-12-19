extends SceneTree
const Awake=preload("res://tests/support/awakened_actor_fixture.gd")
const Fixture := preload("res://tests/support/mvp_fixture.gd")
var errors: Array[String] = []
func _init() -> void: call_deferred("run")
func check(value: bool, message: String) -> void:
	if not value:
		errors.append(message)
		push_error(message)

func steer(horizontal: int, north: bool) -> void:
	for key in ["move_left","move_right","move_up"]:
		Input.action_release(key)
	if north: Input.action_press("move_up")
	elif horizontal: Input.action_press("move_right" if horizontal>0 else "move_left")

func sidestep(player: Player, boss: Enemy) -> void:
	var warning:=boss.attack_preparation
	if warning.kind=="aoe" and warning.is_preparing():
		# Leave a half-cell margin past the locked warning, then keep this
		# safe row. The boss now approaches around the edge of the fire.
		steer(0,player.global_position.distance_to(warning.point)<warning.radius+WorldSpatialIndex.CELL_SIZE*.5)
	else:
		var offset:=boss.global_position-player.global_position
		# Track the flank to the weapon's reach without crossing the fire.
		steer(int(signf(offset.x)) if absf(offset.x)>8 and offset.length()>player.combat_component.attack_range+5 else 0,false)

func run() -> void:
	await compare(false)
	await compare(true)
	if errors.is_empty():print("PASS tactical balance: live AI, stationary storm exposure and matched evasive melee, retained guard saves at least 25HP")
	quit(0 if errors.is_empty() else 1)

func compare(moving: bool) -> void:
	var results: Array[Dictionary] = []
	for guarded in [false, true]:
		var fixture := Fixture.new(self)
		var game := await fixture.boot()
		check(Awake.awaken(game.player),"Magic-specific fixture could not establish explicit awakened eligibility")
		game.progress.choices.waterworks_choice = "cooling"
		game._change_region("boss")
		var player := game.player
		var boss := game.active_enemies[0]
		boss.rewards_enabled = false # Remove post-kill RNG; live AI and damage are unchanged.
		var sm := player.skill_manager
		sm.restrict_actions = false
		sm.combinations.learned_rules.echo_focus = true
		sm.combinations.supplies.grant({"echo_ink": 1})
		player.health_component.regen_rate = 0
		player.mana_component.mp_regen_rate = 0
		check(player.health_component.max_hp == 100 and player.mana_component.max_mp == 60 and boss.health_component.max_hp == 210, "Balance sample changed authored caps")
		if guarded:
			sm.equip_slot(0, sm.pool.get_skill("echo_mark"))
			sm.equip_slot(1, sm.pool.get_skill("focus"))
			check(sm.use_slot(0, player, Vector2.RIGHT), "Echo preparation failed")
			await create_timer(.5).timeout
			check(sm.use_slot(1, player, Vector2.RIGHT), "Guard preparation failed")
			await create_timer(.4).timeout
			check((player.get_node("BuffManager") as BuffManager).has_buff("resonant_guard"), "Guard did not actually activate")
		player.position = Vector2(0, -30)
		boss.position = Vector2(48, -30)
		var started := Engine.get_physics_frames()
		var interval := roundi(.65*Engine.physics_ticks_per_second)
		var deadline := started+14*Engine.physics_ticks_per_second
		var swings := 0
		var hits: Array[int]=[]
		var record_hit:=func(amount: int,periodic: bool):
			if not periodic:hits.append(amount)
		player.health_component.damaged.connect(record_hit)
		var saw_storm:=false
		while is_instance_valid(boss) and not player.health_component.is_dead and Engine.get_physics_frames()<deadline:
			player.combat_component.perform_melee_attack(player.global_position.direction_to(boss.global_position))
			swings += 1
			var next_swing:=mini(Engine.get_physics_frames()+interval,deadline)
			while Engine.get_physics_frames()<next_swing and is_instance_valid(boss) and not player.health_component.is_dead:
				if boss.attack_preparation.kind=="aoe":saw_storm=true
				if moving: sidestep(player,boss)
				await physics_frame
			steer(0,false)
		player.health_component.damaged.disconnect(record_hit)
		check(not hits.is_empty() and hits[0]==(9 if guarded else 15),"Guard did not reduce the first physical hit by 40%")
		if moving:
			check(saw_storm and player.position.distance_to(Vector2(0,-30))>80,"No movement in response to the storm")
		else:
			check((18 if guarded else 30) in hits,"Stationary melee did not take the aimed storm with expected mitigation")
		var result := {"guarded": guarded, "seconds": float(Engine.get_physics_frames() - started) / Engine.physics_ticks_per_second, "swings": swings, "hp": player.health_component.hp, "mp": player.mana_component.mp, "boss_hp": boss.health_component.hp if is_instance_valid(boss) else 0, "dead": player.health_component.is_dead}
		result["moving"]=moving
		result["hits"]=hits
		results.append(result)
		print("Live AI timed melee sample: " + JSON.stringify(result))
		check(player.combat_component.attack_damage == 18, "Balance sample did not use new melee damage")
		# Let the last 0.15 s hitbox retire after capturing the bounded sample.
		await create_timer(.2).timeout
		await fixture.close()
	# Since the boss targets the player's current ground, stationary actors
	# can both die. Compare their mitigation above and survival with equal movement.
	if not moving:
		check(results[0].mp==60 and results[1].mp==44,"Stationary pair spent unexpected mana")
		return
	check(not results[0].dead and results[0].boss_hp == 0 and results[0].hp <= 25, "Unprepared melee no longer carries the observed high health cost")
	check(results[1].hp >= results[0].hp + 25, "Retained guard lost its measurable defensive advantage")
	check(not results[1].dead and results[1].boss_hp == 0 and results[1].mp == 44, "Retaining defensive preparation did not create a viable alternative")

extends "res://tests/support/input_scene_probe.gd"
## Controlled recipes and inventory. The workbench itself receives real key and pointer events.
const Fixture=preload("res://tests/support/grayriver_fixture.gd")

func tap(code: Key) -> void:
	await key(code,true)
	await key(code,false)

func type_query(search: LineEdit,query: String,replace:=false) -> void:
	await point_click(search.get_global_rect().get_center())
	check(search.has_focus(),"Workbench search did not receive pointer focus")
	await tap(KEY_END)
	if replace:
		for i in range(search.text.length()): await tap(KEY_BACKSPACE)
	for character in query:
		await key(KEY_NONE,true,character.unicode_at(0))
		await key(KEY_NONE,false)
	check(search.has_focus(),"Rebuilding filtered recipes stole keyboard focus")

func action(id: String) -> Dictionary:
	return {"ui_action":"craft_recipe","recipe_id":id}

func run() -> void:
	root.size=Vector2i(960,600)
	var fixture:=Fixture.new(self)
	game=await fixture.boot()
	var store:=game.session.inventory
	var supplies:=game.survival.supplies
	game.session.fieldcraft.learn("player","skinning")
	supplies.known_recipes["resin_sprayer"]=true
	supplies.known_recipes["oil_bottle"]=true
	if supplies.count("clean_water")>0:
		check(supplies.pay({"clean_water":supplies.count("clean_water")}),"Could not isolate a single portion of water")
	supplies.grant({"beast_hide":1,"ash":1,"resin":3,"clean_water":1})
	var cloth:=store.count("player","cloth")
	var hide:=store.count("player","beast_hide")
	var ash:=store.count("player","ash")
	var resin:=store.count("player","resin")
	var water:=store.count("player","clean_water")
	var oil:=store.count("player","oil_bottle")
	var spray:=store.count("player","resin_sprayer")
	game.player.position=GrayriverGame.WORKBENCH+Vector2(0,35)
	game.player.get_node("Camera2D").reset_smoothing()
	await frames(8)
	await tap(KEY_F)
	var screen:=game.ui.modal.find_child("ExpeditionScreen",true,false) as ExpeditionScreen if is_instance_valid(game.ui.modal) else null
	check(screen!=null,"F did not open the workbench")
	if not screen:
		await fixture.close()
		quit(1)
		return

	await type_query(screen.search,"鞣制兽皮取布")
	var make_cloth:=button_by_identity(action("hide_bindings"))
	check(screen.rows.get_child_count()==1 and make_cloth!=null and make_cloth.text=="加工：布料" and not make_cloth.disabled,"Full recipe title did not select the cloth output")
	await type_query(screen.search,"错")
	check(screen.rows.get_child_count()==0 and screen.detail.find_children("*","Button",true,false).is_empty(),"No matches left a stale workbench action")
	check(screen.get_meta("selected_recipe","")=="","Empty results retained an old recipe")
	await tap(KEY_BACKSPACE)
	await click_identity(action("hide_bindings"))
	check(store.count("player","cloth")==cloth+2 and store.count("player","beast_hide")==hide-1 and store.count("player","ash")==ash-1,"Backspacing did not restore the matching recipe with its exact inputs")
	check(screen.search.text=="鞣制兽皮取布" and screen.status.text.contains("制成布料"),"Craft refresh lost the search or result message")

	await type_query(screen.search,"树脂",true)
	check(screen.rows.get_child_count()>1,"Raw material search did not include recipes using resin")
	await click_identity({"ui_action":"select_recipe","recipe_id":"oil_bottle"})
	var make_oil:=button_by_identity(action("oil_bottle"))
	check(make_oil!=null and make_oil.text=="加工：火油瓶" and not make_oil.disabled,"Clicking a recipe did not switch the active output")
	await point_click(screen.search.get_global_rect().get_center())
	await tap(KEY_END)
	await tap(KEY_BACKSPACE)
	check(screen.search.text=="树" and button_by_identity(action("oil_bottle"))!=null,"Widening the query reset a still-matching selection")
	await type_query(screen.search,"脂喷剂")
	var make_spray:=button_by_identity(action("resin_sprayer"))
	check(screen.rows.get_child_count()==1 and make_spray!=null and make_spray.text=="加工：树脂喷剂" and not make_spray.disabled,"Narrowing the search did not replace the oil bottle action")
	await click_identity(action("resin_sprayer"))
	check(store.count("player","resin")==resin-1 and store.count("player","clean_water")==water-1 and store.count("player","resin_sprayer")==spray+1 and store.count("player","oil_bottle")==oil,"Filtered craft spent materials or granted output for the wrong recipe")
	var refreshed:=button_by_identity(action("resin_sprayer"))
	check(screen.search.text=="树脂喷剂" and refreshed!=null and refreshed.disabled and screen.status.text.contains("制成树脂喷剂"),"Crafting did not refresh the filtered view after the last water was used")
	await capture("craft-search-after-use")
	await tap(KEY_ESCAPE)
	check(not is_instance_valid(game.ui.modal),"Esc did not close the workbench")
	await fixture.close()
	if failures.is_empty(): print("PASS craft search input: recipe, output, ingredients, empty results, switched selection and exact costs")
	quit(0 if failures.is_empty() else 1)

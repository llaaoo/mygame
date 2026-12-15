class_name ProductionDefinition
extends Resource
@export var id := ""
@export var actor_id := ""
@export var recipe: CraftingRecipe
@export var work_hours := 1.0
## Repeat one authored recipe as one indivisible workshop batch.
@export_range(1, 20) var recipe_runs := 1

func inputs() -> Dictionary:
	var costs:=recipe.inputs.duplicate()
	for key in costs: costs[key]*=recipe_runs
	return costs

func output_count() -> int:
	return recipe.output_count*recipe_runs

func outputs() -> Dictionary:
	return {recipe.output_id:output_count()}

func valid() -> bool:
	if recipe_runs<1 or recipe_runs>20: return false
	if id.is_empty() or actor_id.is_empty() or not recipe or not is_finite(work_hours) or work_hours<=0 or work_hours>24: return false
	if recipe.inputs.is_empty() or recipe.output_count<1 or recipe.output_count>999/recipe_runs or not ItemCatalog.default_catalog().definition(recipe.output_id): return false
	for key in recipe.inputs:
		if not key is String or not ItemCatalog.default_catalog().definition(key) or not recipe.inputs[key] is int or recipe.inputs[key]<1 or recipe.inputs[key]>999/recipe_runs: return false
	return true

--!strict
--[[
	PlotBuilder.Constructions.Decor (module serveur)
	Constructeur de la décoration, enregistré sous l'identifiant "decor" dans
	ConstructionBuilder par PlotBuilder. Plantes en pot et guirlandes lumineuses sur la
	façade (décoratives, sans collision). Le module ne décide de rien : l'achat et le prix
	sont gérés par ConstructionSlotService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Decor = {}

Decor.MODEL_NAME = "Decor"

local SLAB_TOP = Common.PLOT_TOP + 0.3

local PLANTS = {
	{ name = "PlantA", x = -10.6, z = 0.4, scale = 0.8, fruit = false },
	{ name = "PlantB", x = 10.6, z = 0.4, scale = 0.8, fruit = true },
	{ name = "PlantC", x = -10.5, z = -12.6, scale = 0.75, fruit = false },
	{ name = "PlantD", x = 10.5, z = -12.6, scale = 0.75, fruit = true },
}

function Decor.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Decor.MODEL_NAME

	-- 1. Plantes en pot aux angles de la salle.
	for _, spec in PLANTS do
		Common.createPottedPlant(
			model,
			spec.name,
			center + Vector3.new(spec.x, SLAB_TOP, spec.z),
			spec.scale,
			spec.fruit
		)
	end

	-- 2. Guirlande lumineuse le long de la façade (entre les deux angles du mur avant).
	Common.createStringLights(
		model,
		"FrontLights",
		center + Vector3.new(-11.2, SLAB_TOP + 6.5, 3.25),
		center + Vector3.new(11.2, SLAB_TOP + 6.5, 3.25),
		12,
		0.9,
		Common.COLOR_NEON_WARM,
		true
	)

	-- 3. Guirlande intérieure au-dessus du comptoir.
	Common.createStringLights(
		model,
		"CounterLights",
		center + Vector3.new(2.5, SLAB_TOP + 6.3, -0.5),
		center + Vector3.new(7.8, SLAB_TOP + 6.3, -0.5),
		6,
		0.5,
		Common.COLOR_NEON_RED,
		false
	)

	model.Parent = plot
	return { instance = model }
end

return Decor

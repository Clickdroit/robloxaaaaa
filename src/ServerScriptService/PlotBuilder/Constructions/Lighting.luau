--!strict
--[[
	PlotBuilder.Constructions.Lighting (module serveur)
	Constructeur de l'éclairage de la salle, enregistré sous l'identifiant "lighting" dans
	ConstructionBuilder par PlotBuilder. Trois suspensions chaudes sous la toiture, avec
	ampoules néon et lumières ponctuelles (décoratives). Le module ne décide de rien : l'achat
	et le prix sont gérés par ConstructionSlotService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Lighting = {}

Lighting.MODEL_NAME = "Lighting"

local SLAB_TOP = Common.PLOT_TOP + 0.3
local CEILING_Y = SLAB_TOP + 7.0
local COLOR_SHADE = Common.COLOR_IRON
local COLOR_BULB = Common.COLOR_WARM_LAMP

local LAMPS = {
	{ name = "A", x = -6.0, z = -2.5 },
	{ name = "B", x = 0.0, z = -5.5 },
	{ name = "C", x = 6.0, z = -2.5 },
}

function Lighting.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Lighting.MODEL_NAME

	local function at(x: number, y: number, z: number): Vector3
		return center + Vector3.new(x, y, z)
	end

	for _, lamp in LAMPS do
		-- Câble de suspension accroché sous la toiture.
		Common.createPart(
			model,
			"LampCord" .. lamp.name,
			Vector3.new(0.08, 1.7, 0.08),
			at(lamp.x, CEILING_Y - 0.85, lamp.z),
			COLOR_SHADE,
			Enum.Material.Metal
		)
		-- Abat-jour en métal sombre.
		Common.createUprightCylinder(
			model,
			"LampShade" .. lamp.name,
			1.6,
			0.45,
			at(lamp.x, CEILING_Y - 1.85, lamp.z),
			COLOR_SHADE,
			Enum.Material.Metal
		)
		-- Ampoule chaude et sa lumière (coupée puis rétablie par l'animation).
		local bulb = Common.createUprightCylinder(
			model,
			"LampBulb" .. lamp.name,
			1.0,
			0.28,
			at(lamp.x, CEILING_Y - 2.18, lamp.z),
			COLOR_BULB,
			Enum.Material.Neon
		)
		Common.addPointLight(bulb, "LampLight", COLOR_BULB, 1.1, 11)
	end

	model.Parent = plot
	return { instance = model }
end

return Lighting

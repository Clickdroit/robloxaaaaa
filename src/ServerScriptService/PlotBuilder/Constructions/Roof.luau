--!strict
--[[
	PlotBuilder.Constructions.Roof (module serveur)
	Constructeur de la toiture, enregistré sous l'identifiant "roof" dans ConstructionBuilder
	par PlotBuilder. Toit à deux pentes en tuiles terre cuite au-dessus des murs, avec faîtière,
	planches de rive et souche de cheminée (décoratif, sans collision). Le module ne décide de
	rien : l'achat et le prix sont gérés par ConstructionSlotService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Roof = {}

Roof.MODEL_NAME = "Roof"

local SLAB_TOP = Common.PLOT_TOP + 0.3
local WALL_HEIGHT = 7.0
local EAVE_Z = 3.65
local BACK_EAVE_Z = -14.65
local RIDGE_Z = -5.5
local RIDGE_Y = SLAB_TOP + WALL_HEIGHT + 2.9
local SLOPE_LENGTH = 9.65
local SLOPE_ANGLE = math.rad(18)

function Roof.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Roof.MODEL_NAME

	local function partCF(
		name: string,
		size: Vector3,
		rel: Vector3,
		angles: Vector3?,
		color: Color3,
		material: Enum.Material
	): Part
		local cf = CFrame.new(center + rel)
		if angles then
			cf = cf * CFrame.Angles(angles.X, angles.Y, angles.Z)
		end
		return Common.createPartCF(model, name, size, cf, color, material)
	end

	-- 1. Deux pentes de tuiles (sud et nord) qui se rejoignent à la faîtière.
	local slopeCenterY = RIDGE_Y - 1.4
	local slopeCenterZ = (EAVE_Z + RIDGE_Z) / 2
	local northSlopeCenterZ = (BACK_EAVE_Z + RIDGE_Z) / 2
	partCF(
		"RoofSlopeSouth",
		Vector3.new(25.6, 0.36, SLOPE_LENGTH),
		Vector3.new(0, slopeCenterY, slopeCenterZ),
		Vector3.new(SLOPE_ANGLE, 0, 0),
		Common.COLOR_ROOF_A,
		Enum.Material.Slate
	)
	partCF(
		"RoofSlopeNorth",
		Vector3.new(25.6, 0.36, SLOPE_LENGTH),
		Vector3.new(0, slopeCenterY, northSlopeCenterZ),
		Vector3.new(-SLOPE_ANGLE, 0, 0),
		Common.COLOR_ROOF_B,
		Enum.Material.Slate
	)
	-- Faîtière qui coiffe la jonction des pentes.
	partCF(
		"RoofRidge",
		Vector3.new(26.0, 0.5, 0.8),
		Vector3.new(0, RIDGE_Y + 0.05, RIDGE_Z),
		nil,
		Common.COLOR_ROOF_B,
		Enum.Material.Slate
	)

	-- 2. Planches de rive et souche de cheminée.
	partCF(
		"RoofFasciaSouth",
		Vector3.new(25.8, 0.55, 0.3),
		Vector3.new(0, SLAB_TOP + WALL_HEIGHT + 0.15, EAVE_Z + 0.1),
		nil,
		Common.COLOR_WOOD_DARK,
		Enum.Material.Wood
	)
	partCF(
		"RoofFasciaNorth",
		Vector3.new(25.8, 0.55, 0.3),
		Vector3.new(0, SLAB_TOP + WALL_HEIGHT + 0.15, BACK_EAVE_Z - 0.1),
		nil,
		Common.COLOR_WOOD_DARK,
		Enum.Material.Wood
	)
	partCF(
		"ChimneyStack",
		Vector3.new(1.5, 3.4, 1.5),
		Vector3.new(4.0, RIDGE_Y - 0.6, -9.5),
		nil,
		Common.COLOR_ACCENT_BRICK,
		Enum.Material.Brick
	)
	partCF(
		"ChimneyCap",
		Vector3.new(1.9, 0.3, 1.9),
		Vector3.new(4.0, RIDGE_Y + 1.25, -9.5),
		nil,
		Common.COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)

	model.Parent = plot
	return { instance = model }
end

return Roof

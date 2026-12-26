--!strict
--[[
	PlotBuilder.Foundation (module serveur)
	Constructeur de la fondation de la pizzeria (première construction du chantier).
	Enregistré dans ConstructionBuilder sous l'identifiant "foundation" par PlotBuilder.
	Construit une dalle de béton praticable avec sa bordure en terre cuite et son coffrage
	en bois (décoratif). Le module ne décide de rien : l'achat, le prix et le contrat
	sont gérés par StartupService (contrat first_stone, fondation offerte).
]]

local Common = require(script.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Foundation = {}

Foundation.MODEL_NAME = "Foundation"
-- Emprise de la future salle (zone de base) : centrée vers l'arrière de la parcelle.
Foundation.SLAB_SIZE = Vector3.new(24, 0.3, 17)
Foundation.SLAB_OFFSET = Vector3.new(0, Common.PLOT_TOP + 0.15, -5.5)

local COLOR_SLAB = Color3.fromRGB(214, 204, 188)
local COLOR_SLAB_EDGE = Common.COLOR_ACCENT_BRICK
local COLOR_FORMWORK = Common.COLOR_WOOD_MED
local COLOR_FORMWORK_DARK = Common.COLOR_WOOD_DARK

-- Construit la fondation dans le contexte de parcelle fourni par ConstructionBuilder.
function Foundation.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local size = Foundation.SLAB_SIZE
	local slabCenter = center + Foundation.SLAB_OFFSET

	local model = Instance.new("Model")
	model.Name = Foundation.MODEL_NAME

	-- 1. Dalle principale : seule pièce qui porte le joueur (le reste est décoratif).
	local slab = Common.createSolid(model, "Slab", size, slabCenter, COLOR_SLAB, Enum.Material.Concrete, nil, false)
	model.PrimaryPart = slab

	-- 2. Bordure en terre cuite posée sur le pourtour de la dalle (repère visuel de la salle).
	local topY = size.Y / 2 + 0.03
	local edgeThickness = 0.4
	local halfX = size.X / 2
	local halfZ = size.Z / 2
	Common.createPart(
		model,
		"EdgeNorth",
		Vector3.new(size.X + 0.3, 0.06, edgeThickness),
		slabCenter + Vector3.new(0, topY, -halfZ),
		COLOR_SLAB_EDGE,
		Enum.Material.Brick
	)
	Common.createPart(
		model,
		"EdgeSouth",
		Vector3.new(size.X + 0.3, 0.06, edgeThickness),
		slabCenter + Vector3.new(0, topY, halfZ),
		COLOR_SLAB_EDGE,
		Enum.Material.Brick
	)
	Common.createPart(
		model,
		"EdgeWest",
		Vector3.new(edgeThickness, 0.06, size.Z - edgeThickness),
		slabCenter + Vector3.new(-halfX, topY, 0),
		COLOR_SLAB_EDGE,
		Enum.Material.Brick
	)
	Common.createPart(
		model,
		"EdgeEast",
		Vector3.new(edgeThickness, 0.06, size.Z - edgeThickness),
		slabCenter + Vector3.new(halfX, topY, 0),
		COLOR_SLAB_EDGE,
		Enum.Material.Brick
	)

	-- 3. Coffrage en bois autour de la dalle (vestige du chantier, purement décoratif).
	local formHeight = 0.4
	local formThickness = 0.16
	local formY = -size.Y / 2 + formHeight / 2
	Common.createPart(
		model,
		"FormworkNorth",
		Vector3.new(size.X + 0.6, formHeight, formThickness),
		slabCenter + Vector3.new(0, formY, -halfZ - formThickness / 2),
		COLOR_FORMWORK,
		Enum.Material.WoodPlanks
	)
	Common.createPart(
		model,
		"FormworkSouth",
		Vector3.new(size.X + 0.6, formHeight, formThickness),
		slabCenter + Vector3.new(0, formY, halfZ + formThickness / 2),
		COLOR_FORMWORK,
		Enum.Material.WoodPlanks
	)
	Common.createPart(
		model,
		"FormworkWest",
		Vector3.new(formThickness, formHeight, size.Z + 0.6),
		slabCenter + Vector3.new(-halfX - formThickness / 2, formY, 0),
		COLOR_FORMWORK_DARK,
		Enum.Material.WoodPlanks
	)
	Common.createPart(
		model,
		"FormworkEast",
		Vector3.new(formThickness, formHeight, size.Z + 0.6),
		slabCenter + Vector3.new(halfX + formThickness / 2, formY, 0),
		COLOR_FORMWORK_DARK,
		Enum.Material.WoodPlanks
	)

	-- 4. Piquets d'angle (repères de chantier).
	for _, corner in
		{
			{ name = "CornerNW", x = -halfX, z = -halfZ },
			{ name = "CornerNE", x = halfX, z = -halfZ },
			{ name = "CornerSW", x = -halfX, z = halfZ },
			{ name = "CornerSE", x = halfX, z = halfZ },
		}
	do
		Common.createPart(
			model,
			corner.name,
			Vector3.new(0.24, 1.3, 0.24),
			slabCenter + Vector3.new(corner.x, 0.65, corner.z),
			COLOR_FORMWORK_DARK,
			Enum.Material.Wood
		)
	end

	model.Parent = plot
	return { instance = model, anchors = { Slab = slab } }
end

return Foundation

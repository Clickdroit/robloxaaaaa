--!strict
--[[
	PlotBuilder.Constructions.Terrace (module serveur)
	Constructeur de la terrasse, enregistré sous l'identifiant "terrace" dans
	ConstructionBuilder par PlotBuilder. Plateforme en bois devant la salle, garde-corps,
	planters et quatre tables bistrot (repères clients Table3 à Table6 dans le dossier
	« TableSpots »). Les tables sont enfants du modèle « Terrace » (hologramme et animation
	progressifs fidèles). Le module ne décide de rien : l'achat et le prix sont gérés par
	ConstructionSlotService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local TableSet = require(script.Parent.Parent:WaitForChild("TableSet"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Terrace = {}

Terrace.MODEL_NAME = "Terrace"

local FLOOR_Y = Common.PLOT_TOP
local DECK_CENTER_X = 8.5
local DECK_CENTER_Z = 12.6
local DECK_WIDTH = 9.0
local DECK_DEPTH = 6.0
local COLOR_WOOD = Common.COLOR_PATIO_WOOD
local COLOR_POST = Common.COLOR_WOOD_DARK

local TABLES = {
	{ x = 6.3, z = 11.5 },
	{ x = 10.7, z = 11.5 },
	{ x = 6.3, z = 13.9 },
	{ x = 10.7, z = 13.9 },
}

function Terrace.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Terrace.MODEL_NAME

	local function at(x: number, y: number, z: number): Vector3
		return center + Vector3.new(x, y, z)
	end
	local function decor(
		name: string,
		size: Vector3,
		x: number,
		y: number,
		z: number,
		color: Color3,
		material: Enum.Material
	): Part
		return Common.createPart(model, name, size, at(x, y, z), color, material)
	end

	-- 1. Plateforme en bois (fine, décorative : les clients marchent à la même hauteur que
	--    sur le terrain) et liserés de finition.
	decor(
		"Deck",
		Vector3.new(DECK_WIDTH, 0.06, DECK_DEPTH),
		DECK_CENTER_X,
		FLOOR_Y + 0.03,
		DECK_CENTER_Z,
		COLOR_WOOD,
		Enum.Material.WoodPlanks
	)
	local halfW = DECK_WIDTH / 2
	local halfD = DECK_DEPTH / 2
	decor(
		"DeckTrimNorth",
		Vector3.new(DECK_WIDTH + 0.2, 0.12, 0.22),
		DECK_CENTER_X,
		FLOOR_Y + 0.06,
		DECK_CENTER_Z - halfD,
		COLOR_POST,
		Enum.Material.Wood
	)
	decor(
		"DeckTrimSouth",
		Vector3.new(DECK_WIDTH + 0.2, 0.12, 0.22),
		DECK_CENTER_X,
		FLOOR_Y + 0.06,
		DECK_CENTER_Z + halfD,
		COLOR_POST,
		Enum.Material.Wood
	)
	decor(
		"DeckTrimWest",
		Vector3.new(0.22, 0.12, DECK_DEPTH),
		DECK_CENTER_X - halfW,
		FLOOR_Y + 0.06,
		DECK_CENTER_Z,
		COLOR_POST,
		Enum.Material.Wood
	)
	decor(
		"DeckTrimEast",
		Vector3.new(0.22, 0.12, DECK_DEPTH),
		DECK_CENTER_X + halfW,
		FLOOR_Y + 0.06,
		DECK_CENTER_Z,
		COLOR_POST,
		Enum.Material.Wood
	)

	-- 2. Poteaux du garde-corps (ouverture au nord-ouest pour entrer depuis la salle).
	local postHeight = 1.5
	local postY = FLOOR_Y + postHeight / 2
	local postPositions = {
		DECK_CENTER_X - halfW,
		DECK_CENTER_Z + halfD,
		DECK_CENTER_X,
		DECK_CENTER_Z + halfD,
		DECK_CENTER_X + halfW,
		DECK_CENTER_Z + halfD,
		DECK_CENTER_X + halfW,
		DECK_CENTER_Z,
		DECK_CENTER_X + halfW,
		DECK_CENTER_Z - halfD,
		DECK_CENTER_X - halfW,
		DECK_CENTER_Z - halfD,
	}
	for index = 1, 6 do
		local px = postPositions[index * 2 - 1]
		local pz = postPositions[index * 2]
		decor("RailPost" .. index, Vector3.new(0.2, postHeight, 0.2), px, postY, pz, COLOR_POST, Enum.Material.Wood)
	end

	-- 3. Lisses hautes du garde-corps (côté sud, est et ouest).
	decor(
		"RailTopSouth",
		Vector3.new(DECK_WIDTH, 0.16, 0.18),
		DECK_CENTER_X,
		FLOOR_Y + postHeight,
		DECK_CENTER_Z + halfD,
		COLOR_POST,
		Enum.Material.Wood
	)
	decor(
		"RailTopEast",
		Vector3.new(0.18, 0.16, DECK_DEPTH),
		DECK_CENTER_X + halfW,
		FLOOR_Y + postHeight,
		DECK_CENTER_Z,
		COLOR_POST,
		Enum.Material.Wood
	)
	decor(
		"RailTopWest",
		Vector3.new(0.18, 0.16, DECK_DEPTH),
		DECK_CENTER_X - halfW,
		FLOOR_Y + postHeight,
		DECK_CENTER_Z,
		COLOR_POST,
		Enum.Material.Wood
	)
	decor(
		"RailTopNorth",
		Vector3.new(DECK_WIDTH, 0.16, 0.18),
		DECK_CENTER_X,
		FLOOR_Y + postHeight,
		DECK_CENTER_Z - halfD,
		COLOR_POST,
		Enum.Material.Wood
	)

	-- 4. Planters décoratifs aux angles de la terrasse.
	Common.createPottedPlant(
		model,
		"TerracePlantA",
		center + Vector3.new(DECK_CENTER_X + halfW - 0.2, FLOOR_Y, DECK_CENTER_Z + halfD - 0.2),
		0.7,
		true
	)
	Common.createPottedPlant(
		model,
		"TerracePlantB",
		center + Vector3.new(DECK_CENTER_X - halfW + 0.2, FLOOR_Y, DECK_CENTER_Z + halfD - 0.2),
		0.7,
		false
	)

	-- 5. Quatre tables bistrot compactes (repères clients Table3 à Table6), enfants du modèle
	--    « Terrace » : elles apparaissent avec lui dans l'hologramme et l'animation.
	for offset, pos in TABLES do
		TableSet.buildTable(plot, center, pos.x, pos.z, offset + 2, FLOOR_Y, true, model)
	end

	model.Parent = plot
	return { instance = model }
end

return Terrace

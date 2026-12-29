--!strict
--[[
	PlotBuilder.Constructions.DiningRoom (module serveur)
	Constructeur de la salle supplémentaire, enregistré sous l'identifiant "diningRoom" dans
	ConstructionBuilder par PlotBuilder. Annexe ouverte sur le terrain (à gauche) : dalle,
	murets, toit plat, suspension et deux tables bistrot compactes (repères clients Table7 et
	Table8 dans le dossier « TableSpots »). Les tables sont enfants du modèle « DiningRoom »
	(hologramme et animation progressifs fidèles). Le module ne décide de rien : l'achat et
	le prix sont gérés par ConstructionSlotService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local TableSet = require(script.Parent.Parent:WaitForChild("TableSet"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local DiningRoom = {}

DiningRoom.MODEL_NAME = "DiningRoom"

local FLOOR_Y = Common.PLOT_TOP
local CENTER_X = -13.8
local CENTER_Z = -6.0
local HALF_W = 2.2
local HALF_D = 3.5
local WALL_HEIGHT = 3.0
local COLOR_POST = Common.COLOR_WOOD_DARK
local COLOR_WALL = Common.COLOR_STUCCO_PANEL
local COLOR_WARM_LAMP = Common.COLOR_WARM_LAMP

local TABLES = {
	{ x = CENTER_X, z = -4.1 },
	{ x = CENTER_X, z = -7.9 },
}

function DiningRoom.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = DiningRoom.MODEL_NAME

	local function at(dx: number, dy: number, dz: number): Vector3
		return center + Vector3.new(CENTER_X + dx, FLOOR_Y + dy, CENTER_Z + dz)
	end
	local function decor(
		name: string,
		size: Vector3,
		dx: number,
		dy: number,
		dz: number,
		color: Color3,
		material: Enum.Material
	): Part
		return Common.createPart(model, name, size, at(dx, dy, dz), color, material)
	end

	-- 1. Dalle, poteaux et murets (côté salle laissé ouvert).
	decor(
		"DiningFloor",
		Vector3.new(HALF_W * 2 + 0.4, 0.06, HALF_D * 2 + 0.4),
		0,
		0.03,
		0,
		Common.COLOR_FLOOR,
		Enum.Material.Concrete
	)
	for _, corner in
		{
			{ name = "NW", x = -HALF_W, z = -HALF_D },
			{ name = "NE", x = HALF_W, z = -HALF_D },
			{ name = "SW", x = -HALF_W, z = HALF_D },
			{ name = "SE", x = HALF_W, z = HALF_D },
		}
	do
		decor(
			"Post" .. corner.name,
			Vector3.new(0.24, WALL_HEIGHT, 0.24),
			corner.x,
			WALL_HEIGHT / 2,
			corner.z,
			COLOR_POST,
			Enum.Material.Wood
		)
	end
	decor("WallNorth", Vector3.new(HALF_W * 2, 1.4, 0.2), 0, 0.7, -HALF_D, COLOR_WALL, Enum.Material.Plaster)
	decor("WallSouth", Vector3.new(HALF_W * 2, 1.4, 0.2), 0, 0.7, HALF_D, COLOR_WALL, Enum.Material.Plaster)
	decor("WallWest", Vector3.new(0.2, 1.4, HALF_D * 2), -HALF_W, 0.7, 0, COLOR_WALL, Enum.Material.Plaster)

	-- 2. Toit plat et sa bordure.
	decor(
		"DiningRoof",
		Vector3.new(HALF_W * 2 + 0.6, 0.22, HALF_D * 2 + 0.6),
		0,
		WALL_HEIGHT + 0.11,
		0,
		Common.COLOR_ROOF_A,
		Enum.Material.Slate
	)
	decor(
		"RoofTrim",
		Vector3.new(HALF_W * 2 + 0.9, 0.2, HALF_D * 2 + 0.9),
		0,
		WALL_HEIGHT - 0.05,
		0,
		COLOR_POST,
		Enum.Material.Wood
	)

	-- 3. Suspension centrale.
	decor("LampCord", Vector3.new(0.08, 1.2, 0.08), 0, WALL_HEIGHT - 0.65, 0, Common.COLOR_IRON, Enum.Material.Metal)
	decor("LampShade", Vector3.new(1.3, 0.35, 1.3), 0, WALL_HEIGHT - 1.35, 0, Common.COLOR_IRON, Enum.Material.Metal)
	local bulb =
		decor("LampBulb", Vector3.new(0.8, 0.22, 0.8), 0, WALL_HEIGHT - 1.6, 0, COLOR_WARM_LAMP, Enum.Material.Neon)
	Common.addPointLight(bulb, "LampLight", COLOR_WARM_LAMP, 1.0, 10)

	-- 4. Deux tables bistrot compactes (repères clients Table7 et Table8), enfants du modèle
	--    « DiningRoom » : elles apparaissent avec lui dans l'hologramme et l'animation.
	for offset, pos in TABLES do
		TableSet.buildTable(plot, center, pos.x, pos.z, offset + 6, FLOOR_Y, true, model)
	end

	model.Parent = plot
	return { instance = model }
end

return DiningRoom

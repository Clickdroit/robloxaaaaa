--!strict
--[[
	PlotBuilder.Constructions.Storage (module serveur)
	Constructeur du local de stockage, enregistré sous l'identifiant "storage" dans
	ConstructionBuilder par PlotBuilder. Annexe ouverte sur le terrain (à droite) : poteaux,
	parois, toit plat, étagères, caisses et tonneau (décoratifs, sans collision). Le module
	ne décide de rien : l'achat, le prix et le Prestige sont gérés par ConstructionSlotService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Storage = {}

Storage.MODEL_NAME = "Storage"

local FLOOR_Y = Common.PLOT_TOP
local CENTER_X = 13.2
local CENTER_Z = -12.0
local HALF_W = 2.1
local HALF_D = 2.0
local WALL_HEIGHT = 3.4
local COLOR_POST = Common.COLOR_WOOD_DARK
local COLOR_WALL = Common.COLOR_STUCCO_PANEL
local COLOR_CRATE = Common.COLOR_WOOD_LIGHT

function Storage.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Storage.MODEL_NAME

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
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		return Common.createPart(model, name, size, at(dx, dy, dz), color, material, shape)
	end
	local function box(name: string, size: Vector3, pos: Vector3, color: Color3, material: Enum.Material): Part
		return Common.createPart(model, name, size, at(pos.X, pos.Y, pos.Z), color, material)
	end

	-- 1. Structure : dalle, poteaux et parois (ouvert côté salle, à l'ouest).
	decor(
		"StorageFloor",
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
		box(
			"Post" .. corner.name,
			Vector3.new(0.24, WALL_HEIGHT, 0.24),
			Vector3.new(corner.x, WALL_HEIGHT / 2, corner.z),
			COLOR_POST,
			Enum.Material.Wood
		)
	end
	decor(
		"WallNorth",
		Vector3.new(HALF_W * 2, WALL_HEIGHT, 0.2),
		0,
		WALL_HEIGHT / 2,
		-HALF_D,
		COLOR_WALL,
		Enum.Material.Plaster
	)
	decor(
		"WallWest",
		Vector3.new(0.2, WALL_HEIGHT, HALF_D * 2),
		-HALF_W,
		WALL_HEIGHT / 2,
		0,
		COLOR_WALL,
		Enum.Material.Plaster
	)
	decor(
		"WallEast",
		Vector3.new(0.2, WALL_HEIGHT, HALF_D * 2),
		HALF_W,
		WALL_HEIGHT / 2,
		0,
		COLOR_WALL,
		Enum.Material.Plaster
	)

	-- 2. Toit plat, étagères et marchandises.
	decor(
		"StorageRoof",
		Vector3.new(HALF_W * 2 + 0.6, 0.22, HALF_D * 2 + 0.6),
		0,
		WALL_HEIGHT + 0.11,
		0,
		Common.COLOR_ROOF_B,
		Enum.Material.Slate
	)
	decor(
		"ShelfNorth",
		Vector3.new(HALF_W * 2 - 0.5, 0.14, 0.7),
		0,
		1.3,
		-HALF_D + 0.55,
		Common.COLOR_WOOD_MED,
		Enum.Material.Wood
	)
	decor(
		"ShelfNorthTop",
		Vector3.new(HALF_W * 2 - 0.5, 0.14, 0.7),
		0,
		2.2,
		-HALF_D + 0.55,
		Common.COLOR_WOOD_MED,
		Enum.Material.Wood
	)
	box(
		"CrateA",
		Vector3.new(1.2, 1.0, 1.1),
		Vector3.new(HALF_W - 0.8, 0.53, -HALF_D + 1.9),
		COLOR_CRATE,
		Enum.Material.WoodPlanks
	)
	box(
		"CrateB",
		Vector3.new(1.0, 0.9, 1.0),
		Vector3.new(HALF_W - 0.75, 1.0, -HALF_D + 0.15),
		Common.COLOR_WOOD_MED,
		Enum.Material.WoodPlanks
	)
	box(
		"CrateC",
		Vector3.new(1.0, 0.85, 1.05),
		Vector3.new(HALF_W - 0.8, 0.45, -HALF_D + 1.9),
		Common.COLOR_WOOD_MED,
		Enum.Material.WoodPlanks
	)
	-- Caisses sur l'étagère et tonneau de farine.
	box(
		"ShelfBoxA",
		Vector3.new(0.9, 0.6, 0.6),
		Vector3.new(-0.8, 1.68, -HALF_D + 0.55),
		COLOR_CRATE,
		Enum.Material.WoodPlanks
	)
	box(
		"ShelfBoxB",
		Vector3.new(0.8, 0.5, 0.6),
		Vector3.new(0.4, 1.63, -HALF_D + 0.55),
		Common.COLOR_CREAM,
		Enum.Material.SmoothPlastic
	)
	decor(
		"Barrel",
		Vector3.new(1.2, 1.3, 1.2),
		-HALF_W + 0.9,
		0.68,
		1.2,
		Common.COLOR_WOOD_MED,
		Enum.Material.WoodPlanks
	)

	model.Parent = plot
	return { instance = model }
end

return Storage

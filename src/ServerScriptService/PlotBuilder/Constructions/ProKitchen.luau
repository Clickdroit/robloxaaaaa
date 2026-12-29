--!strict
--[[
	PlotBuilder.Constructions.ProKitchen (module serveur)
	Constructeur de la cuisine professionnelle, enregistré sous l'identifiant "proKitchen"
	dans ConstructionBuilder par PlotBuilder. Annexe ouverte sur le terrain (à droite) :
	piano de cuisson, hotte, plan de travail, réfrigérateur et étagères (décoratifs, sans
	collision). Le module ne décide de rien : l'achat, le prix et le Prestige sont gérés par
	ConstructionSlotService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local ProKitchen = {}

ProKitchen.MODEL_NAME = "ProKitchen"

local FLOOR_Y = Common.PLOT_TOP
local CENTER_X = 13.2
local CENTER_Z = -5.5
local HALF_W = 2.1
local HALF_D = 2.0
local WALL_HEIGHT = 3.6
local COLOR_POST = Common.COLOR_WOOD_DARK
local COLOR_STEEL = Color3.fromRGB(196, 200, 206)
local COLOR_STEEL_DARK = Color3.fromRGB(92, 96, 104)

function ProKitchen.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = ProKitchen.MODEL_NAME

	local function pos(dx: number, dy: number, dz: number): Vector3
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
		return Common.createPart(model, name, size, pos(dx, dy, dz), color, material, shape)
	end

	-- 1. Structure : dalle, poteaux, parois et toit plat.
	decor(
		"KitchenFloor",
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
	decor(
		"WallNorth",
		Vector3.new(HALF_W * 2, WALL_HEIGHT, 0.2),
		0,
		WALL_HEIGHT / 2,
		-HALF_D,
		Common.COLOR_STUCCO,
		Enum.Material.Plaster
	)
	decor(
		"WallEast",
		Vector3.new(0.2, WALL_HEIGHT, HALF_D * 2),
		HALF_W,
		WALL_HEIGHT / 2,
		0,
		Common.COLOR_STUCCO,
		Enum.Material.Plaster
	)
	decor(
		"KitchenRoof",
		Vector3.new(HALF_W * 2 + 0.6, 0.22, HALF_D * 2 + 0.6),
		0,
		WALL_HEIGHT + 0.11,
		0,
		Common.COLOR_ROOF_B,
		Enum.Material.Slate
	)

	-- 2. Piano de cuisson, brûleurs et four de secours.
	decor("Stove", Vector3.new(1.8, 1.5, 1.2), HALF_W - 1.1, 0.78, -HALF_D + 1.0, COLOR_STEEL, Enum.Material.Metal)
	decor(
		"OvenDoor",
		Vector3.new(1.0, 0.6, 0.1),
		HALF_W - 1.1,
		0.9,
		-HALF_D + 1.65,
		COLOR_STEEL_DARK,
		Enum.Material.Metal
	)
	decor(
		"Burner1",
		Vector3.new(0.6, 0.08, 0.6),
		HALF_W - 1.5,
		1.56,
		-HALF_D + 1.0,
		Common.COLOR_FIRE,
		Enum.Material.Neon
	)
	decor(
		"Burner2",
		Vector3.new(0.6, 0.08, 0.6),
		HALF_W - 0.7,
		1.56,
		-HALF_D + 1.0,
		Common.COLOR_FIRE,
		Enum.Material.Neon
	)

	-- 3. Hotte aspirante et conduite.
	decor("Hood", Vector3.new(2.2, 0.5, 1.4), HALF_W - 1.1, 2.6, -HALF_D + 1.0, COLOR_STEEL, Enum.Material.Metal)
	decor(
		"HoodDuct",
		Vector3.new(0.6, 0.9, 0.6),
		HALF_W - 1.1,
		3.25,
		-HALF_D + 0.6,
		COLOR_STEEL_DARK,
		Enum.Material.Metal
	)

	-- 4. Plan de travail, réfrigérateur, étagère et casseroles.
	decor(
		"PrepTable",
		Vector3.new(1.9, 0.14, 0.9),
		-HALF_W + 1.3,
		1.9,
		-HALF_D + 0.6,
		Common.COLOR_STONE_TRIM,
		Enum.Material.Marble
	)
	decor(
		"PrepLegWest",
		Vector3.new(0.12, 1.9, 0.12),
		-HALF_W + 0.5,
		0.95,
		-HALF_D + 0.3,
		COLOR_STEEL_DARK,
		Enum.Material.Metal
	)
	decor(
		"PrepLegEast",
		Vector3.new(0.12, 1.9, 0.12),
		-HALF_W + 2.0,
		0.95,
		-HALF_D + 0.3,
		COLOR_STEEL_DARK,
		Enum.Material.Metal
	)
	decor("Fridge", Vector3.new(1.2, 2.3, 1.1), -HALF_W + 0.85, 1.18, HALF_D - 0.8, COLOR_STEEL, Enum.Material.Metal)
	decor(
		"FridgeHandle",
		Vector3.new(0.1, 0.8, 0.1),
		-HALF_W + 0.25,
		1.4,
		HALF_D - 0.2,
		COLOR_STEEL_DARK,
		Enum.Material.Metal
	)
	decor(
		"KitchenShelf",
		Vector3.new(1.4, 0.12, 0.6),
		-HALF_W + 1.3,
		2.6,
		-HALF_D + 0.45,
		Common.COLOR_WOOD_MED,
		Enum.Material.Wood
	)
	decor(
		"Pot1",
		Vector3.new(0.55, 0.4, 0.55),
		-HALF_W + 1.0,
		2.05,
		-HALF_D + 0.6,
		COLOR_STEEL_DARK,
		Enum.Material.Metal
	)
	decor("Pot2", Vector3.new(0.45, 0.35, 0.45), -HALF_W + 1.7, 2.0, -HALF_D + 0.6, COLOR_STEEL, Enum.Material.Metal)

	model.Parent = plot
	return { instance = model }
end

return ProKitchen

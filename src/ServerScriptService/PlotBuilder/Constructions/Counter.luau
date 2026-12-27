--!strict
--[[
	PlotBuilder.Constructions.Counter (module serveur)
	Constructeur du comptoir du chantier (contrat kitchen, 25 €), enregistré sous
	l'identifiant "counter" dans ConstructionBuilder par PlotBuilder.
	Comptoir de service en briques et marbre posé dans la salle, avec ses accessoires
	(planche à pâte, sauce, boîtes à pizza, caisse). Le module ne décide de rien : l'achat,
	le prix et le contrat sont gérés par ConstructionService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Counter = {}

Counter.MODEL_NAME = "Counter"

local PLOT_TOP = Common.PLOT_TOP
local SLAB_TOP = PLOT_TOP + 0.3

-- Position du comptoir dans la salle : côté droit, face à l'entrée.
local COUNTER_X = 5.0
local COUNTER_Z = -1.0

-- Construit le comptoir dans le contexte de parcelle fourni par ConstructionBuilder.
function Counter.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Counter.MODEL_NAME

	local origin = center + Vector3.new(COUNTER_X, SLAB_TOP, COUNTER_Z)
	local function at(dx: number, dy: number, dz: number): Vector3
		return origin + Vector3.new(dx, dy, dz)
	end
	local function decor(
		name: string,
		size: Vector3,
		dx: number,
		dy: number,
		dz: number,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		castShadow: boolean?
	): Part
		return Common.createPart(model, name, size, at(dx, dy, dz), color, material, shape, nil, castShadow)
	end

	-- 1. Structure du comptoir : ce sont les seules pièces qui bloquent le joueur.
	Common.createSolid(
		model,
		"ToeKick",
		Vector3.new(5.8, 0.24, 1.2),
		at(0, 0.12, 0),
		Common.COLOR_PLINTH,
		Enum.Material.Slate
	)
	local base = Common.createSolid(
		model,
		"Base",
		Vector3.new(6.0, 2.4, 1.4),
		at(0, 1.44, 0),
		Common.COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	Common.createSolid(
		model,
		"Top",
		Vector3.new(6.4, 0.26, 1.8),
		at(0, 2.77, 0),
		Common.COLOR_STONE_TRIM,
		Enum.Material.Marble
	)

	-- 2. Panneaux de bois sculptés sur la façade avant du comptoir.
	for index = 0, 3 do
		decor(
			"CounterRelief" .. (index + 1),
			Vector3.new(1.18, 1.5, 0.1),
			-2.1 + index * 1.4,
			1.42,
			0.72,
			Common.COLOR_WOOD_MED,
			Enum.Material.WoodPlanks
		)
	end

	-- 3. Accessoires de préparation sur le plateau (décoratifs, sans collision).
	--    Planche à pâte, boule de pâte et rouleau.
	decor(
		"DoughBoard",
		Vector3.new(1.35, 0.1, 0.95),
		-1.85,
		2.95,
		0.15,
		Common.COLOR_WOOD_LIGHT,
		Enum.Material.WoodPlanks
	)
	decor(
		"DoughBall",
		Vector3.new(0.5, 0.5, 0.5),
		-1.85,
		3.2,
		0.15,
		Color3.fromRGB(248, 232, 194),
		Enum.Material.SmoothPlastic,
		Enum.PartType.Ball
	)
	Common.createPartCF(
		model,
		"RollingPin",
		Vector3.new(0.95, 0.16, 0.16),
		CFrame.new(at(-0.85, 3.03, 0.2)) * CFrame.Angles(0, math.rad(24), 0),
		Common.COLOR_WOOD_MED,
		Enum.Material.Wood,
		Enum.PartType.Cylinder
	)

	--    Sauce tomate, bol de farine et pile de boîtes à pizza.
	Common.createUprightCylinder(
		model,
		"SauceJar",
		0.44,
		0.62,
		at(0.7, 3.21, -0.35),
		Common.COLOR_ITALY_RED,
		Enum.Material.Glass
	)
	Common.createUprightCylinder(
		model,
		"FlourBowl",
		0.62,
		0.3,
		at(1.55, 3.05, 0.3),
		Common.COLOR_ITALY_WHITE,
		Enum.Material.SmoothPlastic
	)
	for index = 0, 2 do
		decor(
			"PizzaBox" .. (index + 1),
			Vector3.new(1.1, 0.16, 1.1),
			2.45,
			2.98 + index * 0.17,
			0,
			Color3.fromRGB(234, 214, 184),
			Enum.Material.SmoothPlastic
		)
	end
	decor("BoxStripe", Vector3.new(0.8, 0.03, 0.28), 2.45, 3.41, 0, Common.COLOR_ITALY_RED, Enum.Material.SmoothPlastic)

	--    Caisse enregistreuse tournée vers les clients (façade avant).
	decor("RegisterBase", Vector3.new(0.8, 0.45, 0.6), -2.55, 3.125, -0.35, Common.COLOR_IRON, Enum.Material.Metal)
	decor("RegisterStand", Vector3.new(0.14, 0.22, 0.14), -2.55, 3.45, -0.42, Common.COLOR_IRON, Enum.Material.Metal)
	decor(
		"RegisterScreen",
		Vector3.new(0.64, 0.42, 0.1),
		-2.55,
		3.58,
		-0.45,
		Color3.fromRGB(110, 212, 238),
		Enum.Material.Neon
	)

	model.Parent = plot
	return { instance = model, anchors = { Counter = base } }
end

return Counter

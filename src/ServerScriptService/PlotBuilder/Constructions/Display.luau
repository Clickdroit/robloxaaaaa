--!strict
--[[
	PlotBuilder.Constructions.Display (module serveur)
	Constructeur du présentoir du chantier (contrat open_service, 20 €), enregistré sous
	l'identifiant "display" dans ConstructionBuilder par PlotBuilder.
	Vitrine à pizzas en bois et verre posée dans la salle : meuble, plateau, vitrine, pizzas
	exposées et enseigne « PRÉSENTOIR ». Le module ne décide de rien : l'achat, le prix et le
	contrat sont gérés par ConstructionService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Display = {}

Display.MODEL_NAME = "Display"

local PLOT_TOP = Common.PLOT_TOP
local SLAB_TOP = PLOT_TOP + 0.3
local COLOR_GLASS = Color3.fromRGB(196, 228, 238)

-- Position du présentoir dans la salle : côté droit, derrière le comptoir.
local DISPLAY_X = 7.8
local DISPLAY_Z = -6.5

-- Construit le présentoir dans le contexte de parcelle fourni par ConstructionBuilder.
function Display.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Display.MODEL_NAME

	local origin = center + Vector3.new(DISPLAY_X, SLAB_TOP, DISPLAY_Z)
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

	-- 1. Meuble, plateau et cadre supérieur (le meuble et le plateau bloquent le joueur).
	Common.createSolid(
		model,
		"ToeKick",
		Vector3.new(4.9, 0.18, 2.5),
		at(0, 0.09, 0),
		Common.COLOR_IRON,
		Enum.Material.Metal
	)
	Common.createSolid(
		model,
		"Base",
		Vector3.new(4.8, 1.0, 2.4),
		at(0, 0.68, 0),
		Common.COLOR_STAND,
		Enum.Material.WoodPlanks
	)
	Common.createSolid(
		model,
		"Rim",
		Vector3.new(5.0, 0.2, 2.6),
		at(0, 1.28, 0),
		Common.COLOR_STONE_TRIM,
		Enum.Material.Marble
	)
	decor("TopFrame", Vector3.new(4.9, 0.14, 2.5), 0, 3.08, 0, Common.COLOR_WOOD_DARK, Enum.Material.Wood, nil, true)

	-- 2. Vitrine en verre et montants en fer (décoratifs).
	for _, corner in
		{
			{ name = "SW", x = -2.3, z = -1.1 },
			{ name = "SE", x = 2.3, z = -1.1 },
			{ name = "NW", x = -2.3, z = 1.1 },
			{ name = "NE", x = 2.3, z = 1.1 },
		}
	do
		decor(
			"CasePost" .. corner.name,
			Vector3.new(0.12, 1.65, 0.12),
			corner.x,
			2.2,
			corner.z,
			Common.COLOR_IRON,
			Enum.Material.Metal
		)
	end
	local glass = decor("GlassCase", Vector3.new(4.5, 1.55, 2.1), 0, 2.18, 0, COLOR_GLASS, Enum.Material.Glass)
	glass.Transparency = 0.68

	-- 3. Plateau de présentation et pizzas exposées (décoratifs).
	decor("Tray", Vector3.new(4.3, 0.08, 1.9), 0, 1.42, 0, Common.COLOR_WOOD_LIGHT, Enum.Material.WoodPlanks)
	for index, x in { -1.35, 0, 1.35 } do
		Common.createUprightCylinder(
			model,
			"Pizza" .. index,
			1.15,
			0.16,
			at(x, 1.54, 0),
			Common.COLOR_PIZZA,
			Enum.Material.SmoothPlastic
		)
		Common.createUprightCylinder(
			model,
			"Pepperoni" .. index .. "A",
			0.24,
			0.04,
			at(x - 0.28, 1.64, 0.2),
			Common.COLOR_PEPPERONI,
			Enum.Material.SmoothPlastic
		)
		Common.createUprightCylinder(
			model,
			"Pepperoni" .. index .. "B",
			0.24,
			0.04,
			at(x + 0.26, 1.64, -0.24),
			Common.COLOR_PEPPERONI,
			Enum.Material.SmoothPlastic
		)
	end

	-- 4. Enseigne « PRÉSENTOIR » au-dessus de la vitrine (décorative).
	for _, side in { -1, 1 } do
		decor(
			if side < 0 then "SignRodWest" else "SignRodEast",
			Vector3.new(0.08, 0.5, 0.08),
			side * 1.4,
			3.4,
			0,
			Common.COLOR_IRON,
			Enum.Material.Metal
		)
	end
	local board = decor(
		"SignBoard",
		Vector3.new(3.6, 0.62, 0.12),
		0,
		3.9,
		0,
		Common.COLOR_SIGN,
		Enum.Material.SmoothPlastic,
		nil,
		true
	)
	Common.addSurfaceText(
		board,
		Enum.NormalId.Front,
		"PRÉSENTOIR",
		Common.COLOR_SIGN,
		Common.COLOR_SIGN_TEXT,
		Enum.Font.GothamBold,
		0.05
	)
	Common.addSurfaceText(
		board,
		Enum.NormalId.Back,
		"PRÉSENTOIR",
		Common.COLOR_SIGN,
		Common.COLOR_SIGN_TEXT,
		Enum.Font.GothamBold,
		0.05
	)

	model.Parent = plot
	return { instance = model }
end

return Display

--!strict
--[[
	PlotBuilder.Terrace (module serveur)
	Construit la terrasse repas à gauche de la parcelle : tables bistrot
	(plateau, nappe, bougie, bouteille, assiette) et chaises.
	Les deux premières tables existent dès le départ ; les suivantes s'ajoutent
	avec l'amélioration « Terrasse » (PlotBuilder.addDiningTable).
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent:WaitForChild("Common"))

local Terrace = {}

local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_WOOD_MED = Common.COLOR_WOOD_MED
local COLOR_IRON = Common.COLOR_IRON
local COLOR_WARM_LAMP = Common.COLOR_WARM_LAMP
local COLOR_ITALY_WHITE = Common.COLOR_ITALY_WHITE
local COLOR_ITALY_RED = Common.COLOR_ITALY_RED
local COLOR_WOOD_LIGHT = Common.COLOR_WOOD_LIGHT
local COLOR_CREAM = Common.COLOR_CREAM
local COLOR_SIGN_TEXT = Common.COLOR_SIGN_TEXT
local COLOR_LEMON = Common.COLOR_LEMON
local COLOR_FLOWER_RED = Common.COLOR_FLOWER_RED
local COLOR_FOLIAGE_B = Common.COLOR_FOLIAGE_B
local PLOT_TOP = Common.PLOT_TOP

-- Positions (x, z) des tables par rapport au centre de la parcelle.
-- Tables 1 et 2 : terrasse bois d'origine. Table 3 : prolongement de la terrasse (côté gauche).
-- Table 4 : nouvelle terrasse de l'autre côté de l'allée centrale (côté droit, devant le comptoir).
local TABLE_POSITIONS = {
	Vector3.new(-10.8, 0, -7.0),
	Vector3.new(-10.8, 0, -0.8),
	Vector3.new(-10.8, 0, 5.4),
	Vector3.new(10.2, 0, 6.0),
}

-- Construit une chaise bistrot détaillée avec 4 pieds, assise rembourrée et dossier à barreaux.
local function createBistroChair(parent: Instance, name: string, seatPos: Vector3, facingSignZ: number)
	local chair = Instance.new("Model")
	chair.Name = name

	for _, lx in { -0.5, 0.5 } do
		for _, lz in { -0.5, 0.5 } do
			Common.createPart(
				chair,
				"Leg",
				Vector3.new(0.16, 1.2, 0.16),
				seatPos + Vector3.new(lx, 0.6, lz),
				COLOR_WOOD_DARK,
				Enum.Material.Wood
			)
		end
	end
	Common.createPart(
		chair,
		"SeatFrame",
		Vector3.new(1.25, 0.18, 1.25),
		seatPos + Vector3.new(0, 1.26, 0),
		COLOR_WOOD_MED,
		Enum.Material.Wood
	)
	Common.createPart(
		chair,
		"Cushion",
		Vector3.new(1.12, 0.14, 1.12),
		seatPos + Vector3.new(0, 1.4, 0),
		COLOR_ITALY_RED,
		Enum.Material.Fabric
	)

	local backZ = facingSignZ * 0.54
	for _, bx in { -0.5, 0.5 } do
		Common.createPart(
			chair,
			"BackPost",
			Vector3.new(0.15, 1.45, 0.15),
			seatPos + Vector3.new(bx, 2.02, backZ),
			COLOR_WOOD_DARK,
			Enum.Material.Wood
		)
	end
	Common.createPart(
		chair,
		"BackSlat1",
		Vector3.new(1.05, 0.22, 0.1),
		seatPos + Vector3.new(0, 2.15, backZ),
		COLOR_WOOD_MED,
		Enum.Material.Wood
	)
	Common.createPart(
		chair,
		"BackSlat2",
		Vector3.new(1.05, 0.24, 0.1),
		seatPos + Vector3.new(0, 2.58, backZ),
		COLOR_WOOD_MED,
		Enum.Material.Wood
	)

	chair.Parent = parent
end

-- Construit une table bistrot complète (index de 1 à 4) et la pose sur la parcelle.
-- Renvoie nil si l'index n'existe pas ou si la table est déjà là.
function Terrace.buildDiningTable(plot: Model, center: Vector3, index: number): Model?
	local offset = TABLE_POSITIONS[index]
	if not offset then
		return nil
	end
	if plot:FindFirstChild("DiningTable" .. index) then
		return nil
	end

	local tableModel = Instance.new("Model")
	tableModel.Name = "DiningTable" .. index
	local base = center + Vector3.new(offset.X, PLOT_TOP, offset.Z)

	-- Pied en fonte en croix + fût central.
	Common.createPart(
		tableModel,
		"FootCrossX",
		Vector3.new(1.9, 0.14, 0.34),
		base + Vector3.new(0, 0.07, 0),
		COLOR_IRON,
		Enum.Material.Metal
	)
	Common.createPart(
		tableModel,
		"FootCrossZ",
		Vector3.new(0.34, 0.14, 1.9),
		base + Vector3.new(0, 0.07, 0),
		COLOR_IRON,
		Enum.Material.Metal
	)
	Common.createUprightCylinder(
		tableModel,
		"Pedestal",
		0.38,
		2.15,
		base + Vector3.new(0, 1.14, 0),
		COLOR_IRON,
		Enum.Material.Metal
	)

	-- Plateau rond bois + nappe blanche + chemin de table rouge italien.
	Common.createUprightCylinder(
		tableModel,
		"WoodTop",
		3.3,
		0.22,
		base + Vector3.new(0, 2.26, 0),
		COLOR_WOOD_MED,
		Enum.Material.Wood
	)
	Common.createUprightCylinder(
		tableModel,
		"ClothBase",
		3.36,
		0.1,
		base + Vector3.new(0, 2.4, 0),
		COLOR_ITALY_WHITE,
		Enum.Material.Fabric
	)
	Common.createPart(
		tableModel,
		"ClothRunner",
		Vector3.new(1.1, 0.12, 3.15),
		base + Vector3.new(0, 2.42, 0),
		COLOR_ITALY_RED,
		Enum.Material.Fabric,
		nil,
		false
	)

	-- Bougie en pot + bouteille verte + assiette.
	local jar = Common.createUprightCylinder(
		tableModel,
		"CandleJar",
		0.32,
		0.42,
		base + Vector3.new(0, 2.68, 0),
		COLOR_WARM_LAMP,
		Enum.Material.Neon,
		false
	)
	Common.addPointLight(jar, "CandleLight", Color3.fromRGB(255, 208, 120), 0.35, 6)
	Common.createUprightCylinder(
		tableModel,
		"WineBottle",
		0.28,
		0.92,
		base + Vector3.new(0.68, 2.93, -0.42),
		Color3.fromRGB(58, 118, 52),
		Enum.Material.Glass,
		false
	)
	Common.createUprightCylinder(
		tableModel,
		"WineNeck",
		0.12,
		0.32,
		base + Vector3.new(0.68, 3.52, -0.42),
		Color3.fromRGB(58, 118, 52),
		Enum.Material.Glass,
		false
	)
	Common.createUprightCylinder(
		tableModel,
		"Plate",
		0.85,
		0.08,
		base + Vector3.new(-0.55, 2.52, 0.65),
		COLOR_ITALY_WHITE,
		Enum.Material.SmoothPlastic,
		false
	)

	-- Accessoires de table (petits décors non collisionnables, sans ombre).
	local card = Common.createPartCF(
		tableModel,
		"MenuCard",
		Vector3.new(0.44, 0.34, 0.08),
		CFrame.new(base + Vector3.new(-0.98, 2.62, -0.38)) * CFrame.Angles(math.rad(-26), math.rad(28), 0),
		COLOR_CREAM,
		Enum.Material.SmoothPlastic,
		nil,
		false
	)
	Common.addSurfaceText(card, Enum.NormalId.Back, "MENU", COLOR_CREAM, Color3.fromRGB(60, 44, 34), Enum.Font.GothamBold, 1)
	-- Salière et poivrière.
	Common.createUprightCylinder(
		tableModel,
		"SaltShaker",
		0.15,
		0.3,
		base + Vector3.new(0.78, 2.62, 0.55),
		COLOR_CREAM,
		Enum.Material.SmoothPlastic,
		false
	)
	Common.createUprightCylinder(
		tableModel,
		"PepperShaker",
		0.15,
		0.3,
		base + Vector3.new(0.98, 2.62, 0.34),
		COLOR_IRON,
		Enum.Material.Metal,
		false
	)
	-- Deux verres à eau.
	Common.createUprightCylinder(
		tableModel,
		"GlassNorth",
		0.2,
		0.32,
		base + Vector3.new(0.35, 2.63, 0.88),
		Color3.fromRGB(196, 226, 236),
		Enum.Material.Glass,
		false
	)
	Common.createUprightCylinder(
		tableModel,
		"GlassSouth",
		0.2,
		0.32,
		base + Vector3.new(-0.78, 2.63, -0.62),
		Color3.fromRGB(196, 226, 236),
		Enum.Material.Glass,
		false
	)
	-- Porte-serviettes, corbeille de pain et vase de fleurs.
	Common.createPart(
		tableModel,
		"NapkinHolder",
		Vector3.new(0.28, 0.18, 0.16),
		base + Vector3.new(-0.18, 2.56, -0.92),
		COLOR_WOOD_LIGHT,
		Enum.Material.WoodPlanks,
		nil,
		false
	)
	Common.createPart(
		tableModel,
		"Napkins",
		Vector3.new(0.24, 0.22, 0.08),
		base + Vector3.new(-0.18, 2.63, -0.92),
		COLOR_CREAM,
		Enum.Material.Fabric,
		nil,
		false
	)
	Common.createUprightCylinder(
		tableModel,
		"BreadBasket",
		0.44,
		0.18,
		base + Vector3.new(0.92, 2.55, 0.88),
		COLOR_WOOD_LIGHT,
		Enum.Material.WoodPlanks,
		false
	)
	Common.createPart(
		tableModel,
		"BreadLoaf",
		Vector3.new(0.28, 0.2, 0.24),
		base + Vector3.new(0.92, 2.72, 0.88),
		Color3.fromRGB(214, 150, 80),
		Enum.Material.SmoothPlastic,
		Enum.PartType.Ball,
		false
	)
	Common.createUprightCylinder(
		tableModel,
		"FlowerVase",
		0.16,
		0.32,
		base + Vector3.new(-0.22, 2.63, 0.95),
		Color3.fromRGB(196, 226, 236),
		Enum.Material.Glass,
		false
	)
	Common.createPart(
		tableModel,
		"VaseFlowerA",
		Vector3.new(0.2, 0.2, 0.2),
		base + Vector3.new(-0.22, 2.88, 0.95),
		COLOR_FLOWER_RED,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Ball,
		false
	)
	Common.createPart(
		tableModel,
		"VaseFlowerB",
		Vector3.new(0.16, 0.16, 0.16),
		base + Vector3.new(-0.1, 2.96, 0.88),
		COLOR_LEMON,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Ball,
		false
	)
	Common.createPart(
		tableModel,
		"VaseLeaf",
		Vector3.new(0.22, 0.18, 0.22),
		base + Vector3.new(-0.32, 2.84, 1.02),
		COLOR_FOLIAGE_B,
		Enum.Material.Grass,
		Enum.PartType.Ball,
		false
	)

	-- Deux chaises bistrot face à face.
	createBistroChair(tableModel, "ChairNorth", base + Vector3.new(0, 0, -2.25), -1)
	createBistroChair(tableModel, "ChairSouth", base + Vector3.new(0, 0, 2.25), 1)

	tableModel.Parent = plot
	return tableModel
end

-- Panneau « TERRASSE » et plantes en pot pour repérer la zone repas au premier coup d'œil.
local function buildTerraceSignAndPots(plot: Model, center: Vector3)
	if plot:FindFirstChild("TerraceSign") then
		return
	end
	local signModel = Instance.new("Model")
	signModel.Name = "TerraceSign"
	local postPos = center + Vector3.new(-5.05, PLOT_TOP, 9.5)
	Common.createUprightCylinder(signModel, "Post", 0.18, 2.0, postPos + Vector3.new(0, 1.0, 0), COLOR_WOOD_DARK, Enum.Material.Wood, false)
	Common.createUprightCylinder(signModel, "PostFoot", 0.5, 0.14, postPos + Vector3.new(0, 0.07, 0), COLOR_IRON, Enum.Material.Metal, false)
	local board = Common.createPart(
		signModel,
		"Board",
		Vector3.new(2.1, 0.58, 0.12),
		postPos + Vector3.new(0, 2.05, 0),
		COLOR_WOOD_DARK,
		Enum.Material.WoodPlanks,
		nil,
		false
	)
	Common.addSurfaceText(board, Enum.NormalId.Front, "← TERRASSE", COLOR_WOOD_DARK, COLOR_SIGN_TEXT, Enum.Font.GothamBold, 1)
	Common.addSurfaceText(board, Enum.NormalId.Back, "← TERRASSE", COLOR_WOOD_DARK, COLOR_SIGN_TEXT, Enum.Font.GothamBold, 1)
	signModel.Parent = plot

	Common.createPottedPlant(plot, "TerracePot1", center + Vector3.new(-14.55, PLOT_TOP + 0.04, 7.3), 1.0, true)
	Common.createPottedPlant(plot, "TerracePot2", center + Vector3.new(-14.55, PLOT_TOP + 0.04, -10.2), 1.0, false)
	Common.createPottedPlant(plot, "TerracePot3", center + Vector3.new(-6.95, PLOT_TOP + 0.04, 7.6), 0.9, true)
end

-- Construit les tables de la terrasse (tableCount tables : 2 au niveau 1, 4 au niveau maximal).
function Terrace.buildDiningTerrace(plot: Model, center: Vector3, tableCount: number)
	for index = 1, tableCount do
		Terrace.buildDiningTable(plot, center, index)
	end
	buildTerraceSignAndPots(plot, center)
end

return Terrace

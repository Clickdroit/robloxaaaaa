--!strict
--[[
	PlotBuilder.Decor.Ground (module serveur)
	Construit le sol de la parcelle : revêtements, allée centrale, bordures et marche d'accès.
	Seul le socle (Floor) et la marche d'accès bloquent le joueur ; les revêtements,
	bordures, tapis et décors sont sans collision, sans requête et sans ombre.
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))

local Ground = {}

local COLOR_FLOOR = Common.COLOR_FLOOR
local COLOR_KITCHEN_FLOOR = Common.COLOR_KITCHEN_FLOOR
local COLOR_PATIO_WOOD = Common.COLOR_PATIO_WOOD
local COLOR_WALKWAY = Common.COLOR_WALKWAY
local COLOR_ACCENT_BRICK = Common.COLOR_ACCENT_BRICK
local COLOR_STONE_TRIM = Common.COLOR_STONE_TRIM
local COLOR_TERRACOTTA = Common.COLOR_TERRACOTTA
local COLOR_CREAM = Common.COLOR_CREAM
local COLOR_ITALY_GREEN = Common.COLOR_ITALY_GREEN
local COLOR_ITALY_RED = Common.COLOR_ITALY_RED
local COLOR_NEON_WARM = Common.COLOR_NEON_WARM
local PLOT_SIZE = Common.PLOT_SIZE
local FLOOR_HEIGHT = Common.FLOOR_HEIGHT
local PLOT_TOP = Common.PLOT_TOP

-- Construit le sol de la parcelle : sol principal, pavage cuisine, terrasse bois, allée centrale et marche d'accès.
function Ground.buildGround(plot: Model, center: Vector3)
	-- Raccourcis locaux : position relative au centre de la parcelle.
	local function part(
		name: string,
		size: Vector3,
		offset: Vector3,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		return Common.createPart(plot, name, size, center + offset, color, material, shape)
	end
	local function partCF(
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		return Common.createPartCF(plot, name, size, cf, color, material, shape)
	end

	-- Tapis décoratif avec texte sur la face supérieure.
	local function mat(name: string, size: Vector3, offset: Vector3, color: Color3, text: string): Part
		local matPart = part(name, size, offset, color, Enum.Material.Fabric)
		Common.addSurfaceText(matPart, Enum.NormalId.Top, text, color, COLOR_CREAM, Enum.Font.GothamBold, 1)
		return matPart
	end

	-- 1. Sol principal (seule pièce du sol qui porte le joueur) et marche d'accès.
	Common.createSolid(
		plot,
		"Floor",
		Vector3.new(PLOT_SIZE, FLOOR_HEIGHT, PLOT_SIZE),
		center + Vector3.new(0, FLOOR_HEIGHT / 2, 0),
		COLOR_FLOOR,
		Enum.Material.Concrete,
		nil,
		false
	)
	Common.createSolid(
		plot,
		"EntryStep",
		Vector3.new(8.8, 0.3, 1.0),
		center + Vector3.new(0, 0.15, 16.0),
		COLOR_WALKWAY,
		Enum.Material.Cobblestone,
		nil,
		false
	)

	-- Revêtements posés sur le socle (sans Z-fighting, purement décoratifs).
	part(
		"KitchenFloor",
		Vector3.new(21.6, 0.04, 13.8),
		Vector3.new(4.6, PLOT_TOP + 0.02, -8.5),
		COLOR_KITCHEN_FLOOR,
		Enum.Material.Cobblestone
	)
	-- Terrasse bois : prolongée vers l'avant pour accueillir la 3e table de l'amélioration « Terrasse ».
	part(
		"DiningDeck",
		Vector3.new(9.2, 0.04, 23.8),
		Vector3.new(-10.8, PLOT_TOP + 0.02, -3.5),
		COLOR_PATIO_WOOD,
		Enum.Material.WoodPlanks
	)
	part(
		"Walkway",
		Vector3.new(6.4, 0.06, 12.2),
		Vector3.new(0, PLOT_TOP + 0.03, 9.7),
		COLOR_WALKWAY,
		Enum.Material.Cobblestone
	)
	part(
		"WalkwayBorderW",
		Vector3.new(0.32, 0.07, 12.2),
		Vector3.new(-3.36, PLOT_TOP + 0.035, 9.7),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick
	)
	part(
		"WalkwayBorderE",
		Vector3.new(0.32, 0.07, 12.2),
		Vector3.new(3.36, PLOT_TOP + 0.035, 9.7),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick
	)

	-- 2. Bordures en terre cuite et frise de la cuisine (repèrent les zones au premier coup d'œil).
	part(
		"KitchenBorder",
		Vector3.new(21.6, 0.05, 0.34),
		Vector3.new(4.6, PLOT_TOP + 0.045, -1.45),
		COLOR_TERRACOTTA,
		Enum.Material.Brick
	)
	part(
		"KitchenBorderWest",
		Vector3.new(0.34, 0.05, 13.8),
		Vector3.new(-6.35, PLOT_TOP + 0.045, -8.5),
		COLOR_TERRACOTTA,
		Enum.Material.Brick
	)

	-- 3. Allée centrale : losanges décoratifs en pierre claire et terre cuite.
	for i = 0, 3 do
		local iz = 3.4 + i * 2.7
		partCF(
			"WalkwayDiamond" .. (i + 1),
			Vector3.new(1.5, 0.05, 1.5),
			CFrame.new(center + Vector3.new(0, PLOT_TOP + 0.05, iz)) * CFrame.Angles(0, math.rad(45), 0),
			if i % 2 == 0 then COLOR_STONE_TRIM else COLOR_TERRACOTTA,
			Enum.Material.Slate
		)
	end

	-- 4. Tapis d'accueil « BIENVENUE » devant l'arche d'entrée.
	mat(
		"WelcomeMat",
		Vector3.new(4.8, 0.05, 1.35),
		Vector3.new(0, PLOT_TOP + 0.055, 14.15),
		COLOR_ITALY_RED,
		"BIENVENUE"
	)

	-- 5. Tapis « RETRAIT DES PIZZAS » devant le présentoir (repère de pickup).
	mat(
		"PickupMat",
		Vector3.new(6.4, 0.05, 1.5),
		Vector3.new(8.4, PLOT_TOP + 0.04, -1.35),
		COLOR_ITALY_GREEN,
		"RETRAIT DES PIZZAS"
	)

	-- 6. Tapis « CAISSE » devant la caisse (le client sait où payer et retirer).
	mat("CounterMat", Vector3.new(4.0, 0.05, 2.3), Vector3.new(13.4, PLOT_TOP + 0.04, 0.85), COLOR_ITALY_RED, "CAISSE")

	-- 7. Plantes en pot le long de l'allée (repères vivants, sans collision).
	local walkwayPots = {
		{ name = "WalkwayPotL1", pos = Vector3.new(-4.25, PLOT_TOP, 11.6), scale = 0.85, fruit = false },
		{ name = "WalkwayPotL2", pos = Vector3.new(-4.25, PLOT_TOP, 5.2), scale = 0.8, fruit = true },
		{ name = "WalkwayPotR1", pos = Vector3.new(4.25, PLOT_TOP, 9.4), scale = 0.85, fruit = true },
		{ name = "WalkwayPotR2", pos = Vector3.new(4.25, PLOT_TOP, 3.2), scale = 0.8, fruit = false },
	}
	for _, spec in walkwayPots do
		Common.createPottedPlant(plot, spec.name, center + spec.pos, spec.scale, spec.fruit)
	end

	-- 8. Lanterne basse discrète au pied de l'allée droite (ambiance chaude, lumière réduite).
	part(
		"PathLampPost",
		Vector3.new(0.22, 1.4, 0.22),
		Vector3.new(4.4, PLOT_TOP + 0.7, 12.6),
		Common.COLOR_IRON,
		Enum.Material.Metal
	)
	local pathLampGlass = part(
		"PathLampGlass",
		Vector3.new(0.42, 0.42, 0.42),
		Vector3.new(4.4, PLOT_TOP + 1.55, 12.6),
		COLOR_NEON_WARM,
		Enum.Material.Neon
	)
	Common.addPointLight(pathLampGlass, "PathLampLight", Color3.fromRGB(255, 212, 140), 0.5, 7)

	-- 9. Volets de terre cuite le long des bordures de l'allée (rappel toscan discret).
	part(
		"WalkwayEdgeStone",
		Vector3.new(0.22, 0.08, 0.6),
		Vector3.new(3.36, PLOT_TOP + 0.075, 7.2),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)
	part(
		"WalkwayEdgeStoneL",
		Vector3.new(0.22, 0.08, 0.6),
		Vector3.new(-3.36, PLOT_TOP + 0.075, 7.2),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)
end

return Ground

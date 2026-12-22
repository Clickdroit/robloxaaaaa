--!strict
--[[
	PlotBuilder.Decor.Ground (module serveur)
	Construit le sol de la parcelle : revêtements, allée centrale, bordures et marche d'accès.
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
local COLOR_SIGN = Common.COLOR_SIGN
local COLOR_SIGN_TEXT = Common.COLOR_SIGN_TEXT
local COLOR_NEON_WARM = Common.COLOR_NEON_WARM
local PLOT_SIZE = Common.PLOT_SIZE
local FLOOR_HEIGHT = Common.FLOOR_HEIGHT
local PLOT_TOP = Common.PLOT_TOP

-- Construit le sol de la parcelle : sol principal, pavage cuisine, terrasse bois, allée centrale et marche d'accès.
function Ground.buildGround(plot: Model, center: Vector3)
	-- 1. Sol principal, pavage cuisine, terrasse bois et allée centrale (sans Z-fighting).
	Common.createPart(
		plot,
		"Floor",
		Vector3.new(PLOT_SIZE, FLOOR_HEIGHT, PLOT_SIZE),
		center + Vector3.new(0, FLOOR_HEIGHT / 2, 0),
		COLOR_FLOOR,
		Enum.Material.Concrete
	)
	Common.createPart(
		plot,
		"KitchenFloor",
		Vector3.new(21.6, 0.04, 13.8),
		center + Vector3.new(4.6, PLOT_TOP + 0.02, -8.5),
		COLOR_KITCHEN_FLOOR,
		Enum.Material.Cobblestone
	)
	-- Terrasse bois : prolongée vers l'avant pour accueillir la 3e table de l'amélioration « Terrasse ».
	Common.createPart(
		plot,
		"DiningDeck",
		Vector3.new(9.2, 0.04, 23.8),
		center + Vector3.new(-10.8, PLOT_TOP + 0.02, -3.5),
		COLOR_PATIO_WOOD,
		Enum.Material.WoodPlanks
	)
	Common.createPart(
		plot,
		"Walkway",
		Vector3.new(6.4, 0.06, 12.2),
		center + Vector3.new(0, PLOT_TOP + 0.03, 9.7),
		COLOR_WALKWAY,
		Enum.Material.Cobblestone
	)
	Common.createPart(
		plot,
		"WalkwayBorderW",
		Vector3.new(0.32, 0.07, 12.2),
		center + Vector3.new(-3.36, PLOT_TOP + 0.035, 9.7),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick
	)
	Common.createPart(
		plot,
		"WalkwayBorderE",
		Vector3.new(0.32, 0.07, 12.2),
		center + Vector3.new(3.36, PLOT_TOP + 0.035, 9.7),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick
	)
	-- Marche d'accès douce entre MainPath (y = 0,2) et le sol de la parcelle (y = 0,4).
	Common.createPart(
		plot,
		"EntryStep",
		Vector3.new(8.8, 0.3, 1.0),
		center + Vector3.new(0, 0.15, 16.0),
		COLOR_WALKWAY,
		Enum.Material.Cobblestone
	)

	-- 2. Bordures en terre cuite et frise de la cuisine (repèrent les zones au premier coup d'œil).
	Common.createPart(
		plot,
		"KitchenBorder",
		Vector3.new(21.6, 0.05, 0.34),
		center + Vector3.new(4.6, PLOT_TOP + 0.045, -1.45),
		COLOR_TERRACOTTA,
		Enum.Material.Brick,
		nil,
		false
	)
	Common.createPart(
		plot,
		"KitchenBorderWest",
		Vector3.new(0.34, 0.05, 13.8),
		center + Vector3.new(-6.35, PLOT_TOP + 0.045, -8.5),
		COLOR_TERRACOTTA,
		Enum.Material.Brick,
		nil,
		false
	)

	-- 3. Allée centrale : losanges décoratifs en pierre claire et terre cuite.
	for i = 0, 3 do
		local iz = 3.4 + i * 2.7
		Common.createPartCF(
			plot,
			"WalkwayDiamond" .. (i + 1),
			Vector3.new(1.5, 0.05, 1.5),
			CFrame.new(center + Vector3.new(0, PLOT_TOP + 0.05, iz)) * CFrame.Angles(0, math.rad(45), 0),
			if i % 2 == 0 then COLOR_STONE_TRIM else COLOR_TERRACOTTA,
			Enum.Material.Slate,
			nil,
			false
		)
	end

	-- 4. Tapis d'accueil « BIENVENUE » devant l'arche d'entrée.
	local welcomeMat = Common.createPart(
		plot,
		"WelcomeMat",
		Vector3.new(4.8, 0.05, 1.35),
		center + Vector3.new(0, PLOT_TOP + 0.055, 14.15),
		COLOR_ITALY_RED,
		Enum.Material.Fabric,
		nil,
		false
	)
	Common.addSurfaceText(
		welcomeMat,
		Enum.NormalId.Top,
		"BIENVENUE",
		COLOR_ITALY_RED,
		COLOR_CREAM,
		Enum.Font.GothamBold,
		1
	)

	-- 5. Tapis « RETRAIT DES PIZZAS » devant le présentoir (repère de pickup).
	local pickupMat = Common.createPart(
		plot,
		"PickupMat",
		Vector3.new(6.4, 0.05, 1.5),
		center + Vector3.new(8.4, PLOT_TOP + 0.04, -1.35),
		COLOR_ITALY_GREEN,
		Enum.Material.Fabric,
		nil,
		false
	)
	Common.addSurfaceText(
		pickupMat,
		Enum.NormalId.Top,
		"RETRAIT DES PIZZAS",
		COLOR_ITALY_GREEN,
		COLOR_CREAM,
		Enum.Font.GothamBold,
		1
	)

	-- 6. Tapis « CAISSE » devant la caisse (le client sait où payer et retirer).
	local counterMat = Common.createPart(
		plot,
		"CounterMat",
		Vector3.new(4.0, 0.05, 2.3),
		center + Vector3.new(13.4, PLOT_TOP + 0.04, 0.85),
		COLOR_ITALY_RED,
		Enum.Material.Fabric,
		nil,
		false
	)
	Common.addSurfaceText(
		counterMat,
		Enum.NormalId.Top,
		"CAISSE",
		COLOR_ITALY_RED,
		COLOR_CREAM,
		Enum.Font.GothamBold,
		1
	)

	-- 7. Plantes en pot le long de l'allée (repères vivants, sans collision).
	Common.createPottedPlant(plot, "WalkwayPotL1", center + Vector3.new(-4.25, PLOT_TOP, 11.6), 0.85, false)
	Common.createPottedPlant(plot, "WalkwayPotL2", center + Vector3.new(-4.25, PLOT_TOP, 5.2), 0.8, true)
	Common.createPottedPlant(plot, "WalkwayPotR1", center + Vector3.new(4.25, PLOT_TOP, 9.4), 0.85, true)
	Common.createPottedPlant(plot, "WalkwayPotR2", center + Vector3.new(4.25, PLOT_TOP, 3.2), 0.8, false)

	-- 8. Lanterne basse discrète au pied de l'allée droite (ambiance chaude).
	local pathLamp = Common.createPart(
		plot,
		"PathLampPost",
		Vector3.new(0.22, 1.4, 0.22),
		center + Vector3.new(4.4, PLOT_TOP + 0.7, 12.6),
		Common.COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	local pathLampGlass = Common.createPart(
		plot,
		"PathLampGlass",
		Vector3.new(0.42, 0.42, 0.42),
		center + Vector3.new(4.4, PLOT_TOP + 1.55, 12.6),
		COLOR_NEON_WARM,
		Enum.Material.Neon,
		nil,
		false
	)
	Common.addPointLight(pathLampGlass, "PathLampLight", Color3.fromRGB(255, 212, 140), 0.6, 9)
	pathLamp.CastShadow = true

	-- 9. Volets de terre cuite le long des bordures de l'allée (rappel toscan discret).
	Common.createPart(
		plot,
		"WalkwayEdgeStone",
		Vector3.new(0.22, 0.08, 0.6),
		center + Vector3.new(3.36, PLOT_TOP + 0.075, 7.2),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	Common.createPart(
		plot,
		"WalkwayEdgeStoneL",
		Vector3.new(0.22, 0.08, 0.6),
		center + Vector3.new(-3.36, PLOT_TOP + 0.075, 7.2),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
end

return Ground

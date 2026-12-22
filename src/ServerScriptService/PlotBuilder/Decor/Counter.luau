--!strict
--[[
	PlotBuilder.Decor.Counter (module serveur)
	Construit le comptoir de préparation en marbre et ses accessoires (planche à pâte, sauces, boîtes à pizza, caisse).
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))

local Counter = {}

local COLOR_ACCENT_BRICK = Common.COLOR_ACCENT_BRICK
local COLOR_WALL_BRICK = Common.COLOR_WALL_BRICK
local COLOR_STONE_TRIM = Common.COLOR_STONE_TRIM
local COLOR_WOOD_MED = Common.COLOR_WOOD_MED
local COLOR_WOOD_LIGHT = Common.COLOR_WOOD_LIGHT
local COLOR_IRON = Common.COLOR_IRON
local COLOR_PLINTH = Common.COLOR_PLINTH
local COLOR_ITALY_WHITE = Common.COLOR_ITALY_WHITE
local COLOR_ITALY_RED = Common.COLOR_ITALY_RED
local COLOR_FOLIAGE_B = Common.COLOR_FOLIAGE_B
local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_BRONZE = Common.COLOR_BRONZE
local COLOR_CREAM = Common.COLOR_CREAM
local COLOR_SIGN = Common.COLOR_SIGN
local COLOR_NEON_GREEN = Common.COLOR_NEON_GREEN
local COLOR_LEMON = Common.COLOR_LEMON
local PLOT_TOP = Common.PLOT_TOP

-- Construit le comptoir de préparation en marbre (x de 12,4 à 15,0 : laisse la zone présentoir étape 3/5 libre).
function Counter.buildCounter(plot: Model, center: Vector3)
	local counter = Instance.new("Model")
	counter.Name = "Counter"

	local cx = 13.7
	local cz = -6.0
	local topY = PLOT_TOP + 3.1

	Common.createPart(
		counter,
		"ToeKick",
		Vector3.new(2.2, 0.26, 8.8),
		center + Vector3.new(cx + 0.1, PLOT_TOP + 0.13, cz),
		COLOR_PLINTH,
		Enum.Material.Slate
	)
	Common.createPart(
		counter,
		"Base",
		Vector3.new(2.4, 2.55, 9.0),
		center + Vector3.new(cx, PLOT_TOP + 1.535, cz),
		COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	Common.createPart(
		counter,
		"Top",
		Vector3.new(2.8, 0.3, 9.4),
		center + Vector3.new(cx - 0.1, PLOT_TOP + 2.95, cz),
		COLOR_STONE_TRIM,
		Enum.Material.Marble
	)

	-- Planche à pâte, boule de pâte et rouleau à pâtisserie.
	Common.createPart(
		counter,
		"DoughBoard",
		Vector3.new(1.5, 0.12, 1.9),
		center + Vector3.new(cx - 0.15, topY + 0.06, -6.2),
		COLOR_WOOD_LIGHT,
		Enum.Material.WoodPlanks,
		nil,
		false
	)
	Common.createPart(
		counter,
		"DoughBall",
		Vector3.new(0.56, 0.56, 0.56),
		center + Vector3.new(cx - 0.2, topY + 0.24, -6.2),
		Color3.fromRGB(248, 232, 194),
		Enum.Material.SmoothPlastic,
		Enum.PartType.Ball,
		false
	)
	Common.createPartCF(
		counter,
		"RollingPin",
		Vector3.new(1.15, 0.2, 0.2),
		CFrame.new(center + Vector3.new(cx + 0.25, topY + 0.22, -5.65)) * CFrame.Angles(0, math.rad(28), 0),
		COLOR_WOOD_MED,
		Enum.Material.Wood,
		Enum.PartType.Cylinder,
		false
	)

	-- Sauce tomate, bol de farine et pot de basilic.
	Common.createUprightCylinder(
		counter,
		"SauceJar",
		0.56,
		0.72,
		center + Vector3.new(cx + 0.3, topY + 0.36, -7.6),
		COLOR_ITALY_RED,
		Enum.Material.Glass,
		false
	)
	Common.createUprightCylinder(
		counter,
		"FlourBowl",
		0.78,
		0.38,
		center + Vector3.new(cx - 0.4, topY + 0.19, -7.8),
		COLOR_ITALY_WHITE,
		Enum.Material.SmoothPlastic,
		false
	)
	Common.createUprightCylinder(
		counter,
		"BasilPot",
		0.52,
		0.46,
		center + Vector3.new(cx + 0.35, topY + 0.23, -4.3),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick,
		false
	)
	Common.createPart(
		counter,
		"BasilLeaves",
		Vector3.new(0.62, 0.62, 0.62),
		center + Vector3.new(cx + 0.35, topY + 0.58, -4.3),
		COLOR_FOLIAGE_B,
		Enum.Material.Grass,
		Enum.PartType.Ball,
		false
	)

	-- Pile de 3 boîtes à pizza (matériau SmoothPlastic compatible partout).
	for i = 0, 2 do
		local by = topY + 0.125 + i * 0.25
		local yaw = math.rad((i - 1) * 5)
		Common.createPartCF(
			counter,
			"PizzaBox" .. (i + 1),
			Vector3.new(1.65, 0.24, 1.65),
			CFrame.new(center + Vector3.new(cx - 0.05, by, -9.4)) * CFrame.Angles(0, yaw, 0),
			Color3.fromRGB(234, 214, 184),
			Enum.Material.SmoothPlastic,
			nil,
			false
		)
		Common.createPartCF(
			counter,
			"BoxStripe" .. (i + 1),
			Vector3.new(1.1, 0.02, 0.32),
			CFrame.new(center + Vector3.new(cx - 0.05, by + 0.125, -9.4)) * CFrame.Angles(0, yaw, 0),
			COLOR_ITALY_RED,
			Enum.Material.SmoothPlastic,
			nil,
			false
		)
	end

	-- Caisse enregistreuse tournée vers les clients.
	Common.createPart(
		counter,
		"RegisterBase",
		Vector3.new(1.2, 0.58, 1.3),
		center + Vector3.new(cx - 0.15, topY + 0.29, -2.8),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	Common.createPart(
		counter,
		"RegisterScreen",
		Vector3.new(0.14, 0.65, 0.96),
		center + Vector3.new(cx - 0.68, topY + 0.85, -2.8),
		Color3.fromRGB(110, 212, 238),
		Enum.Material.Neon,
		nil,
		false
	)
	Common.createPart(
		counter,
		"RegisterStand",
		Vector3.new(0.22, 0.35, 0.3),
		center + Vector3.new(cx - 0.52, topY + 0.62, -2.8),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)

	-- Panneaux de bois sculptés sur la façade sud du comptoir et main courante en bronze.
	for i = 0, 2 do
		local px = cx - 0.75 + i * 0.75
		Common.createPart(
			counter,
			"CounterRelief" .. (i + 1),
			Vector3.new(0.62, 1.5, 0.1),
			center + Vector3.new(px, PLOT_TOP + 1.55, -1.46),
			COLOR_WOOD_MED,
			Enum.Material.WoodPlanks,
			nil,
			false
		)
	end
	Common.createPartCF(
		counter,
		"FootRail",
		Vector3.new(2.4, 0.13, 0.13),
		CFrame.new(center + Vector3.new(cx, PLOT_TOP + 0.34, -1.08)),
		COLOR_BRONZE,
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		false
	)
	for _, bx in { -0.85, 0.85 } do
		Common.createPart(
			counter,
			"FootRailBracket",
			Vector3.new(0.12, 0.34, 0.3),
			center + Vector3.new(cx + bx, PLOT_TOP + 0.2, -1.26),
			COLOR_IRON,
			Enum.Material.Metal,
			nil,
			false
		)
	end

	-- Accessoires de service sur le comptoir (petits décors non collisionnables).
	-- Pot à pourboires avec pièces.
	Common.createUprightCylinder(
		counter,
		"TipJar",
		0.42,
		0.52,
		center + Vector3.new(cx - 0.55, topY + 0.26, -3.65),
		Color3.fromRGB(196, 226, 236),
		Enum.Material.Glass,
		false
	)
	Common.createPart(
		counter,
		"TipCoins",
		Vector3.new(0.28, 0.14, 0.28),
		center + Vector3.new(cx - 0.55, topY + 0.08, -3.65),
		COLOR_LEMON,
		Enum.Material.Metal,
		Enum.PartType.Ball,
		false
	)
	-- Distributeur de serviettes.
	Common.createPart(
		counter,
		"NapkinBox",
		Vector3.new(0.46, 0.5, 0.46),
		center + Vector3.new(cx + 0.72, topY + 0.25, -3.85),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	Common.createPart(
		counter,
		"Napkins",
		Vector3.new(0.34, 0.28, 0.34),
		center + Vector3.new(cx + 0.72, topY + 0.56, -3.85),
		COLOR_CREAM,
		Enum.Material.Fabric,
		nil,
		false
	)
	-- Pot à couverts et pile d'assiettes.
	Common.createUprightCylinder(
		counter,
		"CutleryCrock",
		0.4,
		0.55,
		center + Vector3.new(cx + 0.72, topY + 0.275, -8.9),
		COLOR_WOOD_MED,
		Enum.Material.Wood,
		false
	)
	for ci = 0, 3 do
		local a = ci * (math.pi / 2) + 0.4
		Common.createPart(
			counter,
			"Cutlery" .. (ci + 1),
			Vector3.new(0.07, 0.72, 0.07),
			center + Vector3.new(cx + 0.72 + math.cos(a) * 0.09, topY + 0.62, -8.9 + math.sin(a) * 0.09),
			COLOR_STONE_TRIM,
			Enum.Material.Metal,
			nil,
			false
		)
	end
	Common.createUprightCylinder(
		counter,
		"PlateStackBase",
		0.78,
		0.36,
		center + Vector3.new(cx - 0.82, topY + 0.18, -8.75),
		COLOR_ITALY_WHITE,
		Enum.Material.SmoothPlastic,
		false
	)
	Common.createUprightCylinder(
		counter,
		"PlateStackTop",
		0.84,
		0.06,
		center + Vector3.new(cx - 0.82, topY + 0.39, -8.75),
		COLOR_STONE_TRIM,
		Enum.Material.SmoothPlastic,
		false
	)
	-- Meule de parmesan et deux bouteilles d'huile.
	Common.createUprightCylinder(
		counter,
		"ParmesanWheel",
		0.8,
		0.44,
		center + Vector3.new(cx - 0.68, topY + 0.22, -1.72),
		Color3.fromRGB(246, 226, 158),
		Enum.Material.SmoothPlastic,
		false
	)
	Common.createUprightCylinder(
		counter,
		"OilBottle1",
		0.22,
		0.72,
		center + Vector3.new(cx + 0.78, topY + 0.36, -4.55),
		Color3.fromRGB(104, 142, 58),
		Enum.Material.Glass,
		false
	)
	Common.createUprightCylinder(
		counter,
		"OilBottle2",
		0.2,
		0.56,
		center + Vector3.new(cx + 0.75, topY + 0.28, -5.02),
		Color3.fromRGB(176, 118, 44),
		Enum.Material.Glass,
		false
	)
	-- Corbeille de pain et chevalet de menu.
	Common.createUprightCylinder(
		counter,
		"BreadBasket",
		0.56,
		0.26,
		center + Vector3.new(cx - 0.78, topY + 0.13, -4.72),
		COLOR_WOOD_LIGHT,
		Enum.Material.WoodPlanks,
		false
	)
	Common.createPart(
		counter,
		"BreadLoaf",
		Vector3.new(0.42, 0.26, 0.34),
		center + Vector3.new(cx - 0.78, topY + 0.33, -4.72),
		Color3.fromRGB(214, 150, 80),
		Enum.Material.SmoothPlastic,
		Enum.PartType.Ball,
		false
	)
	local menuCard = Common.createPartCF(
		counter,
		"MenuStand",
		Vector3.new(0.1, 0.62, 0.46),
		CFrame.new(center + Vector3.new(cx - 0.95, topY + 0.36, -2.9)) * CFrame.Angles(0, 0, math.rad(-14)),
		COLOR_WOOD_DARK,
		Enum.Material.Wood,
		nil,
		false
	)
	Common.addSurfaceText(
		menuCard,
		Enum.NormalId.Right,
		"MENU",
		COLOR_CREAM,
		Color3.fromRGB(60, 44, 34),
		Enum.Font.GothamBold,
		0.05
	)

	-- Enseigne néon « CAISSE » suspendue au-dessus de la caisse (sous la pergola droite).
	local signY = PLOT_TOP + 5.95
	local signZ = -3.4
	local cashBoard = Common.createPart(
		counter,
		"CashNeonBoard",
		Vector3.new(2.5, 0.86, 0.14),
		center + Vector3.new(cx - 0.2, signY, signZ),
		COLOR_SIGN,
		Enum.Material.SmoothPlastic,
		nil,
		false
	)
	Common.addSurfaceText(
		cashBoard,
		Enum.NormalId.Front,
		"CAISSE",
		COLOR_SIGN,
		COLOR_NEON_GREEN,
		Enum.Font.GothamBold,
		0.05
	)
	Common.addSurfaceText(
		cashBoard,
		Enum.NormalId.Back,
		"CAISSE",
		COLOR_SIGN,
		COLOR_NEON_GREEN,
		Enum.Font.GothamBold,
		0.05
	)
	Common.addPointLight(cashBoard, "CashNeonLight", Color3.fromRGB(150, 255, 190), 0.65, 9)
	for _, rx in { -0.95, 0.95 } do
		Common.createPart(
			counter,
			"CashSignRod",
			Vector3.new(0.06, 0.6, 0.06),
			center + Vector3.new(cx - 0.2 + rx, signY + 0.72, signZ),
			COLOR_IRON,
			Enum.Material.Metal,
			nil,
			false
		)
	end

	counter.Parent = plot
end

return Counter

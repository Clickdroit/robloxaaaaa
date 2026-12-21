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

	counter.Parent = plot
end

return Counter

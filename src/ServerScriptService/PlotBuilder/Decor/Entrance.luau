--!strict
--[[
	PlotBuilder.Decor.Entrance (module serveur)
	Construit l'arche d'entrée italienne : piliers, lanternes, jardinières, citronniers, enseigne, auvent rayé et chevalet.
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))

local Entrance = {}

local COLOR_ACCENT_BRICK = Common.COLOR_ACCENT_BRICK
local COLOR_WALL_BRICK = Common.COLOR_WALL_BRICK
local COLOR_STONE_TRIM = Common.COLOR_STONE_TRIM
local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_IRON = Common.COLOR_IRON
local COLOR_PLINTH = Common.COLOR_PLINTH
local COLOR_SIGN = Common.COLOR_SIGN
local COLOR_SIGN_TEXT = Common.COLOR_SIGN_TEXT
local COLOR_ITALY_GREEN = Common.COLOR_ITALY_GREEN
local COLOR_ITALY_WHITE = Common.COLOR_ITALY_WHITE
local COLOR_ITALY_RED = Common.COLOR_ITALY_RED
local COLOR_FOLIAGE_A = Common.COLOR_FOLIAGE_A
local COLOR_FOLIAGE_B = Common.COLOR_FOLIAGE_B
local COLOR_LEMON = Common.COLOR_LEMON
local COLOR_FLOWER_RED = Common.COLOR_FLOWER_RED
local COLOR_FLOWER_WHITE = Common.COLOR_FLOWER_WHITE
local COLOR_NEON_RED = Common.COLOR_NEON_RED
local PLOT_TOP = Common.PLOT_TOP

-- Construit l'arche d'entrée italienne avec auvent rayé incliné et jardinières intérieures.
function Entrance.buildEntranceGate(plot: Model, center: Vector3)
	local gate = Instance.new("Model")
	gate.Name = "EntranceGate"

	local pierZ = 15.3
	for _, side in { -1, 1 } do
		local tag = if side < 0 then "W" else "E"
		local px = side * 5.0
		-- Pilier d'entrée en briques avec socle et chapiteau pierre.
		Common.createPart(
			gate,
			"GatePlinth" .. tag,
			Vector3.new(1.65, 0.55, 1.65),
			center + Vector3.new(px, PLOT_TOP + 0.275, pierZ),
			COLOR_PLINTH,
			Enum.Material.Slate
		)
		Common.createPart(
			gate,
			"GatePier" .. tag,
			Vector3.new(1.3, 6.7, 1.3),
			center + Vector3.new(px, PLOT_TOP + 3.9, pierZ),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		Common.createPart(
			gate,
			"GateBand" .. tag,
			Vector3.new(1.5, 0.28, 1.5),
			center + Vector3.new(px, PLOT_TOP + 5.6, pierZ),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		Common.createPart(
			gate,
			"GateCap" .. tag,
			Vector3.new(1.72, 0.36, 1.72),
			center + Vector3.new(px, PLOT_TOP + 7.42, pierZ),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		-- Collier de pierre à la base du pilier et boule de couronnement.
		Common.createPart(
			gate,
			"GateCollar" .. tag,
			Vector3.new(1.44, 0.24, 1.44),
			center + Vector3.new(px, PLOT_TOP + 1.05, pierZ),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		Common.createPart(
			gate,
			"GateFinial" .. tag,
			Vector3.new(0.5, 0.5, 0.5),
			center + Vector3.new(px, PLOT_TOP + 7.85, pierZ),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete,
			Enum.PartType.Ball,
			false
		)

		-- Enseigne néon « OUVERT » sur la face avant du pilier (lisible depuis la rue).
		local openBoard = Common.createPart(
			gate,
			"OpenNeonBoard" .. tag,
			Vector3.new(1.12, 0.62, 0.1),
			center + Vector3.new(px, PLOT_TOP + 3.65, pierZ + 0.68),
			COLOR_SIGN,
			Enum.Material.SmoothPlastic,
			nil,
			false
		)
		Common.addSurfaceText(
			openBoard,
			Enum.NormalId.Front,
			"OUVERT",
			COLOR_SIGN,
			COLOR_NEON_RED,
			Enum.Font.GothamBold,
			0.05
		)
		Common.addSurfaceText(
			openBoard,
			Enum.NormalId.Back,
			"OUVERT",
			COLOR_SIGN,
			COLOR_NEON_RED,
			Enum.Font.GothamBold,
			0.05
		)
		if side > 0 then
			Common.addPointLight(openBoard, "OpenNeonLight", COLOR_NEON_RED, 0.6, 8)
		end

		-- Applique lanterne côté rue (ne dépasse pas la bordure).
		Common.createWallLantern(
			gate,
			"GateLantern" .. tag,
			center + Vector3.new(px, PLOT_TOP + 4.8, pierZ + 0.65),
			Vector3.new(0, 0, 1),
			15,
			1.05
		)

		-- Jardinière en briques strictement à l'INTÉRIEUR de la parcelle (z = 14,3).
		local planterX = side * 9.8
		Common.createPart(
			gate,
			"PlanterBox" .. tag,
			Vector3.new(3.6, 1.0, 1.35),
			center + Vector3.new(planterX, PLOT_TOP + 0.5, 14.35),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		Common.createPart(
			gate,
			"PlanterSoil" .. tag,
			Vector3.new(3.2, 0.2, 1.0),
			center + Vector3.new(planterX, PLOT_TOP + 0.96, 14.35),
			Color3.fromRGB(78, 56, 38),
			Enum.Material.Slate
		)
		Common.createPart(
			gate,
			"PlanterHedge" .. tag,
			Vector3.new(3.1, 0.95, 1.05),
			center + Vector3.new(planterX, PLOT_TOP + 1.48, 14.35),
			COLOR_FOLIAGE_A,
			Enum.Material.Grass
		)
		for f = -2, 2 do
			local flowerColor = if f == 0
				then COLOR_LEMON
				elseif f % 2 == 0 then COLOR_FLOWER_WHITE
				else COLOR_FLOWER_RED
			Common.createPart(
				gate,
				"Flower" .. tag .. (f + 3),
				Vector3.new(0.27, 0.27, 0.27),
				center + Vector3.new(planterX + f * 0.58, PLOT_TOP + 1.98, 14.4),
				flowerColor,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Ball,
				false
			)
		end

		-- Petit citronnier en pot terre cuite dans chaque coin avant intérieur.
		local potX = side * 13.4
		local potZ = 13.4
		Common.createUprightCylinder(
			gate,
			"LemonPot" .. tag,
			1.6,
			1.3,
			center + Vector3.new(potX, PLOT_TOP + 0.65, potZ),
			COLOR_ACCENT_BRICK,
			Enum.Material.Brick
		)
		Common.createUprightCylinder(
			gate,
			"LemonPotRim" .. tag,
			1.85,
			0.25,
			center + Vector3.new(potX, PLOT_TOP + 1.32, potZ),
			COLOR_ACCENT_BRICK,
			Enum.Material.Brick
		)
		Common.createUprightCylinder(
			gate,
			"LemonTrunk" .. tag,
			0.34,
			2.2,
			center + Vector3.new(potX, PLOT_TOP + 2.3, potZ),
			COLOR_WOOD_DARK,
			Enum.Material.Wood,
			false
		)
		Common.createPart(
			gate,
			"LemonCrown" .. tag,
			Vector3.new(2.1, 2.1, 2.1),
			center + Vector3.new(potX, PLOT_TOP + 3.65, potZ),
			COLOR_FOLIAGE_B,
			Enum.Material.Grass,
			Enum.PartType.Ball,
			false
		)
		for li, off in { Vector3.new(0.85, 0.2, 0.45), Vector3.new(-0.75, 0.45, 0.55), Vector3.new(0.2, -0.35, -0.9) } do
			Common.createPart(
				gate,
				"Lemon" .. tag .. li,
				Vector3.new(0.28, 0.28, 0.28),
				center + Vector3.new(potX, PLOT_TOP + 3.65, potZ) + off,
				COLOR_LEMON,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Ball,
				false
			)
		end

		-- Deuxième plante en pot près du passage (non collisionnable).
		Common.createPottedPlant(
			gate,
			"EntrancePot" .. tag,
			center + Vector3.new(side * 6.9, PLOT_TOP, 13.9),
			0.85,
			side > 0
		)
	end

	-- Linteau et enseigne bois « PIZZERIA » double-face au-dessus de l'entrée (hauteur libre > 6 studs).
	local signBeam = Common.createPart(
		gate,
		"EntranceSignBoard",
		Vector3.new(8.7, 1.35, 0.44),
		center + Vector3.new(0, PLOT_TOP + 7.25, pierZ),
		COLOR_SIGN,
		Enum.Material.WoodPlanks
	)
	Common.createPart(
		gate,
		"EntranceSignTop",
		Vector3.new(9.1, 0.22, 0.62),
		center + Vector3.new(0, PLOT_TOP + 8.0, pierZ),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	Common.createPart(
		gate,
		"EntranceSignBottom",
		Vector3.new(9.1, 0.2, 0.58),
		center + Vector3.new(0, PLOT_TOP + 6.5, pierZ),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	Common.addSurfaceText(
		signBeam,
		Enum.NormalId.Front,
		"PIZZERIA",
		COLOR_SIGN,
		COLOR_SIGN_TEXT,
		Enum.Font.GothamBold,
		1
	)
	Common.addSurfaceText(
		signBeam,
		Enum.NormalId.Back,
		"PIZZERIA",
		COLOR_SIGN,
		COLOR_SIGN_TEXT,
		Enum.Font.GothamBold,
		1
	)

	-- Auvent rayé vert/blanc/rouge incliné à 18° + lambrequin.
	local stripeColors = {
		COLOR_ITALY_GREEN,
		COLOR_ITALY_WHITE,
		COLOR_ITALY_RED,
		COLOR_ITALY_GREEN,
		COLOR_ITALY_WHITE,
		COLOR_ITALY_RED,
		COLOR_ITALY_GREEN,
		COLOR_ITALY_WHITE,
		COLOR_ITALY_RED,
	}
	local awningWidth = 8.64
	local stripeW = awningWidth / #stripeColors
	local tilt = math.rad(18)
	for i, col in stripeColors do
		local sx = -awningWidth / 2 + stripeW * (i - 0.5)
		Common.createPartCF(
			gate,
			"AwningStripe" .. i,
			Vector3.new(stripeW, 0.18, 1.8),
			CFrame.new(center + Vector3.new(sx, PLOT_TOP + 6.22, pierZ + 0.85)) * CFrame.Angles(tilt, 0, 0),
			col,
			Enum.Material.Fabric,
			nil,
			false
		)
		Common.createPart(
			gate,
			"AwningValance" .. i,
			Vector3.new(stripeW, 0.36, 0.14),
			center + Vector3.new(sx, PLOT_TOP + 5.76, pierZ + 1.70),
			col,
			Enum.Material.Fabric,
			nil,
			false
		)
	end

	-- Chevalet ardoise d'accueil à gauche de l'allée (à l'intérieur).
	local standPos = center + Vector3.new(-5.8, PLOT_TOP + 1.15, 12.2)
	local standCF = CFrame.new(standPos) * CFrame.Angles(0, math.rad(22), 0)
	local panelF = Common.createPartCF(
		gate,
		"AFrameFront",
		Vector3.new(1.5, 2.2, 0.12),
		standCF * CFrame.new(0, 0, 0.25) * CFrame.Angles(math.rad(-12), 0, 0),
		COLOR_WOOD_DARK,
		Enum.Material.Wood,
		nil,
		false
	)
	Common.createPartCF(
		gate,
		"AFrameBack",
		Vector3.new(1.5, 2.2, 0.12),
		standCF * CFrame.new(0, 0, -0.25) * CFrame.Angles(math.rad(12), 0, 0),
		COLOR_WOOD_DARK,
		Enum.Material.Wood,
		nil,
		false
	)
	Common.addSurfaceText(
		panelF,
		Enum.NormalId.Back,
		"PIZZA\nFEU DE BOIS\nFraîche !",
		Color3.fromRGB(38, 44, 40),
		Color3.fromRGB(246, 238, 214),
		Enum.Font.GothamBold,
		0.05
	)

	gate.Parent = plot
end

return Entrance

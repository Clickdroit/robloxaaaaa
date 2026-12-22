--!strict
--[[
	PlotBuilder.Decor.Facade (module serveur)
	Construit la façade arrière toscane, le toit en tuiles, les appliques, le tableau menu, l'étagère à épices et le range-bûches.
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))

local Facade = {}

local COLOR_WALL_BRICK = Common.COLOR_WALL_BRICK
local COLOR_STUCCO = Common.COLOR_STUCCO
local COLOR_STUCCO_PANEL = Common.COLOR_STUCCO_PANEL
local COLOR_STONE_TRIM = Common.COLOR_STONE_TRIM
local COLOR_ROOF_A = Common.COLOR_ROOF_A
local COLOR_ROOF_B = Common.COLOR_ROOF_B
local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_WOOD_MED = Common.COLOR_WOOD_MED
local COLOR_WOOD_LIGHT = Common.COLOR_WOOD_LIGHT
local COLOR_IRON = Common.COLOR_IRON
local COLOR_SIGN = Common.COLOR_SIGN
local COLOR_NEON_WARM = Common.COLOR_NEON_WARM
local COLOR_NEON_CYAN = Common.COLOR_NEON_CYAN
local PLOT_TOP = Common.PLOT_TOP

-- Construit la façade arrière toscane et le toit en tuiles (derrière z = -11,4).
function Facade.buildBackFacade(plot: Model, center: Vector3)
	local facade = Instance.new("Model")
	facade.Name = "BackFacade"

	-- Soubassement briques + bandeau pierre + mur enduit chaud + corniche.
	Common.createPart(
		facade,
		"WallNorthLower",
		Vector3.new(31.6, 3.2, 0.8),
		center + Vector3.new(0, PLOT_TOP + 1.6, -15.6),
		COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	Common.createPart(
		facade,
		"WallNorthDado",
		Vector3.new(31.8, 0.35, 1.05),
		center + Vector3.new(0, PLOT_TOP + 3.375, -15.55),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)
	Common.createPart(
		facade,
		"WallNorthUpper",
		Vector3.new(31.6, 6.8, 0.8),
		center + Vector3.new(0, PLOT_TOP + 6.95, -15.6),
		COLOR_STUCCO,
		Enum.Material.Concrete
	)
	Common.createPart(
		facade,
		"WallNorthCornice",
		Vector3.new(32.0, 0.45, 1.2),
		center + Vector3.new(0, PLOT_TOP + 10.575, -15.4),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)

	-- Moulures dentelées sous la corniche (relief architectural toscan).
	for i = 0, 16 do
		local dx = -14.4 + i * 1.8
		Common.createPart(
			facade,
			"CorniceDentil" .. (i + 1),
			Vector3.new(0.55, 0.26, 0.24),
			center + Vector3.new(dx, PLOT_TOP + 10.2, -14.95),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete,
			nil,
			false
		)
	end

	-- Encadrement central (met en valeur le four et la future enseigne néon étape 10).
	Common.createPart(
		facade,
		"CenterPanel",
		Vector3.new(10.1, 6.4, 0.08),
		center + Vector3.new(0, PLOT_TOP + 6.95, -15.16),
		COLOR_STUCCO_PANEL,
		Enum.Material.Concrete,
		nil,
		false
	)
	Common.createPart(
		facade,
		"CenterPilasterL",
		Vector3.new(0.7, 7.0, 0.35),
		center + Vector3.new(-5.4, PLOT_TOP + 7.05, -15.05),
		COLOR_WALL_BRICK,
		Enum.Material.Brick,
		nil,
		false
	)
	Common.createPart(
		facade,
		"CenterPilasterR",
		Vector3.new(0.7, 7.0, 0.35),
		center + Vector3.new(5.4, PLOT_TOP + 7.05, -15.05),
		COLOR_WALL_BRICK,
		Enum.Material.Brick,
		nil,
		false
	)
	-- Chapiteaux et bases de pilastres en pierre claire.
	for _, pilasterX in { -5.4, 5.4 } do
		local pTag = if pilasterX < 0 then "L" else "R"
		Common.createPart(
			facade,
			"PilasterCapital" .. pTag,
			Vector3.new(0.96, 0.34, 0.52),
			center + Vector3.new(pilasterX, PLOT_TOP + 10.4, -15.0),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete,
			nil,
			false
		)
		Common.createPart(
			facade,
			"PilasterBase" .. pTag,
			Vector3.new(0.96, 0.4, 0.52),
			center + Vector3.new(pilasterX, PLOT_TOP + 3.78, -15.0),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete,
			nil,
			false
		)
	end
	Common.createPart(
		facade,
		"CenterHeader",
		Vector3.new(11.6, 0.48, 0.48),
		center + Vector3.new(0, PLOT_TOP + 10.05, -15.0),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)

	-- Toit en pente en tuiles terre cuite (s'arrête à z = -11,5 : 0,6 stud libre devant le four palier 4).
	local roofAngle = math.rad(20)
	local roofCF = CFrame.new(center + Vector3.new(0, PLOT_TOP + 11.4, -13.95)) * CFrame.Angles(roofAngle, 0, 0)
	Common.createPartCF(
		facade,
		"RearRoofDeck",
		Vector3.new(32.0, 0.42, 5.2),
		roofCF,
		COLOR_ROOF_B,
		Enum.Material.Slate,
		nil,
		false,
		true
	)
	for i = 0, 14 do
		local rx = -14.7 + i * 2.1
		local ribColor = if i % 2 == 0 then COLOR_ROOF_A else COLOR_ROOF_B
		Common.createPartCF(
			facade,
			"RoofTileRib" .. (i + 1),
			Vector3.new(0.42, 0.28, 5.35),
			roofCF * CFrame.new(rx, 0.28, 0),
			ribColor,
			Enum.Material.Brick,
			nil,
			false
		)
	end
	-- Planche de rive avant et chevrons apparents sous le toit.
	Common.createPart(
		facade,
		"RearFascia",
		Vector3.new(32.0, 0.38, 0.28),
		center + Vector3.new(0, PLOT_TOP + 10.35, -11.55),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	for i = -4, 4 do
		Common.createPart(
			facade,
			"RoofTail" .. (i + 5),
			Vector3.new(0.32, 0.36, 3.0),
			center + Vector3.new(i * 3.6, PLOT_TOP + 10.22, -13.5),
			COLOR_WOOD_DARK,
			Enum.Material.Wood,
			nil,
			false
		)
	end

	-- Deux appliques murales encadrant la zone centrale.
	Common.createWallLantern(
		facade,
		"BackLanternL",
		center + Vector3.new(-7.0, PLOT_TOP + 7.2, -15.1),
		Vector3.new(0, 0, 1),
		12,
		0.85
	)
	Common.createWallLantern(
		facade,
		"BackLanternR",
		center + Vector3.new(7.0, PLOT_TOP + 7.2, -15.1),
		Vector3.new(0, 0, 1),
		12,
		0.85
	)

	-- Tableau menu ardoise à gauche sur le mur du fond.
	local boardPos = center + Vector3.new(-10.8, PLOT_TOP + 6.4, -15.05)
	Common.createPart(
		facade,
		"MenuFrame",
		Vector3.new(4.8, 3.6, 0.22),
		boardPos,
		COLOR_WOOD_DARK,
		Enum.Material.Wood,
		nil,
		false
	)
	local board = Common.createPart(
		facade,
		"MenuBoard",
		Vector3.new(4.2, 3.0, 0.26),
		boardPos + Vector3.new(0, 0, 0.04),
		Color3.fromRGB(36, 42, 38),
		Enum.Material.Slate,
		nil,
		false
	)
	Common.addSurfaceText(
		board,
		Enum.NormalId.Back,
		"— MENU DE LA MAISON —\nMargherita · Quattro Formaggi\nPepperoni · Diavola\nCalzone · Tiramisu\nPizza au feu de bois",
		Color3.fromRGB(36, 42, 38),
		Color3.fromRGB(246, 238, 214),
		Enum.Font.GothamBold,
		1
	)

	-- Enseigne néon « FORNO A LEGNA » au-dessus de l'étagère à épices (mur droit).
	local fornoBoard = Common.createPart(
		facade,
		"FornoNeonBoard",
		Vector3.new(7.0, 1.1, 0.14),
		center + Vector3.new(10.4, PLOT_TOP + 8.35, -15.02),
		COLOR_SIGN,
		Enum.Material.SmoothPlastic,
		nil,
		false
	)
	Common.addSurfaceText(
		fornoBoard,
		Enum.NormalId.Front,
		"FORNO A LEGNA",
		COLOR_SIGN,
		COLOR_NEON_WARM,
		Enum.Font.GothamBold,
		0.05
	)
	Common.addSurfaceText(
		fornoBoard,
		Enum.NormalId.Back,
		"FORNO A LEGNA",
		COLOR_SIGN,
		COLOR_NEON_WARM,
		Enum.Font.GothamBold,
		0.05
	)
	Common.createPart(
		facade,
		"FornoNeonTube",
		Vector3.new(7.05, 0.09, 0.09),
		center + Vector3.new(10.4, PLOT_TOP + 8.97, -14.98),
		COLOR_NEON_CYAN,
		Enum.Material.Neon,
		nil,
		false
	)
	Common.addPointLight(fornoBoard, "FornoNeonLight", Color3.fromRGB(255, 186, 110), 0.8, 11)

	-- Plantes en pot aux deux coins du mur du fond (non collisionnables).
	Common.createPottedPlant(facade, "FacadePotL", center + Vector3.new(-13.3, PLOT_TOP, -13.9), 1.15, true)
	Common.createPottedPlant(facade, "FacadePotR", center + Vector3.new(13.3, PLOT_TOP, -13.9), 1.15, false)

	-- Étagère à épices, farine et sauces à droite sur le mur du fond.
	local shelfPos = center + Vector3.new(10.8, PLOT_TOP + 5.6, -14.7)
	Common.createPart(
		facade,
		"SpiceShelf",
		Vector3.new(4.8, 0.24, 1.0),
		shelfPos,
		COLOR_WOOD_MED,
		Enum.Material.WoodPlanks,
		nil,
		false
	)
	Common.createPart(
		facade,
		"ShelfBracketL",
		Vector3.new(0.22, 0.7, 0.85),
		shelfPos + Vector3.new(-1.8, -0.45, -0.05),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	Common.createPart(
		facade,
		"ShelfBracketR",
		Vector3.new(0.22, 0.7, 0.85),
		shelfPos + Vector3.new(1.8, -0.45, -0.05),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	Common.createUprightCylinder(
		facade,
		"SauceCan1",
		0.55,
		0.75,
		shelfPos + Vector3.new(-1.4, 0.49, 0.05),
		Color3.fromRGB(198, 48, 38),
		Enum.Material.Metal,
		false
	)
	Common.createUprightCylinder(
		facade,
		"SauceCan2",
		0.55,
		0.75,
		shelfPos + Vector3.new(-0.7, 0.49, -0.08),
		Color3.fromRGB(198, 48, 38),
		Enum.Material.Metal,
		false
	)
	Common.createUprightCylinder(
		facade,
		"OliveOil",
		0.42,
		1.05,
		shelfPos + Vector3.new(0.25, 0.64, 0),
		Color3.fromRGB(96, 138, 56),
		Enum.Material.Glass,
		false
	)
	Common.createUprightCylinder(
		facade,
		"FlourJar",
		0.68,
		0.9,
		shelfPos + Vector3.new(1.3, 0.57, 0),
		Color3.fromRGB(244, 236, 218),
		Enum.Material.SmoothPlastic,
		false
	)

	-- Deux pelles à pizza rangées contre le mur à gauche du four.
	for i, px in { -7.6, -6.5 } do
		Common.createPartCF(
			facade,
			"WallPeelHandle" .. i,
			Vector3.new(0.14, 3.6, 0.14),
			CFrame.new(center + Vector3.new(px, PLOT_TOP + 2.5, -14.85)) * CFrame.Angles(math.rad(-6), 0, 0),
			COLOR_WOOD_MED,
			Enum.Material.Wood,
			nil,
			false
		)
		Common.createPartCF(
			facade,
			"WallPeelBlade" .. i,
			Vector3.new(1.05, 1.25, 0.1),
			CFrame.new(center + Vector3.new(px, PLOT_TOP + 0.75, -14.66)) * CFrame.Angles(math.rad(-6), 0, 0),
			COLOR_WOOD_LIGHT,
			Enum.Material.WoodPlanks,
			nil,
			false
		)
	end

	-- Range-bûches en fer forgé sous le menu.
	local rackX = -11.4
	local rackZ = -13.9
	Common.createPart(
		facade,
		"WoodRackFrameL",
		Vector3.new(0.16, 1.8, 1.6),
		center + Vector3.new(rackX - 1.5, PLOT_TOP + 0.9, rackZ),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	Common.createPart(
		facade,
		"WoodRackFrameR",
		Vector3.new(0.16, 1.8, 1.6),
		center + Vector3.new(rackX + 1.5, PLOT_TOP + 0.9, rackZ),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	Common.createPart(
		facade,
		"WoodRackBase",
		Vector3.new(3.16, 0.16, 1.6),
		center + Vector3.new(rackX, PLOT_TOP + 0.08, rackZ),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	for row = 0, 2 do
		local count = 4 - (row % 2)
		for col = 0, count - 1 do
			local lx = rackX - 0.95 + col * 0.62 + (row % 2) * 0.31
			local ly = PLOT_TOP + 0.42 + row * 0.46
			Common.createPartCF(
				facade,
				"FireLog",
				Vector3.new(1.65, 0.48, 0.48),
				CFrame.new(center + Vector3.new(lx, ly, rackZ)) * CFrame.Angles(0, math.pi / 2, 0),
				if (row + col) % 2 == 0 then COLOR_WOOD_DARK else COLOR_WOOD_MED,
				Enum.Material.Wood,
				Enum.PartType.Cylinder,
				false
			)
		end
	end

	facade.Parent = plot
end

return Facade

--!strict
--[[
	PlotBuilder.Decor (module serveur)
	Construit le sol de la parcelle et les éléments d'architecture : façade
	arrière toscane, murs, pergolas, arche d'entrée et comptoir de préparation.
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent:WaitForChild("Common"))

local Decor = {}

local COLOR_FLOOR = Common.COLOR_FLOOR
local COLOR_KITCHEN_FLOOR = Common.COLOR_KITCHEN_FLOOR
local COLOR_PATIO_WOOD = Common.COLOR_PATIO_WOOD
local COLOR_WALKWAY = Common.COLOR_WALKWAY
local COLOR_ACCENT_BRICK = Common.COLOR_ACCENT_BRICK
local COLOR_WALL_BRICK = Common.COLOR_WALL_BRICK
local COLOR_STUCCO = Common.COLOR_STUCCO
local COLOR_STUCCO_PANEL = Common.COLOR_STUCCO_PANEL
local COLOR_STONE_TRIM = Common.COLOR_STONE_TRIM
local COLOR_ROOF_A = Common.COLOR_ROOF_A
local COLOR_ROOF_B = Common.COLOR_ROOF_B
local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_WOOD_MED = Common.COLOR_WOOD_MED
local COLOR_WOOD_LIGHT = Common.COLOR_WOOD_LIGHT
local COLOR_SHUTTER = Common.COLOR_SHUTTER
local COLOR_IRON = Common.COLOR_IRON
local COLOR_PLINTH = Common.COLOR_PLINTH
local COLOR_SIGN = Common.COLOR_SIGN
local COLOR_SIGN_TEXT = Common.COLOR_SIGN_TEXT
local COLOR_WARM_LAMP = Common.COLOR_WARM_LAMP
local COLOR_ITALY_GREEN = Common.COLOR_ITALY_GREEN
local COLOR_ITALY_WHITE = Common.COLOR_ITALY_WHITE
local COLOR_ITALY_RED = Common.COLOR_ITALY_RED
local COLOR_FOLIAGE_A = Common.COLOR_FOLIAGE_A
local COLOR_FOLIAGE_B = Common.COLOR_FOLIAGE_B
local COLOR_LEMON = Common.COLOR_LEMON
local COLOR_FLOWER_RED = Common.COLOR_FLOWER_RED
local PLOT_SIZE = Common.PLOT_SIZE
local FLOOR_HEIGHT = Common.FLOOR_HEIGHT
local PLOT_TOP = Common.PLOT_TOP
local LOW_WALL_HEIGHT = Common.LOW_WALL_HEIGHT

-- Construit le sol de la parcelle : sol principal, pavage cuisine, terrasse bois, allée centrale et marche d'accès.
function Decor.buildGround(plot: Model, center: Vector3)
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
	Common.createPart(
		plot,
		"DiningDeck",
		Vector3.new(9.2, 0.04, 18.2),
		center + Vector3.new(-10.8, PLOT_TOP + 0.02, -6.3),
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
end

-- Construit la façade arrière toscane et le toit en tuiles (derrière z = -11,4).
function Decor.buildBackFacade(plot: Model, center: Vector3)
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
		false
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
		"— MENU —\nMargherita\nQuattro Formaggi\nPepperoni\nDiavola",
		Color3.fromRGB(36, 42, 38),
		Color3.fromRGB(246, 238, 214),
		Enum.Font.GothamBold,
		1
	)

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

-- Construit les murs latéraux (hauts côté cuisine avec fenêtres à volets, bas côté cour).
function Decor.buildSideAndFrontWalls(plot: Model, center: Vector3)
	local walls = Instance.new("Model")
	walls.Name = "PerimeterWalls"

	local half = PLOT_SIZE / 2
	local edgeX = half - 0.4 -- centre des murs est/ouest (faces extérieures à ±16,0)

	-- Piliers d'angle arrière hauts et avant bas.
	for _, sx in { -1, 1 } do
		local px = sx * (half - 0.6)
		Common.createPart(
			walls,
			"BackCornerPillar" .. (if sx < 0 then "W" else "E"),
			Vector3.new(1.2, 10.6, 1.2),
			center + Vector3.new(px, PLOT_TOP + 5.3, -15.4),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		Common.createPart(
			walls,
			"BackCornerCap" .. (if sx < 0 then "W" else "E"),
			Vector3.new(1.4, 0.32, 1.4),
			center + Vector3.new(px, PLOT_TOP + 10.76, -15.4),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)

		Common.createPart(
			walls,
			"FrontCornerPillar" .. (if sx < 0 then "W" else "E"),
			Vector3.new(1.2, 2.8, 1.2),
			center + Vector3.new(px, PLOT_TOP + 1.4, 15.4),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		Common.createPart(
			walls,
			"FrontCornerCap" .. (if sx < 0 then "W" else "E"),
			Vector3.new(1.5, 0.28, 1.5),
			center + Vector3.new(px, PLOT_TOP + 2.94, 15.4),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)

		-- Murs latéraux hauts côté cuisine avec grande fenêtre vitrée à volets vert olive.
		local sideTag = if sx < 0 then "W" else "E"
		local wx = sx * edgeX
		Common.createPart(
			walls,
			"SideKitchenBase" .. sideTag,
			Vector3.new(0.8, 2.8, 13.6),
			center + Vector3.new(wx, PLOT_TOP + 1.4, -8.4),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		Common.createPart(
			walls,
			"SideKitchenSill" .. sideTag,
			Vector3.new(1.05, 0.26, 10.4),
			center + Vector3.new(wx, PLOT_TOP + 2.93, -8.0),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		Common.createPart(
			walls,
			"SideKitchenRearPier" .. sideTag,
			Vector3.new(0.8, 4.2, 2.8),
			center + Vector3.new(wx, PLOT_TOP + 4.9, -13.8),
			COLOR_STUCCO,
			Enum.Material.Concrete
		)
		Common.createPart(
			walls,
			"SideKitchenFrontPier" .. sideTag,
			Vector3.new(0.8, 4.2, 2.0),
			center + Vector3.new(wx, PLOT_TOP + 4.9, -2.6),
			COLOR_STUCCO,
			Enum.Material.Concrete
		)
		Common.createPart(
			walls,
			"SideKitchenLintel" .. sideTag,
			Vector3.new(0.8, 0.9, 13.6),
			center + Vector3.new(wx, PLOT_TOP + 6.75, -8.4),
			COLOR_STUCCO,
			Enum.Material.Concrete
		)
		Common.createPart(
			walls,
			"SideKitchenCap" .. sideTag,
			Vector3.new(1.15, 0.3, 13.8),
			center + Vector3.new(wx, PLOT_TOP + 7.35, -8.4),
			COLOR_ROOF_A,
			Enum.Material.Brick
		)

		-- Vitre ouverte et croisillons.
		local glass = Common.createPart(
			walls,
			"WindowGlass" .. sideTag,
			Vector3.new(0.14, 3.24, 8.8),
			center + Vector3.new(wx, PLOT_TOP + 4.68, -8.0),
			Color3.fromRGB(205, 232, 245),
			Enum.Material.Glass,
			nil,
			false
		)
		glass.Transparency = 0.7
		for _, mz in { -10.2, -8.0, -5.8 } do
			Common.createPart(
				walls,
				"WindowMullion" .. sideTag,
				Vector3.new(0.24, 3.24, 0.2),
				center + Vector3.new(wx, PLOT_TOP + 4.68, mz),
				COLOR_WOOD_DARK,
				Enum.Material.Wood,
				nil,
				false
			)
		end
		-- Volets italiens ouverts (côté extérieur du mur, sans dépasser ±16,0).
		for _, sz in { -12.0, -4.0 } do
			Common.createPart(
				walls,
				"Shutter" .. sideTag,
				Vector3.new(0.22, 3.2, 1.05),
				center + Vector3.new(wx - sx * 0.44, PLOT_TOP + 4.68, sz),
				COLOR_SHUTTER,
				Enum.Material.WoodPlanks,
				nil,
				false
			)
		end

		-- Muret latéral bas (z de -1,6 à +14,8) + pilier intermédiaire + chapeau pierre.
		Common.createPart(
			walls,
			"SideLowWall" .. sideTag,
			Vector3.new(0.6, LOW_WALL_HEIGHT, 16.4),
			center + Vector3.new(wx, PLOT_TOP + LOW_WALL_HEIGHT / 2, 6.6),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		Common.createPart(
			walls,
			"SideLowCap" .. sideTag,
			Vector3.new(0.84, 0.22, 16.4),
			center + Vector3.new(wx, PLOT_TOP + LOW_WALL_HEIGHT + 0.11, 6.6),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		Common.createPart(
			walls,
			"MidPillar" .. sideTag,
			Vector3.new(1.0, 2.2, 1.0),
			center + Vector3.new(px, PLOT_TOP + 1.1, 6.6),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		Common.createPart(
			walls,
			"MidPillarCap" .. sideTag,
			Vector3.new(1.25, 0.24, 1.25),
			center + Vector3.new(px, PLOT_TOP + 2.32, 6.6),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)

		-- Muret avant (laisse une grande ouverture centrale de 8,8 studs).
		local frontSegLen = 9.6
		local frontSegCenter = 5.6 + frontSegLen / 2
		Common.createPart(
			walls,
			"FrontLowWall" .. sideTag,
			Vector3.new(frontSegLen, LOW_WALL_HEIGHT, 0.6),
			center + Vector3.new(sx * frontSegCenter, PLOT_TOP + LOW_WALL_HEIGHT / 2, 15.5),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		Common.createPart(
			walls,
			"FrontLowCap" .. sideTag,
			Vector3.new(frontSegLen, 0.22, 0.84),
			center + Vector3.new(sx * frontSegCenter, PLOT_TOP + LOW_WALL_HEIGHT + 0.11, 15.5),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
	end

	walls.Parent = plot
end

-- Construit deux pergolas latérales en bois (laissant la travée centrale du four à ciel ouvert).
function Decor.buildPergolas(plot: Model, center: Vector3)
	local pergolas = Instance.new("Model")
	pergolas.Name = "Pergolas"

	for _, side in { -1, 1 } do
		local tag = if side < 0 then "W" else "E"
		local outerX = side * 15.0
		local innerX = side * 7.6
		local midX = (outerX + innerX) / 2
		local spanW = math.abs(outerX - innerX)

		-- Poutre longitudinale côté mur.
		Common.createPart(
			pergolas,
			"LedgerBeam" .. tag,
			Vector3.new(0.45, 0.52, 11.4),
			center + Vector3.new(outerX, PLOT_TOP + 6.95, -8.3),
			COLOR_WOOD_DARK,
			Enum.Material.Wood,
			nil,
			false
		)
		-- Chevrons en porte-à-faux au-dessus de la terrasse et du comptoir.
		for i = 0, 4 do
			local rz = -12.8 + i * 2.35
			Common.createPart(
				pergolas,
				"Rafter" .. tag .. (i + 1),
				Vector3.new(spanW, 0.42, 0.36),
				center + Vector3.new(midX, PLOT_TOP + 7.15, rz),
				COLOR_WOOD_DARK,
				Enum.Material.Wood,
				nil,
				false
			)
		end
		-- Lisses supérieures longitudinales.
		for _, frac in { 0.25, 0.65, 0.96 } do
			local lx = outerX + (innerX - outerX) * frac
			Common.createPart(
				pergolas,
				"Purlin" .. tag,
				Vector3.new(0.28, 0.24, 11.2),
				center + Vector3.new(lx, PLOT_TOP + 7.45, -8.1),
				COLOR_WOOD_MED,
				Enum.Material.Wood,
				nil,
				false
			)
		end
		-- Contrefiches inclinées depuis le mur latéral (aucun poteau gênant au sol à droite).
		for _, bz in { -12.2, -3.2 } do
			Common.createPartCF(
				pergolas,
				"Brace" .. tag,
				Vector3.new(0.32, 3.6, 0.32),
				CFrame.new(center + Vector3.new(side * 13.7, PLOT_TOP + 5.75, bz))
					* CFrame.Angles(0, 0, side * math.rad(42)),
				COLOR_WOOD_DARK,
				Enum.Material.Wood,
				nil,
				false
			)
		end
		-- Touffes de vigne grimpante sur la pergola.
		for i, vz in { -11.6, -7.8, -4.2 } do
			local vx = side * (9.2 + (i % 2) * 2.6)
			local col = if i % 2 == 0 then COLOR_FOLIAGE_A else COLOR_FOLIAGE_B
			Common.createPart(
				pergolas,
				"Vine" .. tag .. i,
				Vector3.new(2.2, 0.42, 1.5),
				center + Vector3.new(vx, PLOT_TOP + 7.58, vz),
				col,
				Enum.Material.Grass,
				nil,
				false
			)
		end
		-- Petites ampoules chaudes suspendues sous les lisses.
		for i = 0, 2 do
			local gz = -11.2 + i * 3.1
			local gx = side * 9.8
			Common.createPart(
				pergolas,
				"Cord" .. tag .. i,
				Vector3.new(0.06, 0.45, 0.06),
				center + Vector3.new(gx, PLOT_TOP + 6.72, gz),
				COLOR_IRON,
				Enum.Material.Metal,
				nil,
				false
			)
			local bulb = Common.createPart(
				pergolas,
				"Bulb" .. tag .. i,
				Vector3.new(0.34, 0.34, 0.34),
				center + Vector3.new(gx, PLOT_TOP + 6.45, gz),
				COLOR_WARM_LAMP,
				Enum.Material.Neon,
				Enum.PartType.Ball,
				false
			)
			if i == 1 then
				Common.addPointLight(bulb, "PergolaGlow", Color3.fromRGB(255, 214, 140), 0.55, 11)
			end
		end
	end

	pergolas.Parent = plot
end

-- Construit l'arche d'entrée italienne avec auvent rayé incliné et jardinières intérieures.
function Decor.buildEntranceGate(plot: Model, center: Vector3)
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
		for f = -1, 1 do
			Common.createPart(
				gate,
				"Flower" .. tag .. (f + 2),
				Vector3.new(0.28, 0.28, 0.28),
				center + Vector3.new(planterX + f * 0.95, PLOT_TOP + 1.98, 14.4),
				if f == 0 then COLOR_LEMON else COLOR_FLOWER_RED,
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

-- Construit le comptoir de préparation en marbre (x de 12,4 à 15,0 : laisse la zone présentoir étape 3/5 libre).
function Decor.buildCounter(plot: Model, center: Vector3)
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

return Decor

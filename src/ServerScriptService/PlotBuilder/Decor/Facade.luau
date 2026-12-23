--!strict
--[[
	PlotBuilder.Decor.Facade (module serveur)
	Construit la façade arrière toscane, le toit en tuiles, les appliques, le tableau menu, l'étagère à épices et le range-bûches.
	Seuls les deux corps de mur du fond bloquent le joueur ; moulures, toit, enseigne et
	accessoires sont décoratifs (sans collision, sans requête, sans ombre).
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

	-- Raccourcis locaux : position relative au centre de la parcelle.
	local function part(
		name: string,
		size: Vector3,
		offset: Vector3,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		return Common.createPart(facade, name, size, center + offset, color, material, shape)
	end
	local function solid(name: string, size: Vector3, offset: Vector3, color: Color3, material: Enum.Material): Part
		return Common.createSolid(facade, name, size, center + offset, color, material)
	end
	local function cfPart(
		name: string,
		size: Vector3,
		cf: CFrame,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		castShadow: boolean?
	): Part
		return Common.createPartCF(facade, name, size, cf, color, material, shape, nil, castShadow)
	end
	local function cyl(
		name: string,
		diameter: number,
		height: number,
		position: Vector3,
		color: Color3,
		material: Enum.Material
	): Part
		return Common.createUprightCylinder(facade, name, diameter, height, position, color, material)
	end

	-- Soubassement briques + bandeau pierre + mur enduit chaud + corniche.
	solid(
		"WallNorthLower",
		Vector3.new(31.6, 3.2, 0.8),
		Vector3.new(0, PLOT_TOP + 1.6, -15.6),
		COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	part(
		"WallNorthDado",
		Vector3.new(31.8, 0.35, 1.05),
		Vector3.new(0, PLOT_TOP + 3.375, -15.55),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)
	solid(
		"WallNorthUpper",
		Vector3.new(31.6, 6.8, 0.8),
		Vector3.new(0, PLOT_TOP + 6.95, -15.6),
		COLOR_STUCCO,
		Enum.Material.Concrete
	)
	part(
		"WallNorthCornice",
		Vector3.new(32.0, 0.45, 1.2),
		Vector3.new(0, PLOT_TOP + 10.575, -15.4),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)

	-- Moulures dentelées sous la corniche (relief architectural toscan).
	for i = 0, 16 do
		local dx = -14.4 + i * 1.8
		part(
			"CorniceDentil" .. (i + 1),
			Vector3.new(0.55, 0.26, 0.24),
			Vector3.new(dx, PLOT_TOP + 10.2, -14.95),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
	end

	-- Encadrement central (met en valeur le four et la future enseigne néon étape 10).
	part(
		"CenterPanel",
		Vector3.new(10.1, 6.4, 0.08),
		Vector3.new(0, PLOT_TOP + 6.95, -15.16),
		COLOR_STUCCO_PANEL,
		Enum.Material.Concrete
	)
	part(
		"CenterPilasterL",
		Vector3.new(0.7, 7.0, 0.35),
		Vector3.new(-5.4, PLOT_TOP + 7.05, -15.05),
		COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	part(
		"CenterPilasterR",
		Vector3.new(0.7, 7.0, 0.35),
		Vector3.new(5.4, PLOT_TOP + 7.05, -15.05),
		COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	-- Chapiteaux et bases de pilastres en pierre claire.
	for _, pilasterX in { -5.4, 5.4 } do
		local pTag = if pilasterX < 0 then "L" else "R"
		part(
			"PilasterCapital" .. pTag,
			Vector3.new(0.96, 0.34, 0.52),
			Vector3.new(pilasterX, PLOT_TOP + 10.4, -15.0),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		part(
			"PilasterBase" .. pTag,
			Vector3.new(0.96, 0.4, 0.52),
			Vector3.new(pilasterX, PLOT_TOP + 3.78, -15.0),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
	end
	part(
		"CenterHeader",
		Vector3.new(11.6, 0.48, 0.48),
		Vector3.new(0, PLOT_TOP + 10.05, -15.0),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)

	-- Toit en pente en tuiles terre cuite (s'arrête à z = -11,5 : 0,6 stud libre devant le four palier 4).
	local roofAngle = math.rad(20)
	local roofCF = CFrame.new(center + Vector3.new(0, PLOT_TOP + 11.4, -13.95)) * CFrame.Angles(roofAngle, 0, 0)
	cfPart("RearRoofDeck", Vector3.new(32.0, 0.42, 5.2), roofCF, COLOR_ROOF_B, Enum.Material.Slate, nil, false)
	for i = 0, 14 do
		local rx = -14.7 + i * 2.1
		local ribColor = if i % 2 == 0 then COLOR_ROOF_A else COLOR_ROOF_B
		cfPart(
			"RoofTileRib" .. (i + 1),
			Vector3.new(0.42, 0.28, 5.35),
			roofCF * CFrame.new(rx, 0.28, 0),
			ribColor,
			Enum.Material.Brick
		)
	end
	-- Planche de rive avant et chevrons apparents sous le toit.
	part(
		"RearFascia",
		Vector3.new(32.0, 0.38, 0.28),
		Vector3.new(0, PLOT_TOP + 10.35, -11.55),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)
	for i = -4, 4 do
		part(
			"RoofTail" .. (i + 5),
			Vector3.new(0.32, 0.36, 3.0),
			Vector3.new(i * 3.6, PLOT_TOP + 10.22, -13.5),
			COLOR_WOOD_DARK,
			Enum.Material.Wood
		)
	end

	-- Deux appliques murales encadrant la zone centrale (portée réduite).
	Common.createWallLantern(
		facade,
		"BackLanternL",
		center + Vector3.new(-7.0, PLOT_TOP + 7.2, -15.1),
		Vector3.new(0, 0, 1),
		9,
		0.75
	)
	Common.createWallLantern(
		facade,
		"BackLanternR",
		center + Vector3.new(7.0, PLOT_TOP + 7.2, -15.1),
		Vector3.new(0, 0, 1),
		9,
		0.75
	)

	-- Tableau menu ardoise à gauche sur le mur du fond.
	part(
		"MenuFrame",
		Vector3.new(4.8, 3.6, 0.22),
		Vector3.new(-10.8, PLOT_TOP + 6.4, -15.05),
		COLOR_WOOD_DARK,
		Enum.Material.Wood
	)
	local board = part(
		"MenuBoard",
		Vector3.new(4.2, 3.0, 0.26),
		Vector3.new(-10.8, PLOT_TOP + 6.4, -15.01),
		Color3.fromRGB(36, 42, 38),
		Enum.Material.Slate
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
	local fornoBoard = part(
		"FornoNeonBoard",
		Vector3.new(7.0, 1.1, 0.14),
		Vector3.new(10.4, PLOT_TOP + 8.35, -15.02),
		COLOR_SIGN,
		Enum.Material.SmoothPlastic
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
	part(
		"FornoNeonTube",
		Vector3.new(7.05, 0.09, 0.09),
		Vector3.new(10.4, PLOT_TOP + 8.97, -14.98),
		COLOR_NEON_CYAN,
		Enum.Material.Neon
	)
	Common.addPointLight(fornoBoard, "FornoNeonLight", Color3.fromRGB(255, 186, 110), 0.7, 8)

	-- Plantes en pot aux deux coins du mur du fond (non collisionnables).
	local facadePotL = center + Vector3.new(-13.3, PLOT_TOP, -13.9)
	local facadePotR = center + Vector3.new(13.3, PLOT_TOP, -13.9)
	Common.createPottedPlant(facade, "FacadePotL", facadePotL, 1.15, true)
	Common.createPottedPlant(facade, "FacadePotR", facadePotR, 1.15, false)

	-- Étagère à épices, farine et sauces à droite sur le mur du fond.
	local shelfPos = center + Vector3.new(10.8, PLOT_TOP + 5.6, -14.7)
	part(
		"SpiceShelf",
		Vector3.new(4.8, 0.24, 1.0),
		Vector3.new(10.8, PLOT_TOP + 5.6, -14.7),
		COLOR_WOOD_MED,
		Enum.Material.WoodPlanks
	)
	part(
		"ShelfBracketL",
		Vector3.new(0.22, 0.7, 0.85),
		Vector3.new(9.0, PLOT_TOP + 5.15, -14.75),
		COLOR_IRON,
		Enum.Material.Metal
	)
	part(
		"ShelfBracketR",
		Vector3.new(0.22, 0.7, 0.85),
		Vector3.new(12.6, PLOT_TOP + 5.15, -14.75),
		COLOR_IRON,
		Enum.Material.Metal
	)
	cyl(
		"SauceCan1",
		0.55,
		0.75,
		shelfPos + Vector3.new(-1.4, 0.49, 0.05),
		Color3.fromRGB(198, 48, 38),
		Enum.Material.Metal
	)
	cyl(
		"SauceCan2",
		0.55,
		0.75,
		shelfPos + Vector3.new(-0.7, 0.49, -0.08),
		Color3.fromRGB(198, 48, 38),
		Enum.Material.Metal
	)
	cyl("OliveOil", 0.42, 1.05, shelfPos + Vector3.new(0.25, 0.64, 0), Color3.fromRGB(96, 138, 56), Enum.Material.Glass)
	cyl(
		"FlourJar",
		0.68,
		0.9,
		shelfPos + Vector3.new(1.3, 0.57, 0),
		Color3.fromRGB(244, 236, 218),
		Enum.Material.SmoothPlastic
	)

	-- Deux pelles à pizza rangées contre le mur à gauche du four.
	for i, px in { -7.6, -6.5 } do
		cfPart(
			"WallPeelHandle" .. i,
			Vector3.new(0.14, 3.6, 0.14),
			CFrame.new(center + Vector3.new(px, PLOT_TOP + 2.5, -14.85)) * CFrame.Angles(math.rad(-6), 0, 0),
			COLOR_WOOD_MED,
			Enum.Material.Wood
		)
		cfPart(
			"WallPeelBlade" .. i,
			Vector3.new(1.05, 1.25, 0.1),
			CFrame.new(center + Vector3.new(px, PLOT_TOP + 0.75, -14.66)) * CFrame.Angles(math.rad(-6), 0, 0),
			COLOR_WOOD_LIGHT,
			Enum.Material.WoodPlanks
		)
	end

	-- Range-bûches en fer forgé sous le menu.
	local rackX = -11.4
	local rackZ = -13.9
	part(
		"WoodRackFrameL",
		Vector3.new(0.16, 1.8, 1.6),
		Vector3.new(rackX - 1.5, PLOT_TOP + 0.9, rackZ),
		COLOR_IRON,
		Enum.Material.Metal
	)
	part(
		"WoodRackFrameR",
		Vector3.new(0.16, 1.8, 1.6),
		Vector3.new(rackX + 1.5, PLOT_TOP + 0.9, rackZ),
		COLOR_IRON,
		Enum.Material.Metal
	)
	part(
		"WoodRackBase",
		Vector3.new(3.16, 0.16, 1.6),
		Vector3.new(rackX, PLOT_TOP + 0.08, rackZ),
		COLOR_IRON,
		Enum.Material.Metal
	)
	for row = 0, 2 do
		local count = 4 - (row % 2)
		for col = 0, count - 1 do
			local lx = rackX - 0.95 + col * 0.62 + (row % 2) * 0.31
			local ly = PLOT_TOP + 0.42 + row * 0.46
			cfPart(
				"FireLog",
				Vector3.new(1.65, 0.48, 0.48),
				CFrame.new(center + Vector3.new(lx, ly, rackZ)) * CFrame.Angles(0, math.pi / 2, 0),
				if (row + col) % 2 == 0 then COLOR_WOOD_DARK else COLOR_WOOD_MED,
				Enum.Material.Wood,
				Enum.PartType.Cylinder
			)
		end
	end

	facade.Parent = plot
end

return Facade

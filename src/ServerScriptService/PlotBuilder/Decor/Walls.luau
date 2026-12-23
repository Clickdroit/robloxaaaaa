--!strict
--[[
	PlotBuilder.Decor.Walls (module serveur)
	Construit les piliers d'angle, les murs latéraux (fenêtres à volets côté cuisine, murets bas côté cour) et les murets avant.
	Seuls les corps de murs et les piliers bloquent le joueur ; chapiteaux, chapeaux, vitres,
	volets, fleurs et lierre sont décoratifs (sans collision, sans requête, sans ombre).
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))

local Walls = {}

local COLOR_WALL_BRICK = Common.COLOR_WALL_BRICK
local COLOR_STUCCO = Common.COLOR_STUCCO
local COLOR_STONE_TRIM = Common.COLOR_STONE_TRIM
local COLOR_ROOF_A = Common.COLOR_ROOF_A
local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_SHUTTER = Common.COLOR_SHUTTER
local COLOR_PLINTH = Common.COLOR_PLINTH
local COLOR_TERRACOTTA = Common.COLOR_TERRACOTTA
local COLOR_FOLIAGE_A = Common.COLOR_FOLIAGE_A
local COLOR_FOLIAGE_B = Common.COLOR_FOLIAGE_B
local COLOR_FLOWER_RED = Common.COLOR_FLOWER_RED
local COLOR_FLOWER_WHITE = Common.COLOR_FLOWER_WHITE
local PLOT_SIZE = Common.PLOT_SIZE
local PLOT_TOP = Common.PLOT_TOP
local LOW_WALL_HEIGHT = Common.LOW_WALL_HEIGHT

-- Construit les murs latéraux (hauts côté cuisine avec fenêtres à volets, bas côté cour).
function Walls.buildSideAndFrontWalls(plot: Model, center: Vector3)
	local walls = Instance.new("Model")
	walls.Name = "PerimeterWalls"

	-- Raccourcis locaux : position relative au centre de la parcelle.
	local function part(
		name: string,
		size: Vector3,
		offset: Vector3,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		return Common.createPart(walls, name, size, center + offset, color, material, shape)
	end
	local function solid(name: string, size: Vector3, offset: Vector3, color: Color3, material: Enum.Material): Part
		return Common.createSolid(walls, name, size, center + offset, color, material)
	end

	local half = PLOT_SIZE / 2
	local edgeX = half - 0.4 -- centre des murs est/ouest (faces extérieures à ±16,0)

	-- Piliers d'angle arrière hauts et avant bas.
	for _, sx in { -1, 1 } do
		local tag = if sx < 0 then "W" else "E"
		local px = sx * (half - 0.6)
		solid(
			"BackCornerPillar" .. tag,
			Vector3.new(1.2, 10.6, 1.2),
			Vector3.new(px, PLOT_TOP + 5.3, -15.4),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		part(
			"BackCornerCap" .. tag,
			Vector3.new(1.4, 0.32, 1.4),
			Vector3.new(px, PLOT_TOP + 10.76, -15.4),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		part(
			"BackCornerBand" .. tag,
			Vector3.new(1.32, 0.26, 1.32),
			Vector3.new(px, PLOT_TOP + 7.9, -15.4),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)

		solid(
			"FrontCornerPillar" .. tag,
			Vector3.new(1.2, 2.8, 1.2),
			Vector3.new(px, PLOT_TOP + 1.4, 15.4),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		part(
			"FrontCornerCap" .. tag,
			Vector3.new(1.5, 0.28, 1.5),
			Vector3.new(px, PLOT_TOP + 2.94, 15.4),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		part(
			"FrontCornerFinial" .. tag,
			Vector3.new(0.46, 0.46, 0.46),
			Vector3.new(px, PLOT_TOP + 3.3, 15.4),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete,
			Enum.PartType.Ball
		)

		-- Murs latéraux hauts côté cuisine avec grande fenêtre vitrée à volets vert olive.
		local wx = sx * edgeX
		solid(
			"SideKitchenBase" .. tag,
			Vector3.new(0.8, 2.8, 13.6),
			Vector3.new(wx, PLOT_TOP + 1.4, -8.4),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		part(
			"SideKitchenSill" .. tag,
			Vector3.new(1.05, 0.26, 10.4),
			Vector3.new(wx, PLOT_TOP + 2.93, -8.0),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		solid(
			"SideKitchenRearPier" .. tag,
			Vector3.new(0.8, 4.2, 2.8),
			Vector3.new(wx, PLOT_TOP + 4.9, -13.8),
			COLOR_STUCCO,
			Enum.Material.Concrete
		)
		solid(
			"SideKitchenFrontPier" .. tag,
			Vector3.new(0.8, 4.2, 2.0),
			Vector3.new(wx, PLOT_TOP + 4.9, -2.6),
			COLOR_STUCCO,
			Enum.Material.Concrete
		)
		part(
			"SideKitchenLintel" .. tag,
			Vector3.new(0.8, 0.9, 13.6),
			Vector3.new(wx, PLOT_TOP + 6.75, -8.4),
			COLOR_STUCCO,
			Enum.Material.Concrete
		)
		part(
			"SideKitchenCap" .. tag,
			Vector3.new(1.15, 0.3, 13.8),
			Vector3.new(wx, PLOT_TOP + 7.35, -8.4),
			COLOR_ROOF_A,
			Enum.Material.Brick
		)

		-- Vitre ouverte et croisillons.
		local glass = part(
			"WindowGlass" .. tag,
			Vector3.new(0.14, 3.24, 8.8),
			Vector3.new(wx, PLOT_TOP + 4.68, -8.0),
			Color3.fromRGB(205, 232, 245),
			Enum.Material.Glass
		)
		glass.Transparency = 0.7
		for _, mz in { -10.2, -8.0, -5.8 } do
			part(
				"WindowMullion" .. tag,
				Vector3.new(0.24, 3.24, 0.2),
				Vector3.new(wx, PLOT_TOP + 4.68, mz),
				COLOR_WOOD_DARK,
				Enum.Material.Wood
			)
		end
		-- Volets italiens ouverts (côté extérieur du mur, sans dépasser ±16,0).
		for _, sz in { -12.0, -4.0 } do
			part(
				"Shutter" .. tag,
				Vector3.new(0.22, 3.2, 1.05),
				Vector3.new(wx - sx * 0.44, PLOT_TOP + 4.68, sz),
				COLOR_SHUTTER,
				Enum.Material.WoodPlanks
			)
		end

		-- Jardinière de fleurs sous la fenêtre, côté cour (mur ouest uniquement : le comptoir
		-- longe le mur est).
		if sx < 0 then
			local boxX = wx + 0.68
			part(
				"WindowFlowerBox" .. tag,
				Vector3.new(0.55, 0.38, 4.6),
				Vector3.new(boxX, PLOT_TOP + 3.22, -8.0),
				COLOR_TERRACOTTA,
				Enum.Material.Brick
			)
			part(
				"WindowFlowerFoliage" .. tag,
				Vector3.new(0.46, 0.28, 4.3),
				Vector3.new(boxX, PLOT_TOP + 3.5, -8.0),
				COLOR_FOLIAGE_A,
				Enum.Material.Grass
			)
			for fi = 0, 4 do
				local fz = -9.7 + fi * 0.85
				part(
					"WindowFlower" .. tag .. fi,
					Vector3.new(0.24, 0.24, 0.24),
					Vector3.new(boxX + 0.14, PLOT_TOP + 3.72, fz),
					if fi % 2 == 0 then COLOR_FLOWER_RED else COLOR_FLOWER_WHITE,
					Enum.Material.SmoothPlastic,
					Enum.PartType.Ball
				)
			end
		end

		-- Muret latéral bas (z de -1,6 à +14,8) + pilier intermédiaire + chapeau pierre.
		solid(
			"SideLowWall" .. tag,
			Vector3.new(0.6, LOW_WALL_HEIGHT, 16.4),
			Vector3.new(wx, PLOT_TOP + LOW_WALL_HEIGHT / 2, 6.6),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		part(
			"SideLowCap" .. tag,
			Vector3.new(0.84, 0.22, 16.4),
			Vector3.new(wx, PLOT_TOP + LOW_WALL_HEIGHT + 0.11, 6.6),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		solid(
			"MidPillar" .. tag,
			Vector3.new(1.0, 2.2, 1.0),
			Vector3.new(px, PLOT_TOP + 1.1, 6.6),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		part(
			"MidPillarCap" .. tag,
			Vector3.new(1.25, 0.24, 1.25),
			Vector3.new(px, PLOT_TOP + 2.32, 6.6),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		part(
			"SideLowPlinth" .. tag,
			Vector3.new(0.72, 0.3, 16.4),
			Vector3.new(wx, PLOT_TOP + 0.15, 6.6),
			COLOR_PLINTH,
			Enum.Material.Slate
		)

		-- Muret avant (laisse une grande ouverture centrale de 8,8 studs).
		local frontSegLen = 9.6
		local frontSegCenter = 5.6 + frontSegLen / 2
		solid(
			"FrontLowWall" .. tag,
			Vector3.new(frontSegLen, LOW_WALL_HEIGHT, 0.6),
			Vector3.new(sx * frontSegCenter, PLOT_TOP + LOW_WALL_HEIGHT / 2, 15.5),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		part(
			"FrontLowCap" .. tag,
			Vector3.new(frontSegLen, 0.22, 0.84),
			Vector3.new(sx * frontSegCenter, PLOT_TOP + LOW_WALL_HEIGHT + 0.11, 15.5),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		part(
			"FrontLowPlinth" .. tag,
			Vector3.new(frontSegLen, 0.3, 0.72),
			Vector3.new(sx * frontSegCenter, PLOT_TOP + 0.15, 15.5),
			COLOR_PLINTH,
			Enum.Material.Slate
		)
		-- Touffes de lierre posées sur le chapeau du muret avant.
		for iv = 0, 2 do
			local ix = sx * (7.2 + iv * 2.4)
			part(
				"FrontIvy" .. tag .. iv,
				Vector3.new(1.5, 0.42, 0.5),
				Vector3.new(ix, PLOT_TOP + LOW_WALL_HEIGHT + 0.34, 15.5),
				if iv % 2 == 0 then COLOR_FOLIAGE_A else COLOR_FOLIAGE_B,
				Enum.Material.Grass
			)
		end
	end

	walls.Parent = plot
end

return Walls

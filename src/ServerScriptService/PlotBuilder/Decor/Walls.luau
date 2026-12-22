--!strict
--[[
	PlotBuilder.Decor.Walls (module serveur)
	Construit les piliers d'angle, les murs latéraux (fenêtres à volets côté cuisine, murets bas côté cour) et les murets avant.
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
			"BackCornerBand" .. (if sx < 0 then "W" else "E"),
			Vector3.new(1.32, 0.26, 1.32),
			center + Vector3.new(px, PLOT_TOP + 7.9, -15.4),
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
		Common.createPart(
			walls,
			"FrontCornerFinial" .. (if sx < 0 then "W" else "E"),
			Vector3.new(0.46, 0.46, 0.46),
			center + Vector3.new(px, PLOT_TOP + 3.3, 15.4),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete,
			Enum.PartType.Ball,
			false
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

		-- Jardinière de fleurs sous la fenêtre, côté cour (mur ouest uniquement : le comptoir
		-- longe le mur est).
		if sx < 0 then
			local boxX = wx + 0.68
			Common.createPart(
				walls,
				"WindowFlowerBox" .. sideTag,
				Vector3.new(0.55, 0.38, 4.6),
				center + Vector3.new(boxX, PLOT_TOP + 3.22, -8.0),
				COLOR_TERRACOTTA,
				Enum.Material.Brick,
				nil,
				false
			)
			Common.createPart(
				walls,
				"WindowFlowerFoliage" .. sideTag,
				Vector3.new(0.46, 0.28, 4.3),
				center + Vector3.new(boxX, PLOT_TOP + 3.5, -8.0),
				COLOR_FOLIAGE_A,
				Enum.Material.Grass,
				nil,
				false
			)
			for fi = 0, 4 do
				local fz = -9.7 + fi * 0.85
				Common.createPart(
					walls,
					"WindowFlower" .. sideTag .. fi,
					Vector3.new(0.24, 0.24, 0.24),
					center + Vector3.new(boxX + 0.14, PLOT_TOP + 3.72, fz),
					if fi % 2 == 0 then COLOR_FLOWER_RED else COLOR_FLOWER_WHITE,
					Enum.Material.SmoothPlastic,
					Enum.PartType.Ball,
					false
				)
			end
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
		Common.createPart(
			walls,
			"SideLowPlinth" .. sideTag,
			Vector3.new(0.72, 0.3, 16.4),
			center + Vector3.new(wx, PLOT_TOP + 0.15, 6.6),
			COLOR_PLINTH,
			Enum.Material.Slate,
			nil,
			false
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
		Common.createPart(
			walls,
			"FrontLowPlinth" .. sideTag,
			Vector3.new(frontSegLen, 0.3, 0.72),
			center + Vector3.new(sx * frontSegCenter, PLOT_TOP + 0.15, 15.5),
			COLOR_PLINTH,
			Enum.Material.Slate,
			nil,
			false
		)
		-- Touffes de lierre posées sur le chapeau du muret avant.
		for iv = 0, 2 do
			local ix = sx * (7.2 + iv * 2.4)
			Common.createPart(
				walls,
				"FrontIvy" .. sideTag .. iv,
				Vector3.new(1.5, 0.42, 0.5),
				center + Vector3.new(ix, PLOT_TOP + LOW_WALL_HEIGHT + 0.34, 15.5),
				if iv % 2 == 0 then COLOR_FOLIAGE_A else COLOR_FOLIAGE_B,
				Enum.Material.Grass,
				nil,
				false
			)
		end
	end

	walls.Parent = plot
end

return Walls

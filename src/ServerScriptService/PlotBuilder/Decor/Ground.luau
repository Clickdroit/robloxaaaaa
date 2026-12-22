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
end

return Ground

--!strict
--[[
	PlotBuilder.StartupSite (module serveur)
	Prépare le terrain nu d'une parcelle de nouveau joueur (refonte holographique) :
	- sol de terre praticable, marche d'accès, zones de terre tassée et cailloux (décor) ;
	- cônes de chantier près de l'entrée.
	Aucun bâtiment, four, comptoir, présentoir, table, panneau ni bouton n'est construit ici :
	les emplacements (SlotPads) sont posés par ConstructionSlotService et les constructions
	par ConstructionService. Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent:WaitForChild("Common"))

local StartupSite = {}

local PLOT_TOP = Common.PLOT_TOP
local PLOT_SIZE = Common.PLOT_SIZE
local FLOOR_HEIGHT = Common.FLOOR_HEIGHT

-- Palette du chantier.
local COLOR_EARTH = Color3.fromRGB(132, 108, 80)
local COLOR_EARTH_LIGHT = Color3.fromRGB(148, 124, 94)
local COLOR_PEBBLE = Color3.fromRGB(158, 150, 138)
local COLOR_CONE = Color3.fromRGB(240, 112, 40)
local COLOR_CONE_STRIPE = Color3.fromRGB(246, 240, 230)
local COLOR_CONE_BASE = Color3.fromRGB(64, 58, 54)

-- Positions relatives au centre de la parcelle.
local CONE_OFFSETS = { Vector3.new(-5.6, 0, 13.4), Vector3.new(5.6, 0, 13.4) }

-- Crée un cône de chantier décoratif (aucune collision).
local function addCone(parent: Instance, center: Vector3, offset: Vector3, index: number)
	local basePos = center + Vector3.new(offset.X, PLOT_TOP, offset.Z)
	local model = Instance.new("Model")
	model.Name = "SiteCone" .. index
	Common.createPart(
		model,
		"Base",
		Vector3.new(1.5, 0.14, 1.5),
		basePos + Vector3.new(0, 0.07, 0),
		COLOR_CONE_BASE,
		Enum.Material.SmoothPlastic
	)
	Common.createPart(
		model,
		"Body",
		Vector3.new(0.72, 1.15, 0.72),
		basePos + Vector3.new(0, 0.7, 0),
		COLOR_CONE,
		Enum.Material.SmoothPlastic
	)
	Common.createPart(
		model,
		"Stripe",
		Vector3.new(0.8, 0.24, 0.8),
		basePos + Vector3.new(0, 0.62, 0),
		COLOR_CONE_STRIPE,
		Enum.Material.SmoothPlastic
	)
	model.Parent = parent
end

-- Prépare le terrain nu du chantier : sol de terre praticable, marche d'accès, cailloux et cônes.
-- Idempotent : ne fait rien si le sol existe déjà.
function StartupSite.prepareGround(plot: Model, center: Vector3)
	if plot:FindFirstChild("Floor") then
		return
	end

	-- 1. Sol : seule pièce qui porte le joueur, même hauteur que l'ancienne parcelle.
	Common.createSolid(
		plot,
		"Floor",
		Vector3.new(PLOT_SIZE, FLOOR_HEIGHT, PLOT_SIZE),
		center + Vector3.new(0, FLOOR_HEIGHT / 2, 0),
		COLOR_EARTH,
		Enum.Material.Ground,
		nil,
		false
	)
	Common.createSolid(
		plot,
		"EntryStep",
		Vector3.new(8.8, 0.3, 1.0),
		center + Vector3.new(0, 0.15, 16.0),
		COLOR_PEBBLE,
		Enum.Material.Cobblestone,
		nil,
		false
	)

	-- 2. Zones de terre tassée et cailloux épars (purement décoratifs, sans collision).
	local patches = {
		{ name = "EarthPatch1", size = Vector3.new(7.5, 0.03, 5.5), offset = Vector3.new(-4.5, 0, 7.5), light = true },
		{ name = "EarthPatch2", size = Vector3.new(6.0, 0.03, 4.5), offset = Vector3.new(6.0, 0, -1.5), light = false },
		{
			name = "EarthPatch3",
			size = Vector3.new(5.0, 0.03, 4.0),
			offset = Vector3.new(-8.0, 0, -10.5),
			light = true,
		},
		{ name = "EarthPatch4", size = Vector3.new(4.2, 0.03, 3.6), offset = Vector3.new(8.5, 0, 9.0), light = false },
	}
	for _, patch in patches do
		Common.createPart(
			plot,
			patch.name,
			patch.size,
			center + patch.offset + Vector3.new(0, PLOT_TOP + 0.016, 0),
			if patch.light then COLOR_EARTH_LIGHT else COLOR_EARTH,
			Enum.Material.Ground
		)
	end
	local pebbles = {
		Vector3.new(-11.5, 0.12, 9.5),
		Vector3.new(-2.2, 0.1, 12.4),
		Vector3.new(3.1, 0.11, 10.2),
		Vector3.new(11.2, 0.1, -4.4),
		Vector3.new(-10.8, 0.1, -2.2),
		Vector3.new(2.4, 0.1, -12.0),
		Vector3.new(-3.8, 0.1, 3.2),
		Vector3.new(10.4, 0.1, 11.6),
	}
	for index, offset in pebbles do
		Common.createPart(
			plot,
			"Pebble" .. index,
			Vector3.new(0.75, 0.4, 0.6) * (0.7 + (index % 3) * 0.2),
			center + Vector3.new(offset.X, PLOT_TOP + offset.Y, offset.Z),
			COLOR_PEBBLE,
			Enum.Material.Slate,
			Enum.PartType.Ball
		)
	end

	-- 3. Cônes de chantier près de l'entrée.
	for index, offset in CONE_OFFSETS do
		addCone(plot, center, offset, index)
	end
end

return StartupSite

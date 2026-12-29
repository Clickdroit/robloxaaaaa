--!strict
--[[
	PlotBuilder.TableSet (module serveur)
	Petites tables bistrot des zones construites (Tables, Terrasse, Salle supplémentaire) :
	une table repose sur le sol et porte deux chaises face à face. Le repère client de la
	chaise sud est ajouté dans le dossier « TableSpots » (Table<index>) pour que
	CustomerService place les clients exactement comme sur une parcelle legacy.
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent:WaitForChild("Common"))
local CustomerSpots = require(script.Parent:WaitForChild("CustomerSpots"))

local TableSet = {}

local PLOT_TOP = Common.PLOT_TOP
local COLOR_WOOD_MED = Common.COLOR_WOOD_MED
local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_IRON = Common.COLOR_IRON
local COLOR_ITALY_WHITE = Common.COLOR_ITALY_WHITE
local COLOR_WARM_LAMP = Common.COLOR_WARM_LAMP
local COLOR_CREAM = Common.COLOR_CREAM

-- Crée une table bistrot centrée sur (x, z) relatif au centre de la parcelle, posée sur le
-- sol à la hauteur floorY (relative au centre). compact = true pour les annexes et la
-- terrasse (chaises plus proches, table plus petite). parent = modèle de la construction
-- propriétaire (Tables, Terrace, DiningRoom) : la table en fait partie et suit donc son
-- hologramme et son animation progressive (nil = posée directement sur la parcelle).
-- Renvoie le modèle de la table.
function TableSet.buildTable(
	plot: Model,
	center: Vector3,
	x: number,
	z: number,
	index: number,
	floorY: number,
	compact: boolean?,
	parent: Instance?
): Model
	local model = Instance.new("Model")
	model.Name = "Table" .. index
	local base = center + Vector3.new(x, floorY, z)
	local chairOffset = if compact == true then 1.55 else 2.25
	local topDiameter = if compact == true then 2.25 else 2.8
	local topHeight = 2.25

	local function part(
		name: string,
		size: Vector3,
		rel: Vector3,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?
	): Part
		return Common.createPart(model, name, size, base + rel, color, material, shape)
	end
	local function cyl(
		name: string,
		diameter: number,
		height: number,
		rel: Vector3,
		color: Color3,
		material: Enum.Material,
		solid: boolean?
	): Part
		return Common.createUprightCylinder(model, name, diameter, height, base + rel, color, material, solid == true)
	end
	local function chair(name: string, relZ: number, backSign: number)
		local chairModel = Instance.new("Model")
		chairModel.Name = name
		local seatPos = Vector3.new(0, 0, relZ)
		local function cpart(
			partName: string,
			size: Vector3,
			crel: Vector3,
			color: Color3,
			material: Enum.Material
		): Part
			return Common.createPart(chairModel, partName, size, base + seatPos + crel, color, material)
		end
		-- Assise et coussin : le coussin sert de repère client (CustomerSpots.addTableSpot).
		Common.createSolid(
			chairModel,
			"Seat",
			Vector3.new(1.15, 0.18, 1.15),
			base + seatPos + Vector3.new(0, 1.15, 0),
			COLOR_WOOD_DARK,
			Enum.Material.Wood
		)
		cpart(
			"Cushion",
			Vector3.new(1.05, 0.14, 1.05),
			Vector3.new(0, 1.4, 0),
			Common.COLOR_ITALY_RED,
			Enum.Material.Fabric
		)
		for _, off in { { -0.48, -0.48 }, { 0.48, -0.48 }, { -0.48, 0.48 }, { 0.48, 0.48 } } do
			cpart(
				"Leg",
				Vector3.new(0.12, 1.1, 0.12),
				Vector3.new(off[1], 0.55, off[2]),
				COLOR_IRON,
				Enum.Material.Metal
			)
		end
		local backZ = backSign * 0.52
		cpart(
			"BackPost1",
			Vector3.new(0.12, 1.9, 0.12),
			Vector3.new(-0.48, 2.05, backZ),
			COLOR_WOOD_DARK,
			Enum.Material.Wood
		)
		cpart(
			"BackPost2",
			Vector3.new(0.12, 1.9, 0.12),
			Vector3.new(0.48, 2.05, backZ),
			COLOR_WOOD_DARK,
			Enum.Material.Wood
		)
		cpart("BackSlat1", Vector3.new(1.05, 0.22, 0.1), Vector3.new(0, 2.3, backZ), COLOR_WOOD_MED, Enum.Material.Wood)
		cpart(
			"BackSlat2",
			Vector3.new(1.05, 0.24, 0.1),
			Vector3.new(0, 2.72, backZ),
			COLOR_WOOD_MED,
			Enum.Material.Wood
		)
		chairModel.Parent = model
	end

	-- Pied en fonte et plateau (seules pièces qui bloquent le joueur).
	part("FootCrossX", Vector3.new(1.5, 0.12, 0.28), Vector3.new(0, 0.06, 0), COLOR_IRON, Enum.Material.Metal)
	part("FootCrossZ", Vector3.new(0.28, 0.12, 1.5), Vector3.new(0, 0.06, 0), COLOR_IRON, Enum.Material.Metal)
	cyl("Pedestal", 0.34, topHeight, Vector3.new(0, topHeight / 2 + 0.05, 0), COLOR_IRON, Enum.Material.Metal, true)
	cyl("WoodTop", topDiameter, 0.2, Vector3.new(0, topHeight + 0.1, 0), COLOR_WOOD_MED, Enum.Material.Wood, true)

	-- Nappe, chemin de table et assiette (décoratifs).
	cyl(
		"ClothBase",
		topDiameter + 0.06,
		0.08,
		Vector3.new(0, topHeight + 0.22, 0),
		COLOR_ITALY_WHITE,
		Enum.Material.Fabric
	)
	part(
		"ClothRunner",
		Vector3.new(0.7, 0.08, topDiameter - 0.1),
		Vector3.new(0, topHeight + 0.24, 0),
		Common.COLOR_ITALY_RED,
		Enum.Material.Fabric
	)
	cyl("CandleJar", 0.26, 0.36, Vector3.new(0, topHeight + 0.44, 0), COLOR_WARM_LAMP, Enum.Material.Neon)
	cyl("Plate", 0.78, 0.07, Vector3.new(-0.42, topHeight + 0.3, 0.5), COLOR_CREAM, Enum.Material.SmoothPlastic)

	-- Deux chaises bistrot face à face.
	chair("ChairNorth", -chairOffset, -1)
	chair("ChairSouth", chairOffset, 1)

	model.Parent = if parent ~= nil then parent else plot
	-- Repère de la chaise sud pour les clients (dossier « TableSpots », attribut TableName).
	CustomerSpots.addTableSpot(plot, model, index)
	return model
end

TableSet.FLOOR_Y = PLOT_TOP
TableSet.SLAB_FLOOR_Y = PLOT_TOP + 0.3

return TableSet

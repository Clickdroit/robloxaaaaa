--!strict
--[[
	PlotBuilder.Constructions.Walls (module serveur)
	Constructeur des murs du chantier (contrat raise_walls, 25 €), enregistré sous
	l'identifiant "walls" dans ConstructionBuilder par PlotBuilder.
	Quatre murs de salle posés sur la dalle de la fondation, avec l'ouverture de la porte
	d'entrée au centre du mur avant (la porte elle-même reste une construction optionnelle).
	Le module ne décide de rien : l'achat, le prix et le contrat sont gérés par ConstructionService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local Foundation = require(script.Parent.Parent:WaitForChild("Foundation"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Walls = {}

Walls.MODEL_NAME = "Walls"

local HALF_X = Foundation.SLAB_SIZE.X / 2
local HALF_Z = Foundation.SLAB_SIZE.Z / 2
local SLAB_CENTER = Foundation.SLAB_OFFSET
local SLAB_TOP = SLAB_CENTER.Y + Foundation.SLAB_SIZE.Y / 2

local WALL_HEIGHT = 7.0
local WALL_THICKNESS = 0.5
local DOOR_WIDTH = 5.5
local DOOR_HEIGHT = 5.5

-- Construit les murs dans le contexte de parcelle fourni par ConstructionBuilder.
function Walls.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Walls.MODEL_NAME

	local backZ = SLAB_CENTER.Z - HALF_Z + WALL_THICKNESS / 2
	local frontZ = SLAB_CENTER.Z + HALF_Z - WALL_THICKNESS / 2
	local sideX = HALF_X - WALL_THICKNESS / 2
	local wallY = SLAB_TOP + WALL_HEIGHT / 2
	local innerLength = (HALF_Z - WALL_THICKNESS) * 2

	local function at(x: number, y: number, z: number): Vector3
		return center + Vector3.new(x, y, z)
	end
	local function solid(
		name: string,
		size: Vector3,
		x: number,
		y: number,
		z: number,
		color: Color3,
		material: Enum.Material
	): Part
		return Common.createSolid(model, name, size, at(x, y, z), color, material)
	end
	local function decor(
		name: string,
		size: Vector3,
		x: number,
		y: number,
		z: number,
		color: Color3,
		material: Enum.Material,
		castShadow: boolean?
	): Part
		return Common.createPart(model, name, size, at(x, y, z), color, material, nil, nil, castShadow)
	end

	-- 1. Murs principaux (seules pièces qui bloquent le joueur) : enduit toscan sur la dalle.
	--    Mur arrière, murs latéraux et mur avant percé de l'ouverture d'entrée (5,5 studs).
	solid(
		"WallNorth",
		Vector3.new(HALF_X * 2, WALL_HEIGHT, WALL_THICKNESS),
		0,
		wallY,
		backZ,
		Common.COLOR_STUCCO,
		Enum.Material.Plaster
	)
	solid(
		"WallWest",
		Vector3.new(WALL_THICKNESS, WALL_HEIGHT, innerLength),
		-sideX,
		wallY,
		SLAB_CENTER.Z,
		Common.COLOR_STUCCO,
		Enum.Material.Plaster
	)
	solid(
		"WallEast",
		Vector3.new(WALL_THICKNESS, WALL_HEIGHT, innerLength),
		sideX,
		wallY,
		SLAB_CENTER.Z,
		Common.COLOR_STUCCO,
		Enum.Material.Plaster
	)
	local frontSegmentWidth = (HALF_X * 2 - DOOR_WIDTH) / 2
	local frontSegmentX = DOOR_WIDTH / 2 + frontSegmentWidth / 2
	solid(
		"WallSouthWest",
		Vector3.new(frontSegmentWidth, WALL_HEIGHT, WALL_THICKNESS),
		-frontSegmentX,
		wallY,
		frontZ,
		Common.COLOR_STUCCO,
		Enum.Material.Plaster
	)
	solid(
		"WallSouthEast",
		Vector3.new(frontSegmentWidth, WALL_HEIGHT, WALL_THICKNESS),
		frontSegmentX,
		wallY,
		frontZ,
		Common.COLOR_STUCCO,
		Enum.Material.Plaster
	)
	-- Linteau au-dessus de l'ouverture d'entrée.
	solid(
		"WallSouthLintel",
		Vector3.new(DOOR_WIDTH, WALL_HEIGHT - DOOR_HEIGHT, WALL_THICKNESS),
		0,
		SLAB_TOP + DOOR_HEIGHT + (WALL_HEIGHT - DOOR_HEIGHT) / 2,
		frontZ,
		Common.COLOR_STUCCO,
		Enum.Material.Plaster
	)

	-- 2. Soubassement en briques (décoratif), légèrement en relief sur chaque mur.
	local baseY = SLAB_TOP + 0.55
	decor(
		"BaseNorth",
		Vector3.new(HALF_X * 2 + 0.1, 1.1, WALL_THICKNESS + 0.08),
		0,
		baseY,
		backZ,
		Common.COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	decor(
		"BaseWest",
		Vector3.new(WALL_THICKNESS + 0.08, 1.1, innerLength),
		-sideX,
		baseY,
		SLAB_CENTER.Z,
		Common.COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	decor(
		"BaseEast",
		Vector3.new(WALL_THICKNESS + 0.08, 1.1, innerLength),
		sideX,
		baseY,
		SLAB_CENTER.Z,
		Common.COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	decor(
		"BaseSouthWest",
		Vector3.new(frontSegmentWidth + 0.05, 1.1, WALL_THICKNESS + 0.08),
		-frontSegmentX,
		baseY,
		frontZ,
		Common.COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	decor(
		"BaseSouthEast",
		Vector3.new(frontSegmentWidth + 0.05, 1.1, WALL_THICKNESS + 0.08),
		frontSegmentX,
		baseY,
		frontZ,
		Common.COLOR_WALL_BRICK,
		Enum.Material.Brick
	)

	-- 3. Corniche en pierre sur le dessus des murs (décorative).
	local capY = SLAB_TOP + WALL_HEIGHT + 0.13
	local capSize = Vector3.new(WALL_THICKNESS + 0.24, 0.26, WALL_THICKNESS + 0.24)
	decor(
		"CapNorth",
		Vector3.new(HALF_X * 2 + 0.4, 0.26, capSize.Z),
		0,
		capY,
		backZ,
		Common.COLOR_STONE_TRIM,
		Enum.Material.Marble
	)
	decor(
		"CapSouth",
		Vector3.new(HALF_X * 2 + 0.4, 0.26, capSize.Z),
		0,
		capY,
		frontZ,
		Common.COLOR_STONE_TRIM,
		Enum.Material.Marble
	)
	decor(
		"CapWest",
		Vector3.new(capSize.X, 0.26, innerLength),
		-sideX,
		capY,
		SLAB_CENTER.Z,
		Common.COLOR_STONE_TRIM,
		Enum.Material.Marble
	)
	decor(
		"CapEast",
		Vector3.new(capSize.X, 0.26, innerLength),
		sideX,
		capY,
		SLAB_CENTER.Z,
		Common.COLOR_STONE_TRIM,
		Enum.Material.Marble
	)

	-- 4. Piliers d'angle et encadrement en bois de l'ouverture d'entrée (décoratifs).
	for _, corner in
		{
			{ name = "NW", x = -sideX, z = backZ },
			{ name = "NE", x = sideX, z = backZ },
			{ name = "SW", x = -sideX, z = frontZ },
			{ name = "SE", x = sideX, z = frontZ },
		}
	do
		decor(
			"Pilaster" .. corner.name,
			Vector3.new(0.8, WALL_HEIGHT, 0.8),
			corner.x,
			wallY,
			corner.z,
			Common.COLOR_STUCCO_PANEL,
			Enum.Material.Plaster,
			true
		)
	end
	for _, side in { -1, 1 } do
		decor(
			if side < 0 then "DoorPostWest" else "DoorPostEast",
			Vector3.new(0.36, DOOR_HEIGHT, WALL_THICKNESS + 0.2),
			side * (DOOR_WIDTH / 2 + 0.18),
			SLAB_TOP + DOOR_HEIGHT / 2,
			frontZ,
			Common.COLOR_WOOD_DARK,
			Enum.Material.Wood,
			true
		)
	end
	decor(
		"DoorBeam",
		Vector3.new(DOOR_WIDTH + 0.72, 0.34, WALL_THICKNESS + 0.24),
		0,
		SLAB_TOP + DOOR_HEIGHT + 0.17,
		frontZ,
		Common.COLOR_WOOD_DARK,
		Enum.Material.Wood,
		true
	)

	model.Parent = plot
	return { instance = model }
end

return Walls

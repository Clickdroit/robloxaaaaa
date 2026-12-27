--!strict
--[[
	PlotBuilder.Constructions.Oven (module serveur)
	Constructeur du four à pizza du chantier (contrat kitchen, 40 €), enregistré sous
	l'identifiant "oven" dans ConstructionBuilder par PlotBuilder.
	Four napolitain compact posé sur la dalle de la salle : socle, corps en briques, dôme,
	cheminée, bouche avec feu et lueur. Le module ne décide de rien : l'achat, le prix et le
	contrat sont gérés par ConstructionService.
]]

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local ConstructionBuilder = require(script.Parent.Parent.Parent:WaitForChild("ConstructionBuilder"))

local Oven = {}

Oven.MODEL_NAME = "Oven"

local PLOT_TOP = Common.PLOT_TOP
local SLAB_TOP = PLOT_TOP + 0.3

-- Position du four dans la salle : côté arrière gauche, bouche tournée vers l'entrée.
local OVEN_X = -4.6
local OVEN_Z = -10.0

-- Construit le four dans le contexte de parcelle fourni par ConstructionBuilder.
function Oven.build(context: ConstructionBuilder.BuildContext): ConstructionBuilder.BuildResult
	local plot = context.plot :: Model
	local center = context.center :: Vector3
	local model = Instance.new("Model")
	model.Name = Oven.MODEL_NAME

	local origin = center + Vector3.new(OVEN_X, SLAB_TOP, OVEN_Z)
	local function at(dx: number, dy: number, dz: number): Vector3
		return origin + Vector3.new(dx, dy, dz)
	end
	local function decor(
		name: string,
		size: Vector3,
		dx: number,
		dy: number,
		dz: number,
		color: Color3,
		material: Enum.Material,
		shape: Enum.PartType?,
		castShadow: boolean?
	): Part
		return Common.createPart(model, name, size, at(dx, dy, dz), color, material, shape, nil, castShadow)
	end

	-- 1. Socle et corps du four (seules pièces qui bloquent le joueur).
	Common.createSolid(
		model,
		"Plinth",
		Vector3.new(5.0, 0.36, 4.2),
		at(0, 0.18, 0),
		Common.COLOR_PLINTH,
		Enum.Material.Slate
	)
	local base = Common.createSolid(
		model,
		"Base",
		Vector3.new(4.6, 2.7, 3.8),
		at(0, 1.71, 0),
		Common.COLOR_OVEN,
		Enum.Material.Brick
	)

	-- 2. Bandeau, corniche, dôme et cheminée (décoratifs).
	decor("BaseBand", Vector3.new(4.74, 0.26, 3.94), 0, 0.9, 0, Common.COLOR_OVEN_DARK, Enum.Material.Brick)
	decor("Cornice", Vector3.new(4.95, 0.28, 4.15), 0, 3.2, 0, Common.COLOR_STONE_TRIM, Enum.Material.Marble)
	decor(
		"Dome",
		Vector3.new(4.4, 2.5, 3.6),
		0,
		4.35,
		0,
		Common.COLOR_OVEN_DARK,
		Enum.Material.Brick,
		Enum.PartType.Ball
	)
	decor("Chimney", Vector3.new(0.9, 2.1, 0.9), 1.25, 5.4, -1.05, Common.COLOR_OVEN, Enum.Material.Brick, nil, true)
	decor("ChimneyCap", Vector3.new(1.15, 0.2, 1.15), 1.25, 6.55, -1.05, Common.COLOR_STONE_TRIM, Enum.Material.Marble)

	-- 3. Bouche du four, feu et lueur chaude (le client fait vaciller la lumière).
	decor("Mouth", Vector3.new(2.4, 1.35, 0.22), 0, 1.78, 1.9, Common.COLOR_OPENING, Enum.Material.SmoothPlastic)
	local fire = decor("Fire", Vector3.new(1.55, 0.45, 0.14), 0, 1.48, 2.05, Common.COLOR_FIRE, Enum.Material.Neon)
	Common.addPointLight(fire, "FireLight", Common.COLOR_FIRE, 0.9, 9)
	fire:SetAttribute("BaseBrightness", 0.9)
	for _, tongue in
		{
			{ name = "FlameWest", x = -0.42, y = 1.66, size = 0.3 },
			{ name = "FlameCenter", x = 0.02, y = 1.7, size = 0.36 },
			{ name = "FlameEast", x = 0.44, y = 1.62, size = 0.28 },
		}
	do
		decor(
			tongue.name,
			Vector3.new(tongue.size, tongue.size, tongue.size * 0.6),
			tongue.x,
			tongue.y,
			2.08,
			Common.COLOR_FIRE,
			Enum.Material.Neon,
			Enum.PartType.Ball
		)
	end
	decor(
		"ArchJambWest",
		Vector3.new(0.32, 1.55, 0.26),
		-1.5,
		1.68,
		1.95,
		Common.COLOR_STONE_TRIM,
		Enum.Material.Marble
	)
	decor("ArchJambEast", Vector3.new(0.32, 1.55, 0.26), 1.5, 1.68, 1.95, Common.COLOR_STONE_TRIM, Enum.Material.Marble)
	decor("ArchLintel", Vector3.new(2.9, 0.34, 0.28), 0, 2.62, 1.95, Common.COLOR_STONE_TRIM, Enum.Material.Marble)

	-- 4. Dalle de foyer devant la bouche et réserve de bois (décoratives).
	decor("Hearth", Vector3.new(3.2, 0.14, 0.8), 0, 0.07, 2.35, Common.COLOR_STONE_TRIM, Enum.Material.Slate)
	decor("Firewood1", Vector3.new(0.9, 0.22, 0.26), 2.75, 0.11, 0.9, Common.COLOR_WOOD_MED, Enum.Material.Wood)
	decor("Firewood2", Vector3.new(0.9, 0.22, 0.26), 2.75, 0.33, 0.9, Common.COLOR_WOOD_MED, Enum.Material.Wood)
	decor("Firewood3", Vector3.new(0.8, 0.2, 0.24), 2.72, 0.54, 0.92, Common.COLOR_WOOD_DARK, Enum.Material.Wood)

	model.Parent = plot
	return { instance = model, anchors = { Oven = base } }
end

return Oven

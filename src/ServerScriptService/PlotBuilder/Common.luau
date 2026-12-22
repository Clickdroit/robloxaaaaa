--!strict
--[[
	PlotBuilder.Common (module serveur)
	Palette visuelle, mesures et petites fonctions de construction partagées
	par les modules du décor (four, décor, terrasse, assemblage).
	Ne décide de rien : aucun gameplay ici.

	Règle de performance : une pièce créée par createPart / createPartCF /
	createUprightCylinder est décorative par défaut (ancrée, sans collision, sans
	contact, ignorée des requêtes physiques et sans ombre). Seules les pièces
	nécessaires au gameplay (sol, murs, four, comptoir, mobilier) passent par
	createSolid / createSolidCF ou demandent canCollide = true.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local Common = {}

export type Upgrades = {
	oven: number,
	counter: number,
	display: number,
	terrace: number?, -- niveau de l'amélioration « Terrasse » (1 par défaut, facultatif)
	rebirths: number?, -- nombre de Rebirths (enseigne « Four de … · Prestige N »)
	signSkin: string?, -- skin d'enseigne débloqué par le Prestige : "goldSign", "neonSign" ou ""
}

export type PlotVisuals = {
	signLabel: TextLabel,
	prompt: ProximityPrompt, -- alias de cookPrompt (compatibilité)
	cookPrompt: ProximityPrompt,
	takePrompt: ProximityPrompt,
	cookAnchor: BasePart,
	takeAnchor: BasePart,
	statusLabel: TextLabel,
	pizzas: { Model },
}

------------------------------------------------------------------------------
-- Palette visuelle (thème pizzeria toscane / napolitaine)
------------------------------------------------------------------------------

local COLOR_FLOOR = Color3.fromRGB(232, 214, 186) -- pierre travertin claire
local COLOR_KITCHEN_FLOOR = Color3.fromRGB(210, 184, 152) -- pavé cuisine chaud
local COLOR_PATIO_WOOD = Color3.fromRGB(154, 108, 72) -- terrasse bois bistrot
local COLOR_WALKWAY = Color3.fromRGB(204, 186, 158) -- allée pavée centrale
local COLOR_ACCENT_BRICK = Color3.fromRGB(172, 86, 58) -- brique terre cuite

local COLOR_WALL_BRICK = Color3.fromRGB(182, 96, 66) -- soubassement briques
local COLOR_STUCCO = Color3.fromRGB(235, 206, 158) -- enduit toscan chaud
local COLOR_STUCCO_PANEL = Color3.fromRGB(246, 228, 198) -- panneau central clair
local COLOR_STONE_TRIM = Color3.fromRGB(240, 230, 210) -- pierre calcaire / corniches
local COLOR_ROOF_A = Color3.fromRGB(186, 78, 48) -- tuile terre cuite
local COLOR_ROOF_B = Color3.fromRGB(164, 66, 40) -- tuile ombre

local COLOR_WOOD_DARK = Color3.fromRGB(108, 68, 42) -- charpente / pergola
local COLOR_WOOD_MED = Color3.fromRGB(150, 96, 56) -- chaises / étagères / pelles
local COLOR_WOOD_LIGHT = Color3.fromRGB(196, 146, 98) -- planches à découper
local COLOR_SHUTTER = Color3.fromRGB(78, 108, 66) -- volets vert olive
local COLOR_IRON = Color3.fromRGB(52, 46, 44) -- fer forgé / pieds

local COLOR_OVEN = Color3.fromRGB(178, 88, 60) -- briques du four
local COLOR_OVEN_DARK = Color3.fromRGB(146, 70, 48) -- cheminée / collerette
local COLOR_PLINTH = Color3.fromRGB(92, 84, 78) -- socle pierre sombre
local COLOR_OPENING = Color3.fromRGB(36, 24, 20) -- intérieur sombre du four
local COLOR_FIRE = Color3.fromRGB(255, 150, 40) -- feu orange
local COLOR_TRIM_GOLD = Color3.fromRGB(255, 202, 72) -- liseré doré (palier 2+)
local COLOR_BRONZE = Color3.fromRGB(206, 134, 68) -- médaillon palier 3

local COLOR_SIGN = Color3.fromRGB(44, 28, 22) -- fond de l'enseigne
local COLOR_SIGN_TEXT = Color3.fromRGB(255, 240, 210) -- texte de l'enseigne
local COLOR_STAND = Color3.fromRGB(160, 112, 68) -- planches du présentoir
local COLOR_PIZZA = Color3.fromRGB(240, 150, 50) -- pâte cuite orange
local COLOR_PEPPERONI = Color3.fromRGB(190, 40, 30) -- pepperonis rouges
local COLOR_WARM_LAMP = Color3.fromRGB(255, 226, 152) -- verre lanternes

local COLOR_ITALY_GREEN = Color3.fromRGB(56, 142, 60)
local COLOR_ITALY_WHITE = Color3.fromRGB(246, 242, 232)
local COLOR_ITALY_RED = Color3.fromRGB(200, 52, 44)

local COLOR_FOLIAGE_A = Color3.fromRGB(68, 128, 56)
local COLOR_FOLIAGE_B = Color3.fromRGB(86, 146, 68)
local COLOR_LEMON = Color3.fromRGB(245, 214, 64)
local COLOR_FLOWER_RED = Color3.fromRGB(218, 72, 66)
local COLOR_FLOWER_WHITE = Color3.fromRGB(250, 244, 230)

-- Couleurs d'ambiance (néon, terre cuite, tissus, olives).
local COLOR_NEON_WARM = Color3.fromRGB(255, 196, 120) -- ampoules de guirlande
local COLOR_NEON_RED = Color3.fromRGB(255, 96, 80) -- néon « OUVERT »
local COLOR_NEON_GREEN = Color3.fromRGB(110, 255, 170) -- néon « CAISSE »
local COLOR_NEON_CYAN = Color3.fromRGB(120, 226, 255) -- néon d'enseigne prestige
local COLOR_TERRACOTTA = Color3.fromRGB(198, 118, 84) -- pots de fleurs
local COLOR_CREAM = Color3.fromRGB(248, 238, 218) -- nappes, napperons
local COLOR_OLIVE = Color3.fromRGB(104, 122, 60) -- feuillage d'olivier
local COLOR_SOIL = Color3.fromRGB(72, 52, 38) -- terre des pots

------------------------------------------------------------------------------
-- Mesures principales (en studs)
------------------------------------------------------------------------------

local PLOT_SIZE: number = Config.PLOT_SIZE -- 32 studs
local FLOOR_HEIGHT = 0.4 -- épaisseur du socle de la parcelle
local PLOT_TOP = FLOOR_HEIGHT -- dessus du sol de la parcelle (y monde = 0,4)
local LOW_WALL_HEIGHT = 1.4 -- murets bas (laisse de la place aux guirlandes étape 10)
local OVEN_Z = -6 -- centre du four vers le fond de la parcelle
local SPAWN_Z = 9 -- point d'apparition du joueur devant le four

local STAND_CENTER_X = 8.5
local STAND_CENTER_Z = -5
local STAND_WIDTH = 9
local STAND_DEPTH = 6
local STAND_TOP = 2.2
local STAND_THICKNESS = 0.4
local PIZZA_COUNT = Config.getMaxReady(Config.DISPLAY_MAX_LEVEL)
local PIZZA_RADIUS = 1.1
local PIZZA_THICKNESS = 0.4

------------------------------------------------------------------------------
-- Petites fonctions de construction
------------------------------------------------------------------------------

-- Crée un bloc ancré via un CFrame complet.
-- Par défaut, la pièce est purement décorative : CanCollide = false, CanTouch = false,
-- CanQuery = false et CastShadow = false (pas de coût de collision, de requête ni d'ombre).
-- Mettre canCollide = true pour une pièce qui bloque le joueur ; castShadow permet de
-- garder une ombre sur un décor visible (arche, poteau) sans activer la collision.
local function createPartCF(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?,
	canCollide: boolean?,
	castShadow: boolean?
): Part
	local part = Instance.new("Part")
	local collide = canCollide == true
	part.Name = name
	part.Anchored = true
	part.CanCollide = collide
	part.CanTouch = false
	part.CanQuery = collide
	part.CastShadow = if castShadow == nil then collide else castShadow
	part.Massless = not collide
	part.Size = size
	part.CFrame = cf
	part.Color = color
	part.Material = material
	part.Shape = shape or Enum.PartType.Block
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- Crée une pièce simple positionnée par son centre (décorative par défaut).
local function createPart(
	parent: Instance,
	name: string,
	size: Vector3,
	position: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?,
	canCollide: boolean?,
	castShadow: boolean?
): Part
	return createPartCF(parent, name, size, CFrame.new(position), color, material, shape, canCollide, castShadow)
end

-- Crée un bloc solide qui bloque le joueur (CanCollide et CanQuery actifs, sans contact).
-- À réserver aux éléments nécessaires au gameplay : sol, murs, four, comptoir, mobilier.
local function createSolidCF(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?,
	castShadow: boolean?
): Part
	return createPartCF(parent, name, size, cf, color, material, shape, true, castShadow)
end

-- Crée un bloc solide positionné par son centre.
local function createSolid(
	parent: Instance,
	name: string,
	size: Vector3,
	position: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?,
	castShadow: boolean?
): Part
	return createSolidCF(parent, name, size, CFrame.new(position), color, material, shape, castShadow)
end

-- Crée un cylindre vertical (hauteur sur l'axe Y, diamètre sur X et Z).
-- Décoratif par défaut ; passer canCollide = true pour un pied de table par exemple.
local function createUprightCylinder(
	parent: Instance,
	name: string,
	diameter: number,
	height: number,
	position: Vector3,
	color: Color3,
	material: Enum.Material,
	canCollide: boolean?,
	castShadow: boolean?
): Part
	return createPartCF(
		parent,
		name,
		Vector3.new(height, diameter, diameter),
		CFrame.new(position) * CFrame.Angles(0, 0, math.pi / 2),
		color,
		material,
		Enum.PartType.Cylinder,
		canCollide,
		castShadow
	)
end

-- Crée un MeshPart décoratif (préparation World.model.json et futurs décors) :
-- sans collision, sans contact, sans requête, sans ombre, fidélité de collision « Box ».
local function createDecorMeshPart(
	parent: Instance,
	name: string,
	meshId: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material?,
	castShadow: boolean?
): MeshPart
	local mesh = Instance.new("MeshPart")
	mesh.Name = name
	mesh.MeshId = meshId
	mesh.Anchored = true
	mesh.CanCollide = false
	mesh.CanTouch = false
	mesh.CanQuery = false
	mesh.Massless = true
	mesh.CastShadow = castShadow == true
	mesh.CollisionFidelity = Enum.CollisionFidelity.Box
	mesh.Size = size
	mesh.CFrame = cf
	mesh.Color = color
	mesh.Material = material or Enum.Material.SmoothPlastic
	mesh.Parent = parent
	return mesh
end

-- Crée une source lumineuse chaude discrète (sans ombres dynamiques pour la performance).
local function addPointLight(
	parent: Instance,
	name: string,
	color: Color3,
	brightness: number,
	range: number
): PointLight
	local light = Instance.new("PointLight")
	light.Name = name
	light.Color = color
	light.Brightness = brightness
	light.Range = range
	light.Shadows = false
	light.Parent = parent
	return light
end

-- Crée un projecteur doux orienté vers le bas (sous une poutre de pergola par exemple).
local function addSpotLight(
	parent: Instance,
	name: string,
	color: Color3,
	brightness: number,
	range: number,
	angle: number
): SpotLight
	local light = Instance.new("SpotLight")
	light.Name = name
	light.Color = color
	light.Brightness = brightness
	light.Range = range
	light.Angle = angle
	light.Face = Enum.NormalId.Bottom
	light.Shadows = false
	light.Parent = parent
	return light
end

-- Guirlande lumineuse : câble sombre en segments + ampoules néon, avec une lumière douce optionnelle.
local function createStringLights(
	parent: Instance,
	name: string,
	pointA: Vector3,
	pointB: Vector3,
	bulbCount: number,
	sag: number,
	bulbColor: Color3,
	withLight: boolean?
): Model
	local model = Instance.new("Model")
	model.Name = name
	local count = math.max(1, math.floor(bulbCount))
	local function pointAt(t: number): Vector3
		local p = pointA:Lerp(pointB, t)
		return p - Vector3.new(0, sag * 4 * t * (1 - t), 0)
	end
	for i = 0, count - 1 do
		local p1 = pointAt(i / count)
		local p2 = pointAt((i + 1) / count)
		local mid = (p1 + p2) / 2
		local length = math.max(0.05, (p2 - p1).Magnitude)
		createPartCF(
			model,
			"Wire" .. i,
			Vector3.new(0.05, 0.05, length),
			CFrame.lookAt(mid, p2),
			COLOR_IRON,
			Enum.Material.SmoothPlastic
		)
	end
	for i = 1, count do
		local t = (i - 0.5) / count
		local bulb = createPart(
			model,
			"Bulb" .. i,
			Vector3.new(0.22, 0.28, 0.22),
			pointAt(t) - Vector3.new(0, 0.16, 0),
			bulbColor,
			Enum.Material.Neon,
			Enum.PartType.Ball
		)
		if withLight == true and i == math.ceil(count / 2) then
			addPointLight(bulb, "StringLight", bulbColor, 0.7, 8)
		end
	end
	model.Parent = parent
	return model
end

-- Plante en pot : pot terre cuite, terre, tronc et feuillage (citronnier ou olivier).
local function createPottedPlant(
	parent: Instance,
	name: string,
	basePos: Vector3,
	scale: number?,
	withFruit: boolean?
): Model
	local s = scale or 1
	local model = Instance.new("Model")
	model.Name = name
	createUprightCylinder(
		model,
		"Pot",
		1.0 * s,
		0.85 * s,
		basePos + Vector3.new(0, 0.425 * s, 0),
		COLOR_TERRACOTTA,
		Enum.Material.Brick
	)
	createUprightCylinder(
		model,
		"PotRim",
		1.14 * s,
		0.16 * s,
		basePos + Vector3.new(0, 0.87 * s, 0),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick
	)
	createUprightCylinder(
		model,
		"Soil",
		0.88 * s,
		0.08 * s,
		basePos + Vector3.new(0, 0.93 * s, 0),
		COLOR_SOIL,
		Enum.Material.Ground
	)
	createUprightCylinder(
		model,
		"Stem",
		0.16 * s,
		1.1 * s,
		basePos + Vector3.new(0, 1.45 * s, 0),
		COLOR_WOOD_DARK,
		Enum.Material.Wood
	)
	local foliage: { { offset: Vector3, size: number } } = {
		{ offset = Vector3.new(0, 2.05, 0), size = 1.25 },
		{ offset = Vector3.new(0.38, 1.75, 0.18), size = 0.9 },
		{ offset = Vector3.new(-0.34, 1.78, -0.2), size = 0.86 },
		{ offset = Vector3.new(0.05, 1.68, 0.4), size = 0.78 },
	}
	for i, leaf in foliage do
		createPart(
			model,
			"Leaves" .. i,
			Vector3.new(leaf.size, leaf.size * 0.9, leaf.size) * s,
			basePos + leaf.offset * s,
			if i % 2 == 0 then COLOR_FOLIAGE_A else COLOR_OLIVE,
			Enum.Material.Grass,
			Enum.PartType.Ball
		)
	end
	if withFruit == true then
		local fruits = {
			Vector3.new(0.42, 2.0, 0.35),
			Vector3.new(-0.4, 1.86, 0.32),
			Vector3.new(0.12, 2.45, 0.22),
		}
		for i, fruitPos in fruits do
			createPart(
				model,
				"Fruit" .. i,
				Vector3.new(0.24, 0.24, 0.24) * s,
				basePos + fruitPos * s,
				COLOR_LEMON,
				Enum.Material.SmoothPlastic,
				Enum.PartType.Ball
			)
		end
	end
	model.Parent = parent
	return model
end

-- Ajoute un texte SurfaceGui net sur une face donnée d'un bloc.
local function addSurfaceText(
	parent: Part,
	face: Enum.NormalId,
	text: string,
	bgColor: Color3,
	textColor: Color3,
	font: Enum.Font,
	bgTransparency: number?
)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Surface_" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.2
	gui.Parent = parent

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = bgColor
	label.BackgroundTransparency = bgTransparency or 0
	label.BorderSizePixel = 0
	label.Text = text
	label.TextColor3 = textColor
	label.Font = font
	label.TextScaled = true
	label.TextWrapped = true
	label.Parent = gui

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.1, 0)
	pad.PaddingBottom = UDim.new(0.1, 0)
	pad.PaddingLeft = UDim.new(0.08, 0)
	pad.PaddingRight = UDim.new(0.08, 0)
	pad.Parent = label
end

-- Construit une applique lanterne murale orientée selon offsetDir.
local function createWallLantern(
	parent: Instance,
	name: string,
	pos: Vector3,
	outDir: Vector3,
	range: number,
	brightness: number
)
	local model = Instance.new("Model")
	model.Name = name
	createPart(model, "BracketPlate", Vector3.new(0.35, 0.7, 0.35), pos, COLOR_IRON, Enum.Material.Metal)
	createPart(
		model,
		"BracketArm",
		Vector3.new(math.abs(outDir.X) * 0.55 + 0.14, 0.14, math.abs(outDir.Z) * 0.55 + 0.14),
		pos + outDir * 0.32 + Vector3.new(0, 0.18, 0),
		COLOR_IRON,
		Enum.Material.Metal
	)
	local glassPos = pos + outDir * 0.52 + Vector3.new(0, -0.22, 0)
	local glass = createPart(
		model,
		"Globe",
		Vector3.new(0.55, 0.7, 0.55),
		glassPos,
		COLOR_WARM_LAMP,
		Enum.Material.Neon
	)
	createPart(
		model,
		"Cap",
		Vector3.new(0.75, 0.16, 0.75),
		glassPos + Vector3.new(0, 0.42, 0),
		COLOR_IRON,
		Enum.Material.Metal
	)
	createPart(
		model,
		"Bottom",
		Vector3.new(0.5, 0.12, 0.5),
		glassPos + Vector3.new(0, -0.4, 0),
		COLOR_IRON,
		Enum.Material.Metal
	)
	addPointLight(glass, "LampLight", Color3.fromRGB(255, 212, 132), brightness, range)
	model.Parent = parent
end

Common.COLOR_FLOOR = COLOR_FLOOR
Common.COLOR_KITCHEN_FLOOR = COLOR_KITCHEN_FLOOR
Common.COLOR_PATIO_WOOD = COLOR_PATIO_WOOD
Common.COLOR_WALKWAY = COLOR_WALKWAY
Common.COLOR_ACCENT_BRICK = COLOR_ACCENT_BRICK
Common.COLOR_WALL_BRICK = COLOR_WALL_BRICK
Common.COLOR_STUCCO = COLOR_STUCCO
Common.COLOR_STUCCO_PANEL = COLOR_STUCCO_PANEL
Common.COLOR_STONE_TRIM = COLOR_STONE_TRIM
Common.COLOR_ROOF_A = COLOR_ROOF_A
Common.COLOR_ROOF_B = COLOR_ROOF_B
Common.COLOR_WOOD_DARK = COLOR_WOOD_DARK
Common.COLOR_WOOD_MED = COLOR_WOOD_MED
Common.COLOR_WOOD_LIGHT = COLOR_WOOD_LIGHT
Common.COLOR_SHUTTER = COLOR_SHUTTER
Common.COLOR_IRON = COLOR_IRON
Common.COLOR_OVEN = COLOR_OVEN
Common.COLOR_OVEN_DARK = COLOR_OVEN_DARK
Common.COLOR_PLINTH = COLOR_PLINTH
Common.COLOR_OPENING = COLOR_OPENING
Common.COLOR_FIRE = COLOR_FIRE
Common.COLOR_TRIM_GOLD = COLOR_TRIM_GOLD
Common.COLOR_BRONZE = COLOR_BRONZE
Common.COLOR_SIGN = COLOR_SIGN
Common.COLOR_SIGN_TEXT = COLOR_SIGN_TEXT
Common.COLOR_STAND = COLOR_STAND
Common.COLOR_PIZZA = COLOR_PIZZA
Common.COLOR_PEPPERONI = COLOR_PEPPERONI
Common.COLOR_WARM_LAMP = COLOR_WARM_LAMP
Common.COLOR_ITALY_GREEN = COLOR_ITALY_GREEN
Common.COLOR_ITALY_WHITE = COLOR_ITALY_WHITE
Common.COLOR_ITALY_RED = COLOR_ITALY_RED
Common.COLOR_FOLIAGE_A = COLOR_FOLIAGE_A
Common.COLOR_FOLIAGE_B = COLOR_FOLIAGE_B
Common.COLOR_LEMON = COLOR_LEMON
Common.COLOR_FLOWER_RED = COLOR_FLOWER_RED
Common.COLOR_FLOWER_WHITE = COLOR_FLOWER_WHITE
Common.COLOR_NEON_WARM = COLOR_NEON_WARM
Common.COLOR_NEON_RED = COLOR_NEON_RED
Common.COLOR_NEON_GREEN = COLOR_NEON_GREEN
Common.COLOR_NEON_CYAN = COLOR_NEON_CYAN
Common.COLOR_TERRACOTTA = COLOR_TERRACOTTA
Common.COLOR_CREAM = COLOR_CREAM
Common.COLOR_OLIVE = COLOR_OLIVE
Common.COLOR_SOIL = COLOR_SOIL
Common.PLOT_SIZE = PLOT_SIZE
Common.FLOOR_HEIGHT = FLOOR_HEIGHT
Common.PLOT_TOP = PLOT_TOP
Common.LOW_WALL_HEIGHT = LOW_WALL_HEIGHT
Common.OVEN_Z = OVEN_Z
Common.SPAWN_Z = SPAWN_Z
Common.STAND_CENTER_X = STAND_CENTER_X
Common.STAND_CENTER_Z = STAND_CENTER_Z
Common.STAND_WIDTH = STAND_WIDTH
Common.STAND_DEPTH = STAND_DEPTH
Common.STAND_TOP = STAND_TOP
Common.STAND_THICKNESS = STAND_THICKNESS
Common.PIZZA_COUNT = PIZZA_COUNT
Common.PIZZA_RADIUS = PIZZA_RADIUS
Common.PIZZA_THICKNESS = PIZZA_THICKNESS
Common.createPartCF = createPartCF
Common.createPart = createPart
Common.createSolidCF = createSolidCF
Common.createSolid = createSolid
Common.createUprightCylinder = createUprightCylinder
Common.createDecorMeshPart = createDecorMeshPart
Common.addPointLight = addPointLight
Common.addSpotLight = addSpotLight
Common.addSurfaceText = addSurfaceText
Common.createWallLantern = createWallLantern
Common.createStringLights = createStringLights
Common.createPottedPlant = createPottedPlant

return Common

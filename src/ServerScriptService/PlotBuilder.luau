--!strict
--[[
	PlotBuilder (module serveur)
	Construit l'architecture complète d'une parcelle pizzeria italienne :
	- terrasse dallée, cuisine couverte avec façade toscane et toit en tuiles
	- pergolas latérales en bois avec vignes et guirlandes suspendues
	- grand four à pizza napolitain (4 paliers visuels pour l'étape 4)
	- comptoir de préparation en marbre, espace repas bistrot et arche d'entrée
	Il ne décide de rien : l'argent et les achats sont gérés par TycoonServer.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local PlotBuilder = {}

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

export type PlotVisuals = {
	signLabel: TextLabel,
	prompt: ProximityPrompt,
	pizzas: { Model },
}

------------------------------------------------------------------------------
-- Petites fonctions de construction
------------------------------------------------------------------------------

-- Crée un bloc ancré via un CFrame complet.
local function createPartCF(
	parent: Instance,
	name: string,
	size: Vector3,
	cf: CFrame,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?,
	canCollide: boolean?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = if canCollide == nil then true else canCollide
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

-- Crée une pièce simple positionnée par son centre.
local function createPart(
	parent: Instance,
	name: string,
	size: Vector3,
	position: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?,
	canCollide: boolean?
): Part
	return createPartCF(parent, name, size, CFrame.new(position), color, material, shape, canCollide)
end

-- Crée un cylindre vertical (hauteur sur l'axe Y, diamètre sur X et Z).
local function createUprightCylinder(
	parent: Instance,
	name: string,
	diameter: number,
	height: number,
	position: Vector3,
	color: Color3,
	material: Enum.Material,
	canCollide: boolean?
): Part
	return createPartCF(
		parent,
		name,
		Vector3.new(height, diameter, diameter),
		CFrame.new(position) * CFrame.Angles(0, 0, math.pi / 2),
		color,
		material,
		Enum.PartType.Cylinder,
		canCollide
	)
end

-- Crée une source lumineuse chaude discrète.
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
	light.Parent = parent
	return light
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
	createPart(model, "BracketPlate", Vector3.new(0.35, 0.7, 0.35), pos, COLOR_IRON, Enum.Material.Metal, nil, false)
	createPart(
		model,
		"BracketArm",
		Vector3.new(math.abs(outDir.X) * 0.55 + 0.14, 0.14, math.abs(outDir.Z) * 0.55 + 0.14),
		pos + outDir * 0.32 + Vector3.new(0, 0.18, 0),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	local glassPos = pos + outDir * 0.52 + Vector3.new(0, -0.22, 0)
	local glass = createPart(
		model,
		"Globe",
		Vector3.new(0.55, 0.7, 0.55),
		glassPos,
		COLOR_WARM_LAMP,
		Enum.Material.Neon,
		nil,
		false
	)
	createPart(
		model,
		"Cap",
		Vector3.new(0.75, 0.16, 0.75),
		glassPos + Vector3.new(0, 0.42, 0),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	createPart(
		model,
		"Bottom",
		Vector3.new(0.5, 0.12, 0.5),
		glassPos + Vector3.new(0, -0.4, 0),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	addPointLight(glass, "LampLight", Color3.fromRGB(255, 212, 132), brightness, range)
	model.Parent = parent
end

-- Texte de l'enseigne au-dessus du four (à la création et à chaque amélioration).
type Upgrades = {
	oven: number,
	counter: number,
	display: number,
}

function PlotBuilder.makeSignText(ownerName: string, upgrades: Upgrades): string
	return string.format(
		"Four de %s\nFour niv. %d · Pizza %d €\nComptoir niv. %d · 1 pizza / %s",
		ownerName,
		upgrades.oven,
		Config.getPizzaValue(upgrades.oven),
		upgrades.counter,
		Config.formatInterval(Config.getPizzaIntervalTenths(upgrades.counter))
	)
end

function PlotBuilder.setPizzaVisible(pizza: Model, visible: boolean)
	local transparency = if visible then 0 else 1
	for _, item in pizza:GetDescendants() do
		if item:IsA("BasePart") then
			item.Transparency = transparency
		end
	end
end

local function createPizza(parent: Instance, name: string, position: Vector3): Model
	local pizza = Instance.new("Model")
	pizza.Name = name
	local base = createPart(
		pizza,
		"Base",
		Vector3.new(PIZZA_THICKNESS, PIZZA_RADIUS * 2, PIZZA_RADIUS * 2),
		position,
		COLOR_PIZZA,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder,
		false
	)
	base.CFrame = CFrame.new(position) * CFrame.fromEulerAnglesXYZ(0, 0, math.rad(90))

	for index, offset in
		{
			Vector3.new(0.5, 0.2, -0.4),
			Vector3.new(-0.4, 0.2, 0.5),
			Vector3.new(-0.2, 0.2, -0.5),
		}
	do
		createPart(
			pizza,
			"Pepperoni" .. index,
			Vector3.new(0.35, 0.35, 0.35),
			position + offset,
			COLOR_PEPPERONI,
			Enum.Material.SmoothPlastic,
			Enum.PartType.Ball,
			false
		)
	end

	PlotBuilder.setPizzaVisible(pizza, false)
	pizza.Parent = parent
	return pizza
end

local function createDisplay(oven: Model, center: Vector3): { Model }
	local plankPosition = Vector3.new(center.X + STAND_CENTER_X, PLOT_TOP + STAND_TOP, center.Z + STAND_CENTER_Z)
	local plank = createPart(
		oven,
		"DisplayStand",
		Vector3.new(STAND_WIDTH, STAND_THICKNESS, STAND_DEPTH),
		plankPosition,
		COLOR_STAND,
		Enum.Material.Wood,
		nil,
		false
	)

	local legHeight = STAND_TOP - STAND_THICKNESS
	local legNumber = 0
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			legNumber += 1
			createPart(
				oven,
				"DisplayLeg" .. legNumber,
				Vector3.new(0.5, legHeight, 0.5),
				Vector3.new(
					plankPosition.X + sx * (STAND_WIDTH / 2 - 0.5),
					PLOT_TOP + legHeight / 2,
					plankPosition.Z + sz * (STAND_DEPTH / 2 - 0.5)
				),
				COLOR_STAND,
				Enum.Material.Wood,
				nil,
				false
			)
		end
	end

	local pizzas: { Model } = {}
	local topY = PLOT_TOP + STAND_TOP + STAND_THICKNESS / 2 + PIZZA_THICKNESS / 2
	-- Plusieurs rangées de 4 pizzas au maximum pour que les 7 pizzas tiennent sur le présentoir.
	local perRow = 4
	local rowCount = math.ceil(PIZZA_COUNT / perRow)
	for index = 1, PIZZA_COUNT do
		local rowIndex = math.floor((index - 1) / perRow)
		local col = (index - 1) % perRow
		local pizzasInRow = math.min(perRow, PIZZA_COUNT - rowIndex * perRow)
		local x = plankPosition.X + (col - (pizzasInRow - 1) / 2) * (PIZZA_RADIUS * 2)
		local z = plankPosition.Z + (rowIndex - (rowCount - 1) / 2) * (PIZZA_RADIUS * 2)
		table.insert(pizzas, createPizza(oven, "Pizza" .. index, Vector3.new(x, topY, z)))
	end
	return pizzas
end

------------------------------------------------------------------------------
-- Construction du four à pizza (et paliers visuels de l'étape 4)
------------------------------------------------------------------------------

type OvenTierSpec = {
	baseSize: Vector3,
	domeSize: Vector3,
	fireSize: Vector3,
	fireColor: Color3,
	embersRate: number,
	smokeRate: number,
	lightBrightness: number,
	lightRange: number,
	showTrim: boolean,
	showBand: boolean,
	crestColor: Color3?,
	crestNeon: boolean,
	signOffsetY: number,
}

local OVEN_TIERS: { [number]: OvenTierSpec } = {
	[1] = {
		baseSize = Vector3.new(8.0, 4.6, 7.0),
		domeSize = Vector3.new(7.4, 4.2, 7.4),
		fireSize = Vector3.new(2.4, 0.6, 0.2),
		fireColor = Color3.fromRGB(255, 152, 42),
		embersRate = 0,
		smokeRate = 3,
		lightBrightness = 0.8,
		lightRange = 8,
		showTrim = false,
		showBand = false,
		crestColor = nil,
		crestNeon = false,
		signOffsetY = 6.6,
	},
	[2] = {
		baseSize = Vector3.new(8.8, 4.8, 7.6),
		domeSize = Vector3.new(8.2, 4.6, 8.2),
		fireSize = Vector3.new(2.8, 0.7, 0.24),
		fireColor = Color3.fromRGB(255, 132, 32),
		embersRate = 6,
		smokeRate = 5,
		lightBrightness = 1.2,
		lightRange = 10,
		showTrim = true,
		showBand = false,
		crestColor = nil,
		crestNeon = false,
		signOffsetY = 7.2,
	},
	[3] = {
		baseSize = Vector3.new(9.6, 5.0, 8.2),
		domeSize = Vector3.new(9.0, 5.0, 9.0),
		fireSize = Vector3.new(3.2, 0.8, 0.28),
		fireColor = Color3.fromRGB(255, 112, 22),
		embersRate = 12,
		smokeRate = 7,
		lightBrightness = 1.6,
		lightRange = 12,
		showTrim = true,
		showBand = true,
		crestColor = COLOR_BRONZE,
		crestNeon = false,
		signOffsetY = 7.8,
	},
	[4] = {
		baseSize = Vector3.new(10.4, 5.2, 8.8),
		domeSize = Vector3.new(9.8, 5.4, 9.8),
		fireSize = Vector3.new(3.6, 0.9, 0.32),
		fireColor = Color3.fromRGB(255, 95, 16),
		embersRate = 20,
		smokeRate = 10,
		lightBrightness = 2.0,
		lightRange = 14,
		showTrim = true,
		showBand = true,
		crestColor = COLOR_TRIM_GOLD,
		crestNeon = true,
		signOffsetY = 8.4,
	},
}

local function getOvenTier(ovenLevel: number): number
	if ovenLevel >= 10 then
		return 4
	elseif ovenLevel >= 6 then
		return 3
	elseif ovenLevel >= 3 then
		return 2
	end
	return 1
end

-- Met à jour la géométrie et les effets du four selon son niveau (idempotent).
function PlotBuilder.updateOvenLook(plotModel: Model, center: Vector3, ovenLevel: number)
	local oven = plotModel:FindFirstChild("Oven")
	if not oven then
		return
	end

	local tierIndex = getOvenTier(ovenLevel)
	local tier = OVEN_TIERS[tierIndex]
	local origin = Vector3.new(center.X, PLOT_TOP, center.Z + OVEN_Z)
	local bx = tier.baseSize.X
	local by = tier.baseSize.Y
	local bz = tier.baseSize.Z
	local domeCenterY = by + 0.6
	local frontZ = bz / 2 + 0.1

	-- Corps principal du four.
	local base = oven:FindFirstChild("Base") :: Part?
	if base then
		base.Size = tier.baseSize
		base.Position = origin + Vector3.new(0, by / 2, 0)
	end

	-- Socle en pierre sombre.
	local plinth = oven:FindFirstChild("Plinth") :: Part?
	if plinth then
		plinth.Size = Vector3.new(bx + 0.5, 0.45, bz + 0.5)
		plinth.Position = origin + Vector3.new(0, 0.225, 0)
	end

	-- Dôme en briques.
	local dome = oven:FindFirstChild("Dome") :: Part?
	if dome then
		dome.Size = tier.domeSize
		dome.Position = origin + Vector3.new(0, domeCenterY, 0)
		local sign = dome:FindFirstChild("Sign") :: BillboardGui?
		if sign then
			sign.StudsOffset = Vector3.new(0, tier.signOffsetY, 0)
		end
	end

	-- Bandeau décoratif à la base du dôme (palier 3+).
	local domeBand = oven:FindFirstChild("DomeBand") :: Part?
	if domeBand then
		domeBand.Size = Vector3.new(0.32, tier.domeSize.X * 0.96, tier.domeSize.Z * 0.96)
		domeBand.CFrame = CFrame.new(origin + Vector3.new(0, by + 0.16, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		domeBand.Transparency = if tier.showBand then 0 else 1
	end

	-- Cheminée, collerette et chapeau pare-pluie.
	local chimneyX = bx * 0.2
	local chimneyZ = -bz * 0.17
	local chimneyCenterY = domeCenterY + tier.domeSize.Y * 0.55
	local chimney = oven:FindFirstChild("Chimney") :: Part?
	if chimney then
		chimney.Position = origin + Vector3.new(chimneyX, chimneyCenterY, chimneyZ)
	end

	local flue = oven:FindFirstChild("ChimneyFlue") :: Part?
	if flue then
		flue.Position = origin + Vector3.new(chimneyX, chimneyCenterY - 1.05, chimneyZ)
	end

	local capY = chimneyCenterY + 1.5 + 0.45
	local chimneyCap = oven:FindFirstChild("ChimneyCap") :: Part?
	if chimneyCap then
		chimneyCap.Position = origin + Vector3.new(chimneyX, capY, chimneyZ)
		local smoke = chimneyCap:FindFirstChild("ChimneySmoke") :: ParticleEmitter?
		if smoke then
			smoke.Rate = tier.smokeRate
		end
	end

	local strutOffsets = {
		Vector3.new(-0.52, -0.22, -0.52),
		Vector3.new(0.52, -0.22, -0.52),
		Vector3.new(-0.52, -0.22, 0.52),
		Vector3.new(0.52, -0.22, 0.52),
	}
	for i, sOff in strutOffsets do
		local strut = oven:FindFirstChild("ChimneyStrut" .. i) :: Part?
		if strut then
			strut.Position = origin + Vector3.new(chimneyX + sOff.X, capY + sOff.Y, chimneyZ + sOff.Z)
		end
	end

	-- Ouverture du four et braises.
	local opening = oven:FindFirstChild("Opening") :: Part?
	if opening then
		opening.Position = origin + Vector3.new(0, 1.9, frontZ)
		local embers = opening:FindFirstChild("Embers") :: ParticleEmitter?
		if embers then
			embers.Rate = tier.embersRate
			embers.Enabled = tier.embersRate > 0
		end
	end

	-- Tablette de cuisson en pierre sous la gueule du four.
	local ledge = oven:FindFirstChild("HearthLedge") :: Part?
	if ledge then
		ledge.Size = Vector3.new(4.8 + (tierIndex - 1) * 0.4, 0.32, 1.1)
		ledge.Position = origin + Vector3.new(0, 0.62, bz / 2 + 0.45)
	end

	-- Encadrement en pierre de la bouche du four.
	local archLeft = oven:FindFirstChild("ArchLeft") :: Part?
	local archRight = oven:FindFirstChild("ArchRight") :: Part?
	local archTop = oven:FindFirstChild("ArchTop") :: Part?
	local keystone = oven:FindFirstChild("Keystone") :: Part?
	local archZ = bz / 2 + 0.16
	if archLeft then
		archLeft.Position = origin + Vector3.new(-1.95, 1.95, archZ)
	end
	if archRight then
		archRight.Position = origin + Vector3.new(1.95, 1.95, archZ)
	end
	if archTop then
		archTop.Position = origin + Vector3.new(0, 3.32, archZ)
	end
	if keystone then
		keystone.Position = origin + Vector3.new(0, 3.45, archZ + 0.08)
	end

	-- Médaillon de palier au-dessus de la clé de voûte (paliers 3 et 4).
	local crest = oven:FindFirstChild("TierCrest") :: Part?
	if crest then
		crest.CFrame = CFrame.new(origin + Vector3.new(0, 4.02, archZ + 0.12)) * CFrame.Angles(0, math.pi / 2, 0)
		if tier.crestColor then
			crest.Transparency = 0
			crest.Color = tier.crestColor
			crest.Material = if tier.crestNeon then Enum.Material.Neon else Enum.Material.Metal
		else
			crest.Transparency = 1
		end
	end

	-- Feu, bûches et lumière.
	local fire = oven:FindFirstChild("Fire") :: Part?
	if fire then
		fire.Size = tier.fireSize
		fire.Color = tier.fireColor
		fire.Position = origin + Vector3.new(0, 1.05, frontZ + 0.18)
		local fireLight = fire:FindFirstChild("FireLight") :: PointLight?
		if fireLight then
			fireLight.Brightness = tier.lightBrightness
			fireLight.Range = tier.lightRange
		end
	end

	local log1 = oven:FindFirstChild("FireLog1") :: Part?
	local log2 = oven:FindFirstChild("FireLog2") :: Part?
	if log1 then
		log1.CFrame = CFrame.new(origin + Vector3.new(-0.3, 0.9, frontZ + 0.12))
			* CFrame.Angles(0, math.rad(18), math.pi / 2)
	end
	if log2 then
		log2.CFrame = CFrame.new(origin + Vector3.new(0.3, 0.9, frontZ + 0.12))
			* CFrame.Angles(0, math.rad(-18), math.pi / 2)
	end

	-- Liseré doré sur les 4 faces (palier 2+).
	local trimY = by - 0.15
	local trimTransparency = if tier.showTrim then 0 else 1
	local trimFront = oven:FindFirstChild("Trim") :: Part?
	local trimBack = oven:FindFirstChild("TrimBack") :: Part?
	local trimLeft = oven:FindFirstChild("TrimLeft") :: Part?
	local trimRight = oven:FindFirstChild("TrimRight") :: Part?
	if trimFront then
		trimFront.Size = Vector3.new(bx + 0.2, 0.24, 0.2)
		trimFront.Position = origin + Vector3.new(0, trimY, bz / 2 + 0.08)
		trimFront.Transparency = trimTransparency
	end
	if trimBack then
		trimBack.Size = Vector3.new(bx + 0.2, 0.24, 0.2)
		trimBack.Position = origin + Vector3.new(0, trimY, -bz / 2 - 0.08)
		trimBack.Transparency = trimTransparency
	end
	if trimLeft then
		trimLeft.Size = Vector3.new(0.2, 0.24, bz + 0.2)
		trimLeft.Position = origin + Vector3.new(-bx / 2 - 0.08, trimY, 0)
		trimLeft.Transparency = trimTransparency
	end
	if trimRight then
		trimRight.Size = Vector3.new(0.2, 0.24, bz + 0.2)
		trimRight.Position = origin + Vector3.new(bx / 2 + 0.08, trimY, 0)
		trimRight.Transparency = trimTransparency
	end

	-- Pelle à pizza appuyée sur le flanc gauche du four.
	local peelHandle = oven:FindFirstChild("PeelHandle") :: Part?
	local peelPaddle = oven:FindFirstChild("PeelPaddle") :: Part?
	local peelX = -bx / 2 - 0.28
	if peelHandle then
		peelHandle.CFrame = CFrame.new(origin + Vector3.new(peelX, 2.35, 1.3))
			* CFrame.Angles(math.rad(-8), 0, math.rad(-10))
	end
	if peelPaddle then
		peelPaddle.CFrame = CFrame.new(origin + Vector3.new(peelX - 0.22, 0.85, 1.5))
			* CFrame.Angles(math.rad(-8), 0, math.rad(-10))
	end
end

-- Construit le four à pizza complet et renvoie le TextLabel de son enseigne.
local function createOven(parent: Instance, center: Vector3, ownerName: string, upgrades: Upgrades): PlotVisuals
	local oven = Instance.new("Model")
	oven.Name = "Oven"

	local origin = Vector3.new(center.X, PLOT_TOP, center.Z + OVEN_Z)

	-- Pièces principales requises par l'étape 4 (contrats de noms conservés).
	local base = createPart(
		oven,
		"Base",
		Vector3.new(8.0, 4.6, 7.0),
		origin + Vector3.new(0, 2.3, 0),
		COLOR_OVEN,
		Enum.Material.Brick
	)
	local dome = createPart(
		oven,
		"Dome",
		Vector3.new(7.4, 4.2, 7.4),
		origin + Vector3.new(0, 5.2, 0),
		COLOR_OVEN,
		Enum.Material.Brick,
		Enum.PartType.Ball
	)
	-- SpecialMesh Sphere pour un vrai dôme napolitain aplati (7,4 × 4,2 × 7,4) et non une sphère tronquée.
	local domeMesh = Instance.new("SpecialMesh")
	domeMesh.MeshType = Enum.MeshType.Sphere
	domeMesh.Parent = dome
	createPart(
		oven,
		"Chimney",
		Vector3.new(1.4, 3.0, 1.4),
		origin + Vector3.new(1.6, 7.51, -1.2),
		COLOR_OVEN_DARK,
		Enum.Material.Brick
	)
	local opening = createPart(
		oven,
		"Opening",
		Vector3.new(3.4, 2.4, 0.3),
		origin + Vector3.new(0, 1.9, 3.6),
		COLOR_OPENING,
		Enum.Material.SmoothPlastic,
		nil,
		false
	)
	local fire = createPart(
		oven,
		"Fire",
		Vector3.new(2.4, 0.6, 0.2),
		origin + Vector3.new(0, 1.05, 3.78),
		COLOR_FIRE,
		Enum.Material.Neon,
		nil,
		false
	)

	-- Liseré doré (4 côtés, caché au palier 1).
	for _, trimName in { "Trim", "TrimBack", "TrimLeft", "TrimRight" } do
		local trimPart = createPart(
			oven,
			trimName,
			Vector3.new(8.2, 0.24, 0.2),
			origin + Vector3.new(0, 4.45, 3.58),
			COLOR_TRIM_GOLD,
			Enum.Material.Neon,
			nil,
			false
		)
		trimPart.Transparency = 1
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ServePrompt"
	prompt.ActionText = "Servir"
	prompt.ObjectText = "Pizza"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = base
	local pizzas = createDisplay(oven, center)

	-- Éléments architecturaux coordonnés du four.
	createPart(
		oven,
		"Plinth",
		Vector3.new(8.5, 0.45, 7.5),
		origin + Vector3.new(0, 0.225, 0),
		COLOR_PLINTH,
		Enum.Material.Slate
	)
	createPart(
		oven,
		"HearthLedge",
		Vector3.new(4.8, 0.32, 1.1),
		origin + Vector3.new(0, 0.62, 3.95),
		COLOR_STONE_TRIM,
		Enum.Material.Marble
	)
	createPart(
		oven,
		"ArchLeft",
		Vector3.new(0.55, 2.7, 0.42),
		origin + Vector3.new(-1.95, 1.95, 3.66),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	createPart(
		oven,
		"ArchRight",
		Vector3.new(0.55, 2.7, 0.42),
		origin + Vector3.new(1.95, 1.95, 3.66),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	createPart(
		oven,
		"ArchTop",
		Vector3.new(4.45, 0.52, 0.48),
		origin + Vector3.new(0, 3.32, 3.66),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	createPart(
		oven,
		"Keystone",
		Vector3.new(0.7, 0.72, 0.52),
		origin + Vector3.new(0, 3.45, 3.74),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick,
		nil,
		false
	)
	createPart(
		oven,
		"FireLog1",
		Vector3.new(0.28, 0.28, 1.8),
		origin + Vector3.new(-0.3, 0.9, 3.72),
		Color3.fromRGB(48, 32, 24),
		Enum.Material.Wood,
		Enum.PartType.Cylinder,
		false
	)
	createPart(
		oven,
		"FireLog2",
		Vector3.new(0.28, 0.28, 1.8),
		origin + Vector3.new(0.3, 0.9, 3.72),
		Color3.fromRGB(48, 32, 24),
		Enum.Material.Wood,
		Enum.PartType.Cylinder,
		false
	)

	local domeBand = createUprightCylinder(
		oven,
		"DomeBand",
		7.1,
		0.32,
		origin + Vector3.new(0, 4.76, 0),
		COLOR_TRIM_GOLD,
		Enum.Material.Metal,
		false
	)
	domeBand.Transparency = 1
	local crest = createPartCF(
		oven,
		"TierCrest",
		Vector3.new(0.24, 0.85, 0.85),
		CFrame.new(origin + Vector3.new(0, 4.02, 3.78)) * CFrame.Angles(0, math.pi / 2, 0),
		COLOR_BRONZE,
		Enum.Material.Metal,
		Enum.PartType.Cylinder,
		false
	)
	crest.Transparency = 1

	createPart(
		oven,
		"ChimneyFlue",
		Vector3.new(1.85, 0.75, 1.85),
		origin + Vector3.new(1.6, 6.46, -1.2),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	local chimneyCap = createPart(
		oven,
		"ChimneyCap",
		Vector3.new(2.05, 0.26, 2.05),
		origin + Vector3.new(1.6, 9.46, -1.2),
		COLOR_PLINTH,
		Enum.Material.Slate,
		nil,
		false
	)
	for i = 1, 4 do
		createPart(
			oven,
			"ChimneyStrut" .. i,
			Vector3.new(0.18, 0.44, 0.18),
			origin + Vector3.new(1.6, 9.24, -1.2),
			COLOR_OVEN_DARK,
			Enum.Material.Brick,
			nil,
			false
		)
	end

	-- Pelle à pizza en bois appuyée sur le côté gauche.
	createPart(
		oven,
		"PeelHandle",
		Vector3.new(0.14, 3.2, 0.14),
		origin + Vector3.new(-4.28, 2.35, 1.3),
		COLOR_WOOD_MED,
		Enum.Material.Wood,
		nil,
		false
	)
	createPart(
		oven,
		"PeelPaddle",
		Vector3.new(0.12, 1.35, 1.2),
		origin + Vector3.new(-4.5, 0.85, 1.5),
		COLOR_WOOD_LIGHT,
		Enum.Material.WoodPlanks,
		nil,
		false
	)

	-- Braises (ParticleEmitter enfant de Opening).
	local embers = Instance.new("ParticleEmitter")
	embers.Name = "Embers"
	embers.Color = ColorSequence.new(Color3.fromRGB(255, 190, 65), Color3.fromRGB(255, 90, 20))
	embers.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22),
		NumberSequenceKeypoint.new(1, 0.04),
	})
	embers.Lifetime = NumberRange.new(0.6, 1.1)
	embers.Speed = NumberRange.new(1.5, 3.5)
	embers.SpreadAngle = Vector2.new(25, 25)
	embers.Rate = 0
	embers.Enabled = false
	embers.Parent = opening

	-- Fumée légère sortant de la cheminée.
	local smoke = Instance.new("ParticleEmitter")
	smoke.Name = "ChimneySmoke"
	smoke.Color = ColorSequence.new(Color3.fromRGB(235, 228, 220), Color3.fromRGB(190, 186, 182))
	smoke.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	smoke.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.65),
		NumberSequenceKeypoint.new(1, 2.1),
	})
	smoke.Lifetime = NumberRange.new(1.8, 2.8)
	smoke.Speed = NumberRange.new(1.8, 3.0)
	smoke.SpreadAngle = Vector2.new(14, 14)
	smoke.Rate = 3
	smoke.Enabled = true
	smoke.Parent = chimneyCap

	-- Lumière du feu (PointLight enfant de Fire).
	addPointLight(fire, "FireLight", Color3.fromRGB(255, 145, 45), 0.8, 8)

	-- Enseigne BillboardGui (toujours lisible au-dessus du four).
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Sign"
	billboard.Size = UDim2.new(12, 0, 3, 0)
	billboard.StudsOffset = Vector3.new(0, 6.6, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 120
	billboard.Parent = dome

	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.5)
	label.Size = UDim2.fromScale(0.94, 0.86)
	label.BackgroundColor3 = COLOR_SIGN
	label.BackgroundTransparency = 0.12
	label.BorderSizePixel = 0
	label.TextColor3 = COLOR_SIGN_TEXT
	label.Font = Enum.Font.GothamBold
	label.TextScaled = true
	label.TextWrapped = true
	label.Text = PlotBuilder.makeSignText(ownerName, upgrades)
	label.Parent = billboard

	oven.Parent = parent
	PlotBuilder.updateOvenLook(parent :: Model, center, upgrades.oven)

	return { signLabel = label, prompt = prompt, pizzas = pizzas }
end

------------------------------------------------------------------------------
-- Éléments d'architecture de la pizzeria
------------------------------------------------------------------------------

-- Construit la façade arrière toscane et le toit en tuiles (derrière z = -11,4).
local function buildBackFacade(plot: Model, center: Vector3)
	local facade = Instance.new("Model")
	facade.Name = "BackFacade"

	-- Soubassement briques + bandeau pierre + mur enduit chaud + corniche.
	createPart(
		facade,
		"WallNorthLower",
		Vector3.new(31.6, 3.2, 0.8),
		center + Vector3.new(0, PLOT_TOP + 1.6, -15.6),
		COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	createPart(
		facade,
		"WallNorthDado",
		Vector3.new(31.8, 0.35, 1.05),
		center + Vector3.new(0, PLOT_TOP + 3.375, -15.55),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)
	createPart(
		facade,
		"WallNorthUpper",
		Vector3.new(31.6, 6.8, 0.8),
		center + Vector3.new(0, PLOT_TOP + 6.95, -15.6),
		COLOR_STUCCO,
		Enum.Material.Concrete
	)
	createPart(
		facade,
		"WallNorthCornice",
		Vector3.new(32.0, 0.45, 1.2),
		center + Vector3.new(0, PLOT_TOP + 10.575, -15.4),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete
	)

	-- Encadrement central (met en valeur le four et la future enseigne néon étape 10).
	createPart(
		facade,
		"CenterPanel",
		Vector3.new(10.1, 6.4, 0.08),
		center + Vector3.new(0, PLOT_TOP + 6.95, -15.16),
		COLOR_STUCCO_PANEL,
		Enum.Material.Concrete,
		nil,
		false
	)
	createPart(
		facade,
		"CenterPilasterL",
		Vector3.new(0.7, 7.0, 0.35),
		center + Vector3.new(-5.4, PLOT_TOP + 7.05, -15.05),
		COLOR_WALL_BRICK,
		Enum.Material.Brick,
		nil,
		false
	)
	createPart(
		facade,
		"CenterPilasterR",
		Vector3.new(0.7, 7.0, 0.35),
		center + Vector3.new(5.4, PLOT_TOP + 7.05, -15.05),
		COLOR_WALL_BRICK,
		Enum.Material.Brick,
		nil,
		false
	)
	createPart(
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
	createPartCF(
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
		createPartCF(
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
	createPart(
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
		createPart(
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
	createWallLantern(
		facade,
		"BackLanternL",
		center + Vector3.new(-7.0, PLOT_TOP + 7.2, -15.1),
		Vector3.new(0, 0, 1),
		12,
		0.85
	)
	createWallLantern(
		facade,
		"BackLanternR",
		center + Vector3.new(7.0, PLOT_TOP + 7.2, -15.1),
		Vector3.new(0, 0, 1),
		12,
		0.85
	)

	-- Tableau menu ardoise à gauche sur le mur du fond.
	local boardPos = center + Vector3.new(-10.8, PLOT_TOP + 6.4, -15.05)
	createPart(
		facade,
		"MenuFrame",
		Vector3.new(4.8, 3.6, 0.22),
		boardPos,
		COLOR_WOOD_DARK,
		Enum.Material.Wood,
		nil,
		false
	)
	local board = createPart(
		facade,
		"MenuBoard",
		Vector3.new(4.2, 3.0, 0.26),
		boardPos + Vector3.new(0, 0, 0.04),
		Color3.fromRGB(36, 42, 38),
		Enum.Material.Slate,
		nil,
		false
	)
	addSurfaceText(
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
	createPart(
		facade,
		"SpiceShelf",
		Vector3.new(4.8, 0.24, 1.0),
		shelfPos,
		COLOR_WOOD_MED,
		Enum.Material.WoodPlanks,
		nil,
		false
	)
	createPart(
		facade,
		"ShelfBracketL",
		Vector3.new(0.22, 0.7, 0.85),
		shelfPos + Vector3.new(-1.8, -0.45, -0.05),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	createPart(
		facade,
		"ShelfBracketR",
		Vector3.new(0.22, 0.7, 0.85),
		shelfPos + Vector3.new(1.8, -0.45, -0.05),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	createUprightCylinder(
		facade,
		"SauceCan1",
		0.55,
		0.75,
		shelfPos + Vector3.new(-1.4, 0.49, 0.05),
		Color3.fromRGB(198, 48, 38),
		Enum.Material.Metal,
		false
	)
	createUprightCylinder(
		facade,
		"SauceCan2",
		0.55,
		0.75,
		shelfPos + Vector3.new(-0.7, 0.49, -0.08),
		Color3.fromRGB(198, 48, 38),
		Enum.Material.Metal,
		false
	)
	createUprightCylinder(
		facade,
		"OliveOil",
		0.42,
		1.05,
		shelfPos + Vector3.new(0.25, 0.64, 0),
		Color3.fromRGB(96, 138, 56),
		Enum.Material.Glass,
		false
	)
	createUprightCylinder(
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
		createPartCF(
			facade,
			"WallPeelHandle" .. i,
			Vector3.new(0.14, 3.6, 0.14),
			CFrame.new(center + Vector3.new(px, PLOT_TOP + 2.5, -14.85)) * CFrame.Angles(math.rad(-6), 0, 0),
			COLOR_WOOD_MED,
			Enum.Material.Wood,
			nil,
			false
		)
		createPartCF(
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
	createPart(
		facade,
		"WoodRackFrameL",
		Vector3.new(0.16, 1.8, 1.6),
		center + Vector3.new(rackX - 1.5, PLOT_TOP + 0.9, rackZ),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	createPart(
		facade,
		"WoodRackFrameR",
		Vector3.new(0.16, 1.8, 1.6),
		center + Vector3.new(rackX + 1.5, PLOT_TOP + 0.9, rackZ),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	createPart(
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
			createPartCF(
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
local function buildSideAndFrontWalls(plot: Model, center: Vector3)
	local walls = Instance.new("Model")
	walls.Name = "PerimeterWalls"

	local half = PLOT_SIZE / 2
	local edgeX = half - 0.4 -- centre des murs est/ouest (faces extérieures à ±16,0)

	-- Piliers d'angle arrière hauts et avant bas.
	for _, sx in { -1, 1 } do
		local px = sx * (half - 0.6)
		createPart(
			walls,
			"BackCornerPillar" .. (if sx < 0 then "W" else "E"),
			Vector3.new(1.2, 10.6, 1.2),
			center + Vector3.new(px, PLOT_TOP + 5.3, -15.4),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		createPart(
			walls,
			"BackCornerCap" .. (if sx < 0 then "W" else "E"),
			Vector3.new(1.4, 0.32, 1.4),
			center + Vector3.new(px, PLOT_TOP + 10.76, -15.4),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)

		createPart(
			walls,
			"FrontCornerPillar" .. (if sx < 0 then "W" else "E"),
			Vector3.new(1.2, 2.8, 1.2),
			center + Vector3.new(px, PLOT_TOP + 1.4, 15.4),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		createPart(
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
		createPart(
			walls,
			"SideKitchenBase" .. sideTag,
			Vector3.new(0.8, 2.8, 13.6),
			center + Vector3.new(wx, PLOT_TOP + 1.4, -8.4),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		createPart(
			walls,
			"SideKitchenSill" .. sideTag,
			Vector3.new(1.05, 0.26, 10.4),
			center + Vector3.new(wx, PLOT_TOP + 2.93, -8.0),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		createPart(
			walls,
			"SideKitchenRearPier" .. sideTag,
			Vector3.new(0.8, 4.2, 2.8),
			center + Vector3.new(wx, PLOT_TOP + 4.9, -13.8),
			COLOR_STUCCO,
			Enum.Material.Concrete
		)
		createPart(
			walls,
			"SideKitchenFrontPier" .. sideTag,
			Vector3.new(0.8, 4.2, 2.0),
			center + Vector3.new(wx, PLOT_TOP + 4.9, -2.6),
			COLOR_STUCCO,
			Enum.Material.Concrete
		)
		createPart(
			walls,
			"SideKitchenLintel" .. sideTag,
			Vector3.new(0.8, 0.9, 13.6),
			center + Vector3.new(wx, PLOT_TOP + 6.75, -8.4),
			COLOR_STUCCO,
			Enum.Material.Concrete
		)
		createPart(
			walls,
			"SideKitchenCap" .. sideTag,
			Vector3.new(1.15, 0.3, 13.8),
			center + Vector3.new(wx, PLOT_TOP + 7.35, -8.4),
			COLOR_ROOF_A,
			Enum.Material.Brick
		)

		-- Vitre ouverte et croisillons.
		local glass = createPart(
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
			createPart(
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
			createPart(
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
		createPart(
			walls,
			"SideLowWall" .. sideTag,
			Vector3.new(0.6, LOW_WALL_HEIGHT, 16.4),
			center + Vector3.new(wx, PLOT_TOP + LOW_WALL_HEIGHT / 2, 6.6),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		createPart(
			walls,
			"SideLowCap" .. sideTag,
			Vector3.new(0.84, 0.22, 16.4),
			center + Vector3.new(wx, PLOT_TOP + LOW_WALL_HEIGHT + 0.11, 6.6),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		createPart(
			walls,
			"MidPillar" .. sideTag,
			Vector3.new(1.0, 2.2, 1.0),
			center + Vector3.new(px, PLOT_TOP + 1.1, 6.6),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		createPart(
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
		createPart(
			walls,
			"FrontLowWall" .. sideTag,
			Vector3.new(frontSegLen, LOW_WALL_HEIGHT, 0.6),
			center + Vector3.new(sx * frontSegCenter, PLOT_TOP + LOW_WALL_HEIGHT / 2, 15.5),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		createPart(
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
local function buildPergolas(plot: Model, center: Vector3)
	local pergolas = Instance.new("Model")
	pergolas.Name = "Pergolas"

	for _, side in { -1, 1 } do
		local tag = if side < 0 then "W" else "E"
		local outerX = side * 15.0
		local innerX = side * 7.6
		local midX = (outerX + innerX) / 2
		local spanW = math.abs(outerX - innerX)

		-- Poutre longitudinale côté mur.
		createPart(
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
			createPart(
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
			createPart(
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
			createPartCF(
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
			createPart(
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
			createPart(
				pergolas,
				"Cord" .. tag .. i,
				Vector3.new(0.06, 0.45, 0.06),
				center + Vector3.new(gx, PLOT_TOP + 6.72, gz),
				COLOR_IRON,
				Enum.Material.Metal,
				nil,
				false
			)
			local bulb = createPart(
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
				addPointLight(bulb, "PergolaGlow", Color3.fromRGB(255, 214, 140), 0.55, 11)
			end
		end
	end

	pergolas.Parent = plot
end

-- Construit l'arche d'entrée italienne avec auvent rayé incliné et jardinières intérieures.
local function buildEntranceGate(plot: Model, center: Vector3)
	local gate = Instance.new("Model")
	gate.Name = "EntranceGate"

	local pierZ = 15.3
	for _, side in { -1, 1 } do
		local tag = if side < 0 then "W" else "E"
		local px = side * 5.0
		-- Pilier d'entrée en briques avec socle et chapiteau pierre.
		createPart(
			gate,
			"GatePlinth" .. tag,
			Vector3.new(1.65, 0.55, 1.65),
			center + Vector3.new(px, PLOT_TOP + 0.275, pierZ),
			COLOR_PLINTH,
			Enum.Material.Slate
		)
		createPart(
			gate,
			"GatePier" .. tag,
			Vector3.new(1.3, 6.7, 1.3),
			center + Vector3.new(px, PLOT_TOP + 3.9, pierZ),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		createPart(
			gate,
			"GateBand" .. tag,
			Vector3.new(1.5, 0.28, 1.5),
			center + Vector3.new(px, PLOT_TOP + 5.6, pierZ),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)
		createPart(
			gate,
			"GateCap" .. tag,
			Vector3.new(1.72, 0.36, 1.72),
			center + Vector3.new(px, PLOT_TOP + 7.42, pierZ),
			COLOR_STONE_TRIM,
			Enum.Material.Concrete
		)

		-- Applique lanterne côté rue (ne dépasse pas la bordure).
		createWallLantern(
			gate,
			"GateLantern" .. tag,
			center + Vector3.new(px, PLOT_TOP + 4.8, pierZ + 0.65),
			Vector3.new(0, 0, 1),
			15,
			1.05
		)

		-- Jardinière en briques strictement à l'INTÉRIEUR de la parcelle (z = 14,3).
		local planterX = side * 9.8
		createPart(
			gate,
			"PlanterBox" .. tag,
			Vector3.new(3.6, 1.0, 1.35),
			center + Vector3.new(planterX, PLOT_TOP + 0.5, 14.35),
			COLOR_WALL_BRICK,
			Enum.Material.Brick
		)
		createPart(
			gate,
			"PlanterSoil" .. tag,
			Vector3.new(3.2, 0.2, 1.0),
			center + Vector3.new(planterX, PLOT_TOP + 0.96, 14.35),
			Color3.fromRGB(78, 56, 38),
			Enum.Material.Slate
		)
		createPart(
			gate,
			"PlanterHedge" .. tag,
			Vector3.new(3.1, 0.95, 1.05),
			center + Vector3.new(planterX, PLOT_TOP + 1.48, 14.35),
			COLOR_FOLIAGE_A,
			Enum.Material.Grass
		)
		for f = -1, 1 do
			createPart(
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
		createUprightCylinder(
			gate,
			"LemonPot" .. tag,
			1.6,
			1.3,
			center + Vector3.new(potX, PLOT_TOP + 0.65, potZ),
			COLOR_ACCENT_BRICK,
			Enum.Material.Brick
		)
		createUprightCylinder(
			gate,
			"LemonPotRim" .. tag,
			1.85,
			0.25,
			center + Vector3.new(potX, PLOT_TOP + 1.32, potZ),
			COLOR_ACCENT_BRICK,
			Enum.Material.Brick
		)
		createUprightCylinder(
			gate,
			"LemonTrunk" .. tag,
			0.34,
			2.2,
			center + Vector3.new(potX, PLOT_TOP + 2.3, potZ),
			COLOR_WOOD_DARK,
			Enum.Material.Wood,
			false
		)
		createPart(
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
			createPart(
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
	local signBeam = createPart(
		gate,
		"EntranceSignBoard",
		Vector3.new(8.7, 1.35, 0.44),
		center + Vector3.new(0, PLOT_TOP + 7.25, pierZ),
		COLOR_SIGN,
		Enum.Material.WoodPlanks
	)
	createPart(
		gate,
		"EntranceSignTop",
		Vector3.new(9.1, 0.22, 0.62),
		center + Vector3.new(0, PLOT_TOP + 8.0, pierZ),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	createPart(
		gate,
		"EntranceSignBottom",
		Vector3.new(9.1, 0.2, 0.58),
		center + Vector3.new(0, PLOT_TOP + 6.5, pierZ),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	addSurfaceText(signBeam, Enum.NormalId.Front, "PIZZERIA", COLOR_SIGN, COLOR_SIGN_TEXT, Enum.Font.GothamBold, 1)
	addSurfaceText(signBeam, Enum.NormalId.Back, "PIZZERIA", COLOR_SIGN, COLOR_SIGN_TEXT, Enum.Font.GothamBold, 1)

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
		createPartCF(
			gate,
			"AwningStripe" .. i,
			Vector3.new(stripeW, 0.18, 1.8),
			CFrame.new(center + Vector3.new(sx, PLOT_TOP + 6.22, pierZ + 0.85)) * CFrame.Angles(tilt, 0, 0),
			col,
			Enum.Material.Fabric,
			nil,
			false
		)
		createPart(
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
	local panelF = createPartCF(
		gate,
		"AFrameFront",
		Vector3.new(1.5, 2.2, 0.12),
		standCF * CFrame.new(0, 0, 0.25) * CFrame.Angles(math.rad(-12), 0, 0),
		COLOR_WOOD_DARK,
		Enum.Material.Wood,
		nil,
		false
	)
	createPartCF(
		gate,
		"AFrameBack",
		Vector3.new(1.5, 2.2, 0.12),
		standCF * CFrame.new(0, 0, -0.25) * CFrame.Angles(math.rad(12), 0, 0),
		COLOR_WOOD_DARK,
		Enum.Material.Wood,
		nil,
		false
	)
	addSurfaceText(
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
local function buildCounter(plot: Model, center: Vector3)
	local counter = Instance.new("Model")
	counter.Name = "Counter"

	local cx = 13.7
	local cz = -6.0
	local topY = PLOT_TOP + 3.1

	createPart(
		counter,
		"ToeKick",
		Vector3.new(2.2, 0.26, 8.8),
		center + Vector3.new(cx + 0.1, PLOT_TOP + 0.13, cz),
		COLOR_PLINTH,
		Enum.Material.Slate
	)
	createPart(
		counter,
		"Base",
		Vector3.new(2.4, 2.55, 9.0),
		center + Vector3.new(cx, PLOT_TOP + 1.535, cz),
		COLOR_WALL_BRICK,
		Enum.Material.Brick
	)
	createPart(
		counter,
		"Top",
		Vector3.new(2.8, 0.3, 9.4),
		center + Vector3.new(cx - 0.1, PLOT_TOP + 2.95, cz),
		COLOR_STONE_TRIM,
		Enum.Material.Marble
	)

	-- Planche à pâte, boule de pâte et rouleau à pâtisserie.
	createPart(
		counter,
		"DoughBoard",
		Vector3.new(1.5, 0.12, 1.9),
		center + Vector3.new(cx - 0.15, topY + 0.06, -6.2),
		COLOR_WOOD_LIGHT,
		Enum.Material.WoodPlanks,
		nil,
		false
	)
	createPart(
		counter,
		"DoughBall",
		Vector3.new(0.56, 0.56, 0.56),
		center + Vector3.new(cx - 0.2, topY + 0.24, -6.2),
		Color3.fromRGB(248, 232, 194),
		Enum.Material.SmoothPlastic,
		Enum.PartType.Ball,
		false
	)
	createPartCF(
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
	createUprightCylinder(
		counter,
		"SauceJar",
		0.56,
		0.72,
		center + Vector3.new(cx + 0.3, topY + 0.36, -7.6),
		COLOR_ITALY_RED,
		Enum.Material.Glass,
		false
	)
	createUprightCylinder(
		counter,
		"FlourBowl",
		0.78,
		0.38,
		center + Vector3.new(cx - 0.4, topY + 0.19, -7.8),
		COLOR_ITALY_WHITE,
		Enum.Material.SmoothPlastic,
		false
	)
	createUprightCylinder(
		counter,
		"BasilPot",
		0.52,
		0.46,
		center + Vector3.new(cx + 0.35, topY + 0.23, -4.3),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick,
		false
	)
	createPart(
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
		createPartCF(
			counter,
			"PizzaBox" .. (i + 1),
			Vector3.new(1.65, 0.24, 1.65),
			CFrame.new(center + Vector3.new(cx - 0.05, by, -9.4)) * CFrame.Angles(0, yaw, 0),
			Color3.fromRGB(234, 214, 184),
			Enum.Material.SmoothPlastic,
			nil,
			false
		)
		createPartCF(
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
	createPart(
		counter,
		"RegisterBase",
		Vector3.new(1.2, 0.58, 1.3),
		center + Vector3.new(cx - 0.15, topY + 0.29, -2.8),
		COLOR_IRON,
		Enum.Material.Metal,
		nil,
		false
	)
	createPart(
		counter,
		"RegisterScreen",
		Vector3.new(0.14, 0.65, 0.96),
		center + Vector3.new(cx - 0.68, topY + 0.85, -2.8),
		Color3.fromRGB(110, 212, 238),
		Enum.Material.Neon,
		nil,
		false
	)
	createPart(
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

-- Construit une chaise bistrot détaillée avec 4 pieds, assise rembourrée et dossier à barreaux.
local function createBistroChair(parent: Instance, name: string, seatPos: Vector3, facingSignZ: number)
	local chair = Instance.new("Model")
	chair.Name = name

	for _, lx in { -0.5, 0.5 } do
		for _, lz in { -0.5, 0.5 } do
			createPart(
				chair,
				"Leg",
				Vector3.new(0.16, 1.2, 0.16),
				seatPos + Vector3.new(lx, 0.6, lz),
				COLOR_WOOD_DARK,
				Enum.Material.Wood
			)
		end
	end
	createPart(
		chair,
		"SeatFrame",
		Vector3.new(1.25, 0.18, 1.25),
		seatPos + Vector3.new(0, 1.26, 0),
		COLOR_WOOD_MED,
		Enum.Material.Wood
	)
	createPart(
		chair,
		"Cushion",
		Vector3.new(1.12, 0.14, 1.12),
		seatPos + Vector3.new(0, 1.4, 0),
		COLOR_ITALY_RED,
		Enum.Material.Fabric
	)

	local backZ = facingSignZ * 0.54
	for _, bx in { -0.5, 0.5 } do
		createPart(
			chair,
			"BackPost",
			Vector3.new(0.15, 1.45, 0.15),
			seatPos + Vector3.new(bx, 2.02, backZ),
			COLOR_WOOD_DARK,
			Enum.Material.Wood
		)
	end
	createPart(
		chair,
		"BackSlat1",
		Vector3.new(1.05, 0.22, 0.1),
		seatPos + Vector3.new(0, 2.15, backZ),
		COLOR_WOOD_MED,
		Enum.Material.Wood
	)
	createPart(
		chair,
		"BackSlat2",
		Vector3.new(1.05, 0.24, 0.1),
		seatPos + Vector3.new(0, 2.58, backZ),
		COLOR_WOOD_MED,
		Enum.Material.Wood
	)

	chair.Parent = parent
end

-- Construit la terrasse repas à gauche (laisse la zone parasol étape 10 en (-9, +5) dégagée).
local function buildDiningTerrace(plot: Model, center: Vector3)
	for idx, tz in { -7.0, -0.8 } do
		local tableModel = Instance.new("Model")
		tableModel.Name = "DiningTable" .. idx
		local tx = -10.8
		local base = center + Vector3.new(tx, PLOT_TOP, tz)

		-- Pied en fonte en croix + fût central.
		createPart(
			tableModel,
			"FootCrossX",
			Vector3.new(1.9, 0.14, 0.34),
			base + Vector3.new(0, 0.07, 0),
			COLOR_IRON,
			Enum.Material.Metal
		)
		createPart(
			tableModel,
			"FootCrossZ",
			Vector3.new(0.34, 0.14, 1.9),
			base + Vector3.new(0, 0.07, 0),
			COLOR_IRON,
			Enum.Material.Metal
		)
		createUprightCylinder(
			tableModel,
			"Pedestal",
			0.38,
			2.15,
			base + Vector3.new(0, 1.14, 0),
			COLOR_IRON,
			Enum.Material.Metal
		)

		-- Plateau rond bois + nappe blanche + chemin de table rouge italien.
		createUprightCylinder(
			tableModel,
			"WoodTop",
			3.3,
			0.22,
			base + Vector3.new(0, 2.26, 0),
			COLOR_WOOD_MED,
			Enum.Material.Wood
		)
		createUprightCylinder(
			tableModel,
			"ClothBase",
			3.36,
			0.1,
			base + Vector3.new(0, 2.4, 0),
			COLOR_ITALY_WHITE,
			Enum.Material.Fabric
		)
		createPart(
			tableModel,
			"ClothRunner",
			Vector3.new(1.1, 0.12, 3.15),
			base + Vector3.new(0, 2.42, 0),
			COLOR_ITALY_RED,
			Enum.Material.Fabric,
			nil,
			false
		)

		-- Bougie en pot + bouteille verte + assiette.
		local jar = createUprightCylinder(
			tableModel,
			"CandleJar",
			0.32,
			0.42,
			base + Vector3.new(0, 2.68, 0),
			COLOR_WARM_LAMP,
			Enum.Material.Neon,
			false
		)
		addPointLight(jar, "CandleLight", Color3.fromRGB(255, 208, 120), 0.35, 6)
		createUprightCylinder(
			tableModel,
			"WineBottle",
			0.28,
			0.92,
			base + Vector3.new(0.68, 2.93, -0.42),
			Color3.fromRGB(58, 118, 52),
			Enum.Material.Glass,
			false
		)
		createUprightCylinder(
			tableModel,
			"WineNeck",
			0.12,
			0.32,
			base + Vector3.new(0.68, 3.52, -0.42),
			Color3.fromRGB(58, 118, 52),
			Enum.Material.Glass,
			false
		)
		createUprightCylinder(
			tableModel,
			"Plate",
			0.85,
			0.08,
			base + Vector3.new(-0.55, 2.52, 0.65),
			COLOR_ITALY_WHITE,
			Enum.Material.SmoothPlastic,
			false
		)

		-- Deux chaises bistrot face à face.
		createBistroChair(tableModel, "ChairNorth", base + Vector3.new(0, 0, -2.25), -1)
		createBistroChair(tableModel, "ChairSouth", base + Vector3.new(0, 0, 2.25), 1)

		tableModel.Parent = plot
	end
end

------------------------------------------------------------------------------
-- Fonctions publiques (utilisées par TycoonServer)
------------------------------------------------------------------------------

-- Construit la parcelle complète autour de "center", avec les niveaux du joueur.
function PlotBuilder.buildPlot(
	ownerName: string,
	plotName: string,
	center: Vector3,
	upgrades: Upgrades
): (Model, PlotVisuals)
	local plot = Instance.new("Model")
	plot.Name = plotName

	-- 1. Sol principal, pavage cuisine, terrasse bois et allée centrale (sans Z-fighting).
	createPart(
		plot,
		"Floor",
		Vector3.new(PLOT_SIZE, FLOOR_HEIGHT, PLOT_SIZE),
		center + Vector3.new(0, FLOOR_HEIGHT / 2, 0),
		COLOR_FLOOR,
		Enum.Material.Concrete
	)
	createPart(
		plot,
		"KitchenFloor",
		Vector3.new(21.6, 0.04, 13.8),
		center + Vector3.new(4.6, PLOT_TOP + 0.02, -8.5),
		COLOR_KITCHEN_FLOOR,
		Enum.Material.Cobblestone
	)
	createPart(
		plot,
		"DiningDeck",
		Vector3.new(9.2, 0.04, 18.2),
		center + Vector3.new(-10.8, PLOT_TOP + 0.02, -6.3),
		COLOR_PATIO_WOOD,
		Enum.Material.WoodPlanks
	)
	createPart(
		plot,
		"Walkway",
		Vector3.new(6.4, 0.06, 12.2),
		center + Vector3.new(0, PLOT_TOP + 0.03, 9.7),
		COLOR_WALKWAY,
		Enum.Material.Cobblestone
	)
	createPart(
		plot,
		"WalkwayBorderW",
		Vector3.new(0.32, 0.07, 12.2),
		center + Vector3.new(-3.36, PLOT_TOP + 0.035, 9.7),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick
	)
	createPart(
		plot,
		"WalkwayBorderE",
		Vector3.new(0.32, 0.07, 12.2),
		center + Vector3.new(3.36, PLOT_TOP + 0.035, 9.7),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick
	)
	-- Marche d'accès douce entre MainPath (y = 0,2) et le sol de la parcelle (y = 0,4).
	createPart(
		plot,
		"EntryStep",
		Vector3.new(8.8, 0.3, 1.0),
		center + Vector3.new(0, 0.15, 16.0),
		COLOR_WALKWAY,
		Enum.Material.Cobblestone
	)

	-- 2. Bâtiment arrière, murs latéraux/bas, pergolas et entrée italienne.
	buildBackFacade(plot, center)
	buildSideAndFrontWalls(plot, center)
	buildPergolas(plot, center)
	buildEntranceGate(plot, center)

	-- 3. Comptoir de service (droite) et terrasse bistrot (gauche).
	buildCounter(plot, center)
	buildDiningTerrace(plot, center)

	-- 4. Le four à pizza napolitain (au centre de la cour cuisine).
	local visuals = createOven(plot, center, ownerName, upgrades)

	return plot, visuals
end

-- Position où le joueur apparaît sur sa parcelle (devant le four).
function PlotBuilder.getSpawnPosition(center: Vector3): Vector3
	return center + Vector3.new(0, PLOT_TOP + 4, SPAWN_Z)
end

return PlotBuilder

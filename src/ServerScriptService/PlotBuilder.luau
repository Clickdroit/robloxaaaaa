--!strict
--[[
	PlotBuilder (module serveur)
	Construit le décor d'une parcelle : le sol, les bordures et le four à pizza.
	Il ne décide de rien : l'argent et les achats sont gérés par TycoonServer.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local PlotBuilder = {}

------------------------------------------------------------------------------
-- Réglages visuels (thème pizzeria)
------------------------------------------------------------------------------

local COLOR_FLOOR = Color3.fromRGB(232, 213, 184) -- sol clair de la parcelle
local COLOR_WALL = Color3.fromRGB(186, 100, 72) -- bordures en briques
local COLOR_OVEN = Color3.fromRGB(178, 88, 60) -- four en briques
local COLOR_OVEN_DARK = Color3.fromRGB(150, 74, 50) -- cheminée
local COLOR_OPENING = Color3.fromRGB(42, 30, 26) -- ouverture sombre du four
local COLOR_FIRE = Color3.fromRGB(255, 150, 40) -- feu orange
local COLOR_SIGN = Color3.fromRGB(44, 28, 22) -- fond de l'enseigne
local COLOR_SIGN_TEXT = Color3.fromRGB(255, 240, 210) -- texte de l'enseigne

------------------------------------------------------------------------------
-- Mesures (en studs)
------------------------------------------------------------------------------

local PLOT_SIZE: number = Config.PLOT_SIZE -- largeur et profondeur de la parcelle
local FLOOR_HEIGHT = 0.4 -- épaisseur du sol de la parcelle
local PLOT_TOP = FLOOR_HEIGHT -- hauteur du dessus de la parcelle
local WALL_HEIGHT = 1.2 -- hauteur des bordures
local WALL_THICKNESS = 0.6 -- épaisseur des bordures
local OVEN_Z = -6 -- le four est placé vers le fond de la parcelle
local SPAWN_Z = 9 -- le joueur apparaît devant le four

-- Description d'une pièce à construire (voir le tableau "specs" plus bas).
type PartSpec = {
	name: string,
	size: Vector3,
	offset: Vector3, -- décalage par rapport au point de départ
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?, -- nil = bloc normal
	collide: boolean?, -- nil ou true = le joueur peut marcher dessus
}

------------------------------------------------------------------------------
-- Petites fonctions
------------------------------------------------------------------------------

-- Crée une pièce simple, ancrée (elle ne tombe pas), et la range dans parent.
local function createPart(
	parent: Instance,
	name: string,
	size: Vector3,
	position: Vector3,
	color: Color3,
	material: Enum.Material,
	shape: Enum.PartType?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Size = size
	part.Position = position
	part.Color = color
	part.Material = material
	part.Shape = shape or Enum.PartType.Block
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

-- Texte de l'enseigne au-dessus du four (à la création et à chaque amélioration).
function PlotBuilder.makeSignText(ownerName: string, level: number): string
	return string.format(
		"Four de %s\nNiveau %d · +%s € toutes les %d s",
		ownerName,
		level,
		Config.formatMoney(Config.getIncome(level)),
		Config.INCOME_INTERVAL
	)
end

------------------------------------------------------------------------------
-- Construction du four
------------------------------------------------------------------------------

-- Construit le four à pizza (le collecteur) et son enseigne dans parent.
-- "level" est le niveau de départ du four. Renvoie le texte de l'enseigne.
local function createOven(parent: Instance, center: Vector3, ownerName: string, level: number): TextLabel
	local oven = Instance.new("Model")
	oven.Name = "Oven"

	-- Point de départ : le pied du four, au fond de la parcelle.
	local origin = Vector3.new(center.X, PLOT_TOP, center.Z + OVEN_Z)

	-- Toutes les pièces du four : on les décrit une par une, puis on les construit.
	local specs: { PartSpec } = {
		-- Le corps du four (un gros bloc de briques).
		{
			name = "Base",
			size = Vector3.new(8, 4.6, 7),
			offset = Vector3.new(0, 2.3, 0),
			color = COLOR_OVEN,
			material = Enum.Material.Brick,
		},
		-- Le dôme posé sur le corps.
		{
			name = "Dome",
			size = Vector3.new(7.4, 4.2, 7.4),
			offset = Vector3.new(0, 5.2, 0),
			color = COLOR_OVEN,
			material = Enum.Material.Brick,
			shape = Enum.PartType.Ball,
		},
		-- La cheminée, posée sur le dôme.
		{
			name = "Chimney",
			size = Vector3.new(1.4, 3, 1.4),
			offset = Vector3.new(1.6, 7.7, -1.2),
			color = COLOR_OVEN_DARK,
			material = Enum.Material.Brick,
		},
		-- L'ouverture sombre, sur la face avant du four (côté joueur).
		{
			name = "Opening",
			size = Vector3.new(3.4, 2.4, 0.3),
			offset = Vector3.new(0, 1.9, 3.6),
			color = COLOR_OPENING,
			material = Enum.Material.SmoothPlastic,
			collide = false,
		},
		-- Le feu, orange et lumineux, au bas de l'ouverture.
		{
			name = "Fire",
			size = Vector3.new(2.4, 0.6, 0.2),
			offset = Vector3.new(0, 1.0, 3.8),
			color = COLOR_FIRE,
			material = Enum.Material.Neon,
			collide = false,
		},
		-- Liseré doré (visible à partir du palier 2).
		{
			name = "Trim",
			size = Vector3.new(8.2, 0.25, 0.2),
			offset = Vector3.new(0, 4.45, 3.6),
			color = Color3.fromRGB(255, 200, 70),
			material = Enum.Material.Neon,
			collide = false,
		},
	}

	local parts: { [string]: Part } = {}
	for _, spec in specs do
		local part = createPart(oven, spec.name, spec.size, origin + spec.offset, spec.color, spec.material, spec.shape)
		part.CanCollide = spec.collide ~= false
		parts[spec.name] = part
	end

	-- Liseré caché au palier 1.
	parts.Trim.Transparency = 1

	-- Braises (ParticleEmitter enfant de Opening).
	local embers = Instance.new("ParticleEmitter")
	embers.Name = "Embers"
	embers.Color = ColorSequence.new(Color3.fromRGB(255, 180, 60), Color3.fromRGB(255, 90, 20))
	embers.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.22),
		NumberSequenceKeypoint.new(1, 0.05),
	})
	embers.Lifetime = NumberRange.new(0.6, 1.1)
	embers.Speed = NumberRange.new(1.5, 3.5)
	embers.SpreadAngle = Vector2.new(25, 25)
	embers.Rate = 0
	embers.Enabled = false
	embers.Parent = parts.Opening

	-- Lumière du feu (PointLight enfant de Fire).
	local fireLight = Instance.new("PointLight")
	fireLight.Name = "FireLight"
	fireLight.Color = Color3.fromRGB(255, 145, 45)
	fireLight.Brightness = 0.8
	fireLight.Range = 8
	fireLight.Parent = parts.Fire

	-- L'enseigne : un panneau accroché au-dessus du dôme, qui regarde toujours le joueur.
	-- Astuce : pour un BillboardGui, la partie "scale" de Size est en studs.
	-- On choisit donc 12 studs de large et 3 studs de haut : l'enseigne rapetisse
	-- quand on s'éloigne, au lieu de rester énorme à l'écran.
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Sign"
	billboard.Size = UDim2.new(12, 0, 3, 0)
	billboard.StudsOffset = Vector3.new(0, 6.2, 0) -- 6,2 studs au-dessus du centre du dôme
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 120
	billboard.Parent = parts.Dome

	-- Le texte, un peu plus petit que le panneau pour laisser une marge.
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
	label.Text = PlotBuilder.makeSignText(ownerName, level)
	label.Parent = billboard

	oven.Parent = parent

	return label
end

-- Paliers visuels du four (étape 4).
type OvenTierSpec = {
	baseSize: Vector3,
	domeSize: Vector3,
	fireSize: Vector3,
	fireColor: Color3,
	embersRate: number,
	lightBrightness: number,
	lightRange: number,
	showTrim: boolean,
}

local OVEN_TIERS: { [number]: OvenTierSpec } = {
	[1] = {
		baseSize = Vector3.new(8, 4.6, 7),
		domeSize = Vector3.new(7.4, 4.2, 7.4),
		fireSize = Vector3.new(2.4, 0.6, 0.2),
		fireColor = Color3.fromRGB(255, 150, 40),
		embersRate = 0,
		lightBrightness = 0.8,
		lightRange = 8,
		showTrim = false,
	},
	[2] = {
		baseSize = Vector3.new(8.8, 4.8, 7.6),
		domeSize = Vector3.new(8.2, 4.6, 8.2),
		fireSize = Vector3.new(2.8, 0.7, 0.24),
		fireColor = Color3.fromRGB(255, 130, 30),
		embersRate = 6,
		lightBrightness = 1.2,
		lightRange = 10,
		showTrim = true,
	},
	[3] = {
		baseSize = Vector3.new(9.6, 5.0, 8.2),
		domeSize = Vector3.new(9.0, 5.0, 9.0),
		fireSize = Vector3.new(3.2, 0.8, 0.28),
		fireColor = Color3.fromRGB(255, 110, 20),
		embersRate = 12,
		lightBrightness = 1.6,
		lightRange = 12,
		showTrim = true,
	},
	[4] = {
		baseSize = Vector3.new(10.4, 5.2, 8.8),
		domeSize = Vector3.new(9.8, 5.4, 9.8),
		fireSize = Vector3.new(3.6, 0.9, 0.32),
		fireColor = Color3.fromRGB(255, 95, 15),
		embersRate = 20,
		lightBrightness = 2.0,
		lightRange = 14,
		showTrim = true,
	},
}

local function getOvenTier(ovenLevel: number): number
	if ovenLevel >= 10 then
		return 4
	elseif ovenLevel >= 6 then
		return 3
	elseif ovenLevel >= 3 then
		return 2
	else
		return 1
	end
end

-- Met à jour l'apparence du four selon son niveau (idempotent).
function PlotBuilder.updateOvenLook(plotModel: Model, center: Vector3, ovenLevel: number)
	local oven = plotModel:FindFirstChild("Oven")
	if not oven then
		return
	end

	local tierIndex = getOvenTier(ovenLevel)
	local tier = OVEN_TIERS[tierIndex]
	local origin = Vector3.new(center.X, PLOT_TOP, center.Z + OVEN_Z)

	local base = oven:FindFirstChild("Base") :: Part?
	local dome = oven:FindFirstChild("Dome") :: Part?
	local chimney = oven:FindFirstChild("Chimney") :: Part?
	local opening = oven:FindFirstChild("Opening") :: Part?
	local fire = oven:FindFirstChild("Fire") :: Part?
	local trim = oven:FindFirstChild("Trim") :: Part?

	if base then
		base.Size = tier.baseSize
		base.Position = origin + Vector3.new(0, tier.baseSize.Y / 2, 0)
	end

	if dome then
		dome.Size = tier.domeSize
		dome.Position = origin + Vector3.new(0, tier.baseSize.Y + 0.6, 0)
	end

	if chimney then
		local domeCenterY = tier.baseSize.Y + 0.6
		chimney.Position = origin + Vector3.new(tier.baseSize.X * 0.2, domeCenterY + tier.domeSize.Y * 0.55, -tier.baseSize.Z * 0.17)
	end

	local frontZ = tier.baseSize.Z / 2 + 0.1
	if opening then
		opening.Position = origin + Vector3.new(0, 1.9, frontZ)
		local embers = opening:FindFirstChild("Embers") :: ParticleEmitter?
		if embers then
			embers.Rate = tier.embersRate
			embers.Enabled = tier.embersRate > 0
		end
	end

	if fire then
		fire.Size = tier.fireSize
		fire.Color = tier.fireColor
		fire.Position = origin + Vector3.new(0, 1.0, frontZ + 0.2)
		local fireLight = fire:FindFirstChild("FireLight") :: PointLight?
		if fireLight then
			fireLight.Brightness = tier.lightBrightness
			fireLight.Range = tier.lightRange
		end
	end

	if trim then
		trim.Size = Vector3.new(tier.baseSize.X + 0.2, 0.25, 0.2)
		trim.Position = origin + Vector3.new(0, tier.baseSize.Y - 0.15, frontZ)
		trim.Transparency = if tier.showTrim then 0 else 1
	end
end

------------------------------------------------------------------------------
-- Fonctions publiques (utilisées par TycoonServer)
------------------------------------------------------------------------------

-- Construit la parcelle complète (sol, bordures, four) autour de "center",
-- avec un four au niveau "level". Renvoie : la parcelle et le texte de l'enseigne.
function PlotBuilder.buildPlot(ownerName: string, plotName: string, center: Vector3, level: number): (Model, TextLabel)
	local half = PLOT_SIZE / 2

	local plot = Instance.new("Model")
	plot.Name = plotName

	-- Le sol de la parcelle + allée d'entrée en pierre.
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
		"Walkway",
		Vector3.new(6.4, 0.06, 15.0),
		center + Vector3.new(0, PLOT_TOP + 0.03, 8.2),
		Color3.fromRGB(205, 188, 162),
		Enum.Material.Cobblestone
	)

	-- Les bordures : mur arrière plus haut (cuisine), murs latéraux et entrée ouverte au sud.
	local wallY = PLOT_TOP + WALL_HEIGHT / 2
	local wallOffset = half - WALL_THICKNESS / 2
	local backWallHeight = 6.5
	local wallEW = Vector3.new(WALL_THICKNESS, WALL_HEIGHT, PLOT_SIZE - WALL_THICKNESS * 2)
	local entranceGap = 8
	local southSegLen = (PLOT_SIZE - entranceGap) / 2
	local southSegOffset = entranceGap / 2 + southSegLen / 2

	createPart(plot, "WallNorth", Vector3.new(PLOT_SIZE, backWallHeight, WALL_THICKNESS), center + Vector3.new(0, PLOT_TOP + backWallHeight / 2, -wallOffset), COLOR_WALL, Enum.Material.Brick)
	createPart(plot, "WallNorthCap", Vector3.new(PLOT_SIZE + 0.4, 0.35, WALL_THICKNESS + 0.4), center + Vector3.new(0, PLOT_TOP + backWallHeight + 0.17, -wallOffset), COLOR_FLOOR, Enum.Material.Concrete)

	local sideWalls = {
		{ name = "WallWest", size = wallEW, offset = Vector3.new(-wallOffset, wallY, 0) },
		{ name = "WallEast", size = wallEW, offset = Vector3.new(wallOffset, wallY, 0) },
		{ name = "WallSouthLeft", size = Vector3.new(southSegLen, WALL_HEIGHT, WALL_THICKNESS), offset = Vector3.new(-southSegOffset, wallY, wallOffset) },
		{ name = "WallSouthRight", size = Vector3.new(southSegLen, WALL_HEIGHT, WALL_THICKNESS), offset = Vector3.new(southSegOffset, wallY, wallOffset) },
	}
	for _, wall in sideWalls do
		createPart(plot, wall.name, wall.size, center + wall.offset, COLOR_WALL, Enum.Material.Brick)
	end

	-- Piliers d'angle avec chapiteaux.
	local corners = {
		Vector3.new(-wallOffset, 0, -wallOffset),
		Vector3.new(wallOffset, 0, -wallOffset),
		Vector3.new(-wallOffset, 0, wallOffset),
		Vector3.new(wallOffset, 0, wallOffset),
	}
	for i, c in corners do
		local h = if c.Z < 0 then backWallHeight + 0.5 else 2.6
		createPart(plot, "CornerPillar" .. i, Vector3.new(1.4, h, 1.4), center + Vector3.new(c.X, PLOT_TOP + h / 2, c.Z), COLOR_WALL, Enum.Material.Brick)
		createPart(plot, "CornerCap" .. i, Vector3.new(1.8, 0.35, 1.8), center + Vector3.new(c.X, PLOT_TOP + h + 0.17, c.Z), COLOR_FLOOR, Enum.Material.Concrete)
	end

	-- Pergola en bois au-dessus de la zone cuisine (fond de parcelle).
	local pergola = Instance.new("Model")
	pergola.Name = "Pergola"
	local beamColor = Color3.fromRGB(122, 78, 48)
	for _, px in { -14.5, 14.5 } do
		createPart(pergola, "Post", Vector3.new(0.8, 6.5, 0.8), center + Vector3.new(px, PLOT_TOP + 3.25, -2.0), beamColor, Enum.Material.Wood)
	end
	createPart(pergola, "FrontBeam", Vector3.new(30.2, 0.6, 0.8), center + Vector3.new(0, PLOT_TOP + 6.5, -2.0), beamColor, Enum.Material.Wood)
	for i = -3, 3 do
		createPart(pergola, "Rafter" .. i, Vector3.new(0.5, 0.45, 14.0), center + Vector3.new(i * 4.2, PLOT_TOP + 6.8, -8.8), beamColor, Enum.Material.Wood)
	end
	pergola.Parent = plot

	-- Arche d'entrée (piliers, lanternes, auvent italien, jardinières).
	local entranceX = entranceGap / 2 + 0.6
	for _, side in { -1, 1 } do
		local px = side * entranceX
		createPart(plot, "EntrancePillar" .. side, Vector3.new(1.2, 5.2, 1.2), center + Vector3.new(px, PLOT_TOP + 2.6, wallOffset), COLOR_WALL, Enum.Material.Brick)
		local lamp = createPart(plot, "EntranceLamp" .. side, Vector3.new(0.8, 0.8, 0.8), center + Vector3.new(px, PLOT_TOP + 5.6, wallOffset), Color3.fromRGB(255, 225, 150), Enum.Material.Neon)
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 210, 130)
		light.Brightness = 1.1
		light.Range = 14
		light.Parent = lamp

		-- Jardinière devant l'entrée.
		local planterX = side * (entranceGap / 2 + 3.2)
		createPart(plot, "PlanterBox" .. side, Vector3.new(3.0, 1.0, 1.4), center + Vector3.new(planterX, PLOT_TOP + 0.5, wallOffset + 1.1), COLOR_WALL, Enum.Material.Brick)
		createPart(plot, "PlanterBush" .. side, Vector3.new(2.4, 1.1, 1.0), center + Vector3.new(planterX, PLOT_TOP + 1.3, wallOffset + 1.1), Color3.fromRGB(72, 138, 64), Enum.Material.Grass)
	end
	local awningColors = {
		Color3.fromRGB(56, 142, 60), -- vert
		Color3.fromRGB(245, 240, 230), -- blanc
		Color3.fromRGB(205, 55, 45), -- rouge
	}
	local slatWidth = (entranceGap + 1.2) / 3
	for i, col in awningColors do
		local sx = (i - 2) * slatWidth
		createPart(plot, "Awning" .. i, Vector3.new(slatWidth, 0.35, 2.4), center + Vector3.new(sx, PLOT_TOP + 4.9, wallOffset + 0.5), col, Enum.Material.SmoothPlastic)
	end

	-- Comptoir de service détaillé (à droite).
	local counter = Instance.new("Model")
	counter.Name = "Counter"
	createPart(counter, "Base", Vector3.new(3.2, 3.0, 9.6), center + Vector3.new(10.5, PLOT_TOP + 1.5, -2.0), COLOR_WALL, Enum.Material.Brick)
	createPart(counter, "Top", Vector3.new(3.6, 0.35, 10.0), center + Vector3.new(10.5, PLOT_TOP + 3.17, -2.0), Color3.fromRGB(165, 110, 68), Enum.Material.WoodPlanks)
	createPart(counter, "RegisterBase", Vector3.new(1.4, 0.7, 1.4), center + Vector3.new(10.5, PLOT_TOP + 3.7, 1.2), Color3.fromRGB(65, 65, 72), Enum.Material.Metal)
	createPart(counter, "RegisterScreen", Vector3.new(0.2, 0.7, 1.0), center + Vector3.new(10.0, PLOT_TOP + 4.3, 1.2), Color3.fromRGB(110, 210, 235), Enum.Material.Neon)
	createPart(counter, "PizzaBox1", Vector3.new(1.8, 0.25, 1.8), center + Vector3.new(10.5, PLOT_TOP + 3.47, -4.4), Color3.fromRGB(235, 215, 185), Enum.Material.Cardboard)
	createPart(counter, "PizzaBox2", Vector3.new(1.8, 0.25, 1.8), center + Vector3.new(10.5, PLOT_TOP + 3.72, -4.4), Color3.fromRGB(235, 215, 185), Enum.Material.Cardboard)
	createPart(counter, "PizzaBox3", Vector3.new(1.8, 0.25, 1.8), center + Vector3.new(10.5, PLOT_TOP + 3.97, -4.4), Color3.fromRGB(235, 215, 185), Enum.Material.Cardboard)
	counter.Parent = plot

	-- Tas de bûches à côté du four (pour le feu de bois).
	local woodPile = Instance.new("Model")
	woodPile.Name = "WoodPile"
	local logColor = Color3.fromRGB(115, 74, 45)
	for row = 0, 1 do
		for col = 0, 2 - row do
			local lx = 6.2 + col * 0.65 + row * 0.32
			local ly = PLOT_TOP + 0.3 + row * 0.55
			createPart(woodPile, "Log", Vector3.new(0.55, 0.55, 2.2), center + Vector3.new(lx, ly, -10.2), logColor, Enum.Material.Wood)
		end
	end
	woodPile.Parent = plot

	-- Espace repas (2 tables bistrot avec chaises à dossier et bougies, à gauche).
	for idx, tz in { -5.0, 2.5 } do
		local tableModel = Instance.new("Model")
		tableModel.Name = "DiningTable" .. idx
		local tx = -10.0
		createPart(tableModel, "Leg", Vector3.new(0.5, 2.2, 0.5), center + Vector3.new(tx, PLOT_TOP + 1.1, tz), Color3.fromRGB(60, 48, 42), Enum.Material.Metal)
		createPart(tableModel, "TableTop", Vector3.new(3.2, 0.25, 3.2), center + Vector3.new(tx, PLOT_TOP + 2.32, tz), Color3.fromRGB(205, 55, 45), Enum.Material.Fabric)
		createPart(tableModel, "Candle", Vector3.new(0.3, 0.45, 0.3), center + Vector3.new(tx, PLOT_TOP + 2.67, tz), Color3.fromRGB(255, 235, 170), Enum.Material.Neon)
		for _, cz in { -2.2, 2.2 } do
			createPart(tableModel, "Seat", Vector3.new(1.3, 1.3, 1.3), center + Vector3.new(tx, PLOT_TOP + 0.65, tz + cz), Color3.fromRGB(150, 96, 58), Enum.Material.Wood)
			local backZ = if cz < 0 then cz - 0.55 else cz + 0.55
			createPart(tableModel, "Backrest", Vector3.new(1.3, 1.2, 0.2), center + Vector3.new(tx, PLOT_TOP + 1.8, tz + backZ), Color3.fromRGB(150, 96, 58), Enum.Material.Wood)
		end
		tableModel.Parent = plot
	end

	-- Le four à pizza (le collecteur d'argent).
	local signLabel = createOven(plot, center, ownerName, level)

	return plot, signLabel
end

-- Position où le joueur apparaît sur sa parcelle (devant le four).
function PlotBuilder.getSpawnPosition(center: Vector3): Vector3
	return center + Vector3.new(0, PLOT_TOP + 4, SPAWN_Z)
end

return PlotBuilder

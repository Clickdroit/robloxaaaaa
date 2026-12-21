--!strict
--[[
	PlotBuilder (module serveur)
	Construit le décor d'une parcelle : le sol, les bordures, le four à pizza,
	l'enseigne, le présentoir à pizzas et l'invitation à servir.
	Il ne décide de rien : l'argent et les achats sont gérés par TycoonServer.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local PlotBuilder = {}

-- Ce que le serveur doit garder pour mettre la parcelle à jour.
export type PlotVisuals = {
	signLabel: TextLabel, -- le texte de l'enseigne au-dessus du four
	prompt: ProximityPrompt, -- l'invitation "Servir" posée sur le four
	pizzas: { Model }, -- les pizzas du présentoir (Pizza1, Pizza2, Pizza3)
}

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
local COLOR_STAND = Color3.fromRGB(160, 112, 68) -- planches du présentoir
local COLOR_PIZZA = Color3.fromRGB(240, 150, 50) -- pâte cuite orange
local COLOR_PEPPERONI = Color3.fromRGB(190, 40, 30) -- pepperonis rouges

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

-- Présentoir : planche à droite du four (zone x de 4 à 13, z de -8 à -2).
local STAND_CENTER_X = 8.5
local STAND_CENTER_Z = -5
local STAND_WIDTH = 9
local STAND_DEPTH = 6
local STAND_TOP = 2.2 -- hauteur du dessus de la planche par rapport au sol de la parcelle
local STAND_THICKNESS = 0.4

-- Pizzas posées sur le présentoir (3 pour l'instant, 7 à l'étape 5).
local PIZZA_COUNT = Config.MAX_READY_PIZZAS
local PIZZA_RADIUS = 1.1
local PIZZA_THICKNESS = 0.4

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

-- Ce que buildPlot rend au serveur pour mettre le décor à jour.
export type PlotVisuals = {
	signLabel: TextLabel, -- le texte de l'enseigne
	prompt: ProximityPrompt, -- l'invitation « Servir » sur le four
	pizzas: { Model }, -- les pizzas du présentoir (cachées au départ)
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

-- Crée un disque plat (part de pizza ou pepperoni) posé à l'horizontale.
local function createDisc(
	parent: Instance,
	name: string,
	position: Vector3,
	diameter: number,
	thickness: number,
	color: Color3
): Part
	local part = createPart(
		parent,
		name,
		Vector3.new(thickness, diameter, diameter),
		position,
		color,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	-- Un cylindre Roblox est couché sur l'axe X : on le redresse pour qu'il soit plat.
	part.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
	part.CanCollide = false
	return part
end

-- Crée une pizza (une part plate orange + 3 petits pepperonis rouges), cachée au départ.
local function createPizza(parent: Instance, name: string, position: Vector3): Model
	local pizza = Instance.new("Model")
	pizza.Name = name

	createDisc(pizza, "Base", position, 1.4, 0.18, COLOR_PIZZA)

	local pepperoniSpots = {
		Vector3.new(-0.32, 0, -0.2),
		Vector3.new(0.28, 0, -0.28),
		Vector3.new(0.02, 0, 0.3),
	}
	for index, spot in pepperoniSpots do
		createDisc(
			pizza,
			"Pepperoni" .. index,
			position + Vector3.new(spot.X, 0.12, spot.Z),
			0.32,
			0.06,
			COLOR_PEPPERONI
		)
	end

	-- Cachée au départ : TycoonServer la rend visible quand elle est prête.
	for _, descendant in pizza:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Transparency = 1
		end
	end

	pizza.Parent = parent
	return pizza
end

-- Texte de l'enseigne au-dessus du four (à la création et à chaque amélioration).
function PlotBuilder.makeSignText(ownerName: string, level: number): string
	return string.format("Four de %s\nNiveau %d · Pizza %d €", ownerName, level, Config.getPizzaValue(level))
end

------------------------------------------------------------------------------
-- Présentoir et pizzas
------------------------------------------------------------------------------

-- Cache ou montre toutes les parties d'une pizza (Transparency = 0 ou 1).
function PlotBuilder.setPizzaVisible(pizza: Model, visible: boolean)
	local transparency = if visible then 0 else 1
	for _, item in pizza:GetDescendants() do
		if item:IsA("BasePart") then
			item.Transparency = transparency
		end
	end
end

-- Construit une pizza (une part plate orange + 3 pepperonis rouges), cachée.
local function createPizza(parent: Instance, name: string, position: Vector3): Model
	local pizza = Instance.new("Model")
	pizza.Name = name

	-- La pâte : un cylindre orange aplati, tourné pour être posé à plat.
	local base = createPart(
		pizza,
		"Base",
		Vector3.new(PIZZA_THICKNESS, PIZZA_RADIUS * 2, PIZZA_RADIUS * 2),
		position,
		COLOR_PIZZA,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Cylinder
	)
	base.CFrame = CFrame.new(position) * CFrame.fromEulerAnglesXYZ(0, 0, math.rad(90))
	base.CanCollide = false

	-- Trois pepperonis rouges posés sur la pâte.
	local pepperoniOffsets = {
		Vector3.new(0.5, 0.2, -0.4),
		Vector3.new(-0.4, 0.2, 0.5),
		Vector3.new(-0.2, 0.2, -0.5),
	}
	for index, offset in pepperoniOffsets do
		local pepperoni = createPart(
			pizza,
			"Pepperoni" .. index,
			Vector3.new(0.35, 0.35, 0.35),
			position + offset,
			COLOR_PEPPERONI,
			Enum.Material.SmoothPlastic,
			Enum.PartType.Ball
		)
		pepperoni.CanCollide = false
	end

	PlotBuilder.setPizzaVisible(pizza, false)
	pizza.Parent = parent
	return pizza
end

-- Construit le présentoir à droite du four et ses pizzas.
local function createDisplay(oven: Model, center: Vector3): { Model }
	-- La planche du présentoir.
	local plankPosition = Vector3.new(center.X + STAND_CENTER_X, PLOT_TOP + STAND_TOP, center.Z + STAND_CENTER_Z)
	local plank = createPart(
		oven,
		"DisplayStand",
		Vector3.new(STAND_WIDTH, STAND_THICKNESS, STAND_DEPTH),
		plankPosition,
		COLOR_STAND,
		Enum.Material.Wood
	)
	plank.CanCollide = false

	-- Quatre pieds sous la planche, pour qu'elle tienne debout.
	local legHeight = STAND_TOP - STAND_THICKNESS
	local legNumber = 0
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			legNumber += 1
			local leg = createPart(
				oven,
				"DisplayLeg" .. legNumber,
				Vector3.new(0.5, legHeight, 0.5),
				Vector3.new(
					plankPosition.X + sx * (STAND_WIDTH / 2 - 0.5),
					PLOT_TOP + legHeight / 2,
					plankPosition.Z + sz * (STAND_DEPTH / 2 - 0.5)
				),
				COLOR_STAND,
				Enum.Material.Wood
			)
			leg.CanCollide = false
		end
	end

	-- Les pizzas, alignées sur la planche (posées sur son dessus).
	local pizzas: { Model } = {}
	local topY = PLOT_TOP + STAND_TOP + STAND_THICKNESS / 2 + PIZZA_THICKNESS / 2
	for index = 1, PIZZA_COUNT do
		local x = plankPosition.X + (index - (PIZZA_COUNT + 1) / 2) * (PIZZA_RADIUS * 2)
		local position = Vector3.new(x, topY, plankPosition.Z)
		table.insert(pizzas, createPizza(oven, "Pizza" .. index, position))
	end

	return pizzas
end

------------------------------------------------------------------------------
-- Construction du four
------------------------------------------------------------------------------

-- Construit le four à pizza, son enseigne, son présentoir et l'invitation « Servir ».
-- "level" est le niveau de départ du four (affiché sur l'enseigne).
local function createOven(parent: Instance, center: Vector3, ownerName: string, level: number): PlotVisuals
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
	}

	local parts: { [string]: Part } = {}
	for _, spec in specs do
		local part = createPart(oven, spec.name, spec.size, origin + spec.offset, spec.color, spec.material, spec.shape)
		part.CanCollide = spec.collide ~= false
		parts[spec.name] = part
	end

	-- L'invitation « Servir », posée sur le corps du four (cachée au départ).
	-- Roblox l'affiche seul à l'écran (touche E, manette, bouton tactile).
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ServePrompt"
	prompt.ActionText = "Servir"
	prompt.ObjectText = "Pizza"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = parts.Base

	-- Le présentoir à droite du four et ses pizzas (cachées au départ).
	local pizzas = createDisplay(oven, center)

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

	return { signLabel = label, prompt = prompt, pizzas = pizzas }
end

------------------------------------------------------------------------------
-- Fonctions publiques (utilisées par TycoonServer)
------------------------------------------------------------------------------

-- Construit la parcelle complète (sol, bordures, four) autour de "center",
-- avec un four au niveau "level". Renvoie : la parcelle et ses éléments visuels.
function PlotBuilder.buildPlot(
	ownerName: string,
	plotName: string,
	center: Vector3,
	level: number
): (Model, PlotVisuals)
	local half = PLOT_SIZE / 2

	local plot = Instance.new("Model")
	plot.Name = plotName

	-- Le sol de la parcelle.
	createPart(
		plot,
		"Floor",
		Vector3.new(PLOT_SIZE, FLOOR_HEIGHT, PLOT_SIZE),
		center + Vector3.new(0, FLOOR_HEIGHT / 2, 0),
		COLOR_FLOOR,
		Enum.Material.Concrete
	)

	-- Les quatre bordures (des murets bas qui montrent les limites).
	local wallY = PLOT_TOP + WALL_HEIGHT / 2
	local wallOffset = half - WALL_THICKNESS / 2
	local wallNS = Vector3.new(PLOT_SIZE, WALL_HEIGHT, WALL_THICKNESS) -- murs nord et sud
	local wallEW = Vector3.new(WALL_THICKNESS, WALL_HEIGHT, PLOT_SIZE - WALL_THICKNESS * 2) -- murs ouest et est
	local walls = {
		{ name = "WallNorth", size = wallNS, offset = Vector3.new(0, wallY, -wallOffset) },
		{ name = "WallSouth", size = wallNS, offset = Vector3.new(0, wallY, wallOffset) },
		{ name = "WallWest", size = wallEW, offset = Vector3.new(-wallOffset, wallY, 0) },
		{ name = "WallEast", size = wallEW, offset = Vector3.new(wallOffset, wallY, 0) },
	}
	for _, wall in walls do
		createPart(plot, wall.name, wall.size, center + wall.offset, COLOR_WALL, Enum.Material.Brick)
	end

	-- Le four à pizza, son enseigne, son présentoir et l'invitation à servir.
	local visuals = createOven(plot, center, ownerName, level)

	return plot, visuals
end

-- Position où le joueur apparaît sur sa parcelle (devant le four).
function PlotBuilder.getSpawnPosition(center: Vector3): Vector3
	return center + Vector3.new(0, PLOT_TOP + 4, SPAWN_Z)
end

return PlotBuilder

--!strict
--[[
	PlotBuilder.Oven (module serveur)
	Construit le four à pizza napolitain, son présentoir et son enseigne,
	et applique les paliers visuels du four selon son niveau.
	Ne décide de rien : aucun gameplay ici.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local Common = require(script.Parent:WaitForChild("Common"))

local Oven = {}

local COLOR_ACCENT_BRICK = Common.COLOR_ACCENT_BRICK
local COLOR_STONE_TRIM = Common.COLOR_STONE_TRIM
local COLOR_WOOD_MED = Common.COLOR_WOOD_MED
local COLOR_WOOD_LIGHT = Common.COLOR_WOOD_LIGHT
local COLOR_OVEN = Common.COLOR_OVEN
local COLOR_OVEN_DARK = Common.COLOR_OVEN_DARK
local COLOR_PLINTH = Common.COLOR_PLINTH
local COLOR_OPENING = Common.COLOR_OPENING
local COLOR_FIRE = Common.COLOR_FIRE
local COLOR_TRIM_GOLD = Common.COLOR_TRIM_GOLD
local COLOR_BRONZE = Common.COLOR_BRONZE
local COLOR_SIGN = Common.COLOR_SIGN
local COLOR_SIGN_TEXT = Common.COLOR_SIGN_TEXT
local COLOR_STAND = Common.COLOR_STAND
local COLOR_PIZZA = Common.COLOR_PIZZA
local COLOR_PEPPERONI = Common.COLOR_PEPPERONI
local COLOR_IRON = Common.COLOR_IRON
local COLOR_WOOD_DARK = Common.COLOR_WOOD_DARK
local COLOR_NEON_CYAN = Common.COLOR_NEON_CYAN
local COLOR_NEON_WARM = Common.COLOR_NEON_WARM
local PLOT_TOP = Common.PLOT_TOP
local OVEN_Z = Common.OVEN_Z
local STAND_CENTER_X = Common.STAND_CENTER_X
local STAND_CENTER_Z = Common.STAND_CENTER_Z
local STAND_WIDTH = Common.STAND_WIDTH
local STAND_DEPTH = Common.STAND_DEPTH
local STAND_TOP = Common.STAND_TOP
local STAND_THICKNESS = Common.STAND_THICKNESS
local PIZZA_COUNT = Common.PIZZA_COUNT
local PIZZA_RADIUS = Common.PIZZA_RADIUS
local PIZZA_THICKNESS = Common.PIZZA_THICKNESS

-- Couleurs des pizzas du présentoir selon la commande (id → couleur de base / garniture).
local PIZZA_ORDER_LOOKS: { [string]: { base: Color3, topping: Color3 } } = {
	Margherita = { base = Color3.fromRGB(246, 190, 96), topping = Color3.fromRGB(250, 244, 226) },
	Pepperoni = { base = COLOR_PIZZA, topping = COLOR_PEPPERONI },
	Diavola = { base = Color3.fromRGB(232, 122, 46), topping = Color3.fromRGB(150, 24, 20) },
	QuattroFormaggi = { base = Color3.fromRGB(250, 214, 130), topping = Color3.fromRGB(255, 238, 176) },
	Calzone = { base = Color3.fromRGB(236, 178, 96), topping = Color3.fromRGB(214, 150, 70) },
	Tiramisu = { base = Color3.fromRGB(236, 214, 184), topping = Color3.fromRGB(110, 68, 44) },
}
local DEFAULT_PIZZA_LOOK = { base = COLOR_PIZZA, topping = COLOR_PEPPERONI }

-- Texte de l'enseigne au-dessus du four (à la création et à chaque amélioration).
-- Avec un Prestige (Rebirths > 0), l'enseigne affiche aussi le numéro de franchise.
function Oven.makeSignText(ownerName: string, upgrades: Common.Upgrades): string
	local title = string.format("Four de %s", ownerName)
	local rebirths = upgrades.rebirths or 0
	if rebirths > 0 then
		title = string.format("★ %s · Prestige %d ★", title, rebirths)
	end
	return string.format(
		"%s\nFour niv. %d · Pizza %d €\nComptoir niv. %d · 1 pizza / %s",
		title,
		upgrades.oven,
		Config.getPizzaValue(upgrades.oven),
		upgrades.counter,
		Config.formatInterval(Config.getPizzaIntervalTenths(upgrades.counter))
	)
end

function Oven.setPizzaVisible(pizza: Model, visible: boolean)
	local transparency = if visible then 0 else 1
	for _, item in pizza:GetDescendants() do
		if item:IsA("BasePart") then
			item.Transparency = transparency
		end
	end
end

-- Applique la couleur d'une commande à une pizza du présentoir (idempotent).
function Oven.setPizzaOrder(pizza: Model, orderId: string)
	local look = PIZZA_ORDER_LOOKS[orderId] or DEFAULT_PIZZA_LOOK
	local base = pizza:FindFirstChild("Base")
	if base and base:IsA("BasePart") then
		base.Color = look.base
	end
	for _, child in pizza:GetChildren() do
		if child:IsA("BasePart") and string.sub(child.Name, 1, 9) == "Pepperoni" then
			child.Color = look.topping
		end
	end
end

local function createPizza(parent: Instance, name: string, position: Vector3): Model
	local pizza = Instance.new("Model")
	pizza.Name = name
	local base = Common.createPart(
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
		Common.createPart(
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

	Oven.setPizzaVisible(pizza, false)
	pizza.Parent = parent
	return pizza
end

local function createDisplay(oven: Model, center: Vector3): ({ Model }, Part)
	local plankPosition = Vector3.new(center.X + STAND_CENTER_X, PLOT_TOP + STAND_TOP, center.Z + STAND_CENTER_Z)
	local stand = Common.createPart(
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
			Common.createPart(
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
	return pizzas, stand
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
function Oven.updateOvenLook(plotModel: Model, center: Vector3, ovenLevel: number)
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

	-- Skin d'enseigne débloqué par le Prestige (doré / néon), sinon style par défaut.
	local skin = tostring(oven:GetAttribute("SignSkin") or "")
	local signDome = oven:FindFirstChild("Dome")
	if signDome then
		local signBillboard = signDome:FindFirstChild("Sign")
		if signBillboard then
			local signLabel = signBillboard:FindFirstChild("Text")
			if signLabel and signLabel:IsA("TextLabel") then
				if skin == "neonSign" then
					signLabel.BackgroundColor3 = Color3.fromRGB(24, 14, 38)
					signLabel.TextColor3 = COLOR_NEON_CYAN
					signLabel.TextStrokeColor3 = COLOR_NEON_CYAN
					signLabel.TextStrokeTransparency = 0.3
				elseif skin == "goldSign" then
					signLabel.BackgroundColor3 = Color3.fromRGB(54, 38, 12)
					signLabel.TextColor3 = COLOR_TRIM_GOLD
					signLabel.TextStrokeColor3 = Color3.fromRGB(120, 82, 20)
					signLabel.TextStrokeTransparency = 0.4
				else
					signLabel.BackgroundColor3 = COLOR_SIGN
					signLabel.TextColor3 = COLOR_SIGN_TEXT
					signLabel.TextStrokeTransparency = 1
				end
			end
		end
	end

	-- Bandeau de base et corniche du four (suivent la taille du palier).
	local baseBand = oven:FindFirstChild("BaseBand") :: Part?
	if baseBand then
		baseBand.Size = Vector3.new(bx + 0.12, 0.3, bz + 0.12)
		baseBand.Position = origin + Vector3.new(0, 0.62, 0)
	end
	local baseCornice = oven:FindFirstChild("BaseCornice") :: Part?
	if baseCornice then
		baseCornice.Size = Vector3.new(bx + 0.34, 0.34, bz + 0.34)
		baseCornice.Position = origin + Vector3.new(0, by - 0.12, 0)
	end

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
			-- Le vacillement du feu lit cet attribut (voir la boucle en bas du module).
			fireLight:SetAttribute("BaseBrightness", tier.lightBrightness)
		end
	end

	-- Lueur du foyer derrière la flamme.
	local fireGlow = oven:FindFirstChild("FireGlow") :: Part?
	if fireGlow then
		fireGlow.Size = Vector3.new(tier.fireSize.X * 0.9, tier.fireSize.Y * 2.4, 0.4)
		fireGlow.Position = origin + Vector3.new(0, 1.18, frontZ + 0.06)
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

-- Construit le four à pizza complet et renvoie ses visuels (enseigne, invitations, présentoir, état).
function Oven.createOven(
	parent: Instance,
	center: Vector3,
	ownerName: string,
	upgrades: Common.Upgrades
): Common.PlotVisuals
	local oven = Instance.new("Model")
	oven.Name = "Oven"

	local origin = Vector3.new(center.X, PLOT_TOP, center.Z + OVEN_Z)

	-- Pièces principales requises par l'étape 4 (contrats de noms conservés).
	local base = Common.createPart(
		oven,
		"Base",
		Vector3.new(8.0, 4.6, 7.0),
		origin + Vector3.new(0, 2.3, 0),
		COLOR_OVEN,
		Enum.Material.Brick
	)
	local dome = Common.createPart(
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
	Common.createPart(
		oven,
		"Chimney",
		Vector3.new(1.4, 3.0, 1.4),
		origin + Vector3.new(1.6, 7.51, -1.2),
		COLOR_OVEN_DARK,
		Enum.Material.Brick
	)
	local opening = Common.createPart(
		oven,
		"Opening",
		Vector3.new(3.4, 2.4, 0.3),
		origin + Vector3.new(0, 1.9, 3.6),
		COLOR_OPENING,
		Enum.Material.SmoothPlastic,
		nil,
		false
	)
	local fire = Common.createPart(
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
		local trimPart = Common.createPart(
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

	-- Invitation « Cuisiner » sur le four : le serveur l'active quand une commande attend.
	local cookPrompt = Instance.new("ProximityPrompt")
	cookPrompt.Name = "CookPrompt"
	cookPrompt.ActionText = "Cuisiner"
	cookPrompt.ObjectText = "Pizza"
	cookPrompt.HoldDuration = 0
	cookPrompt.MaxActivationDistance = Config.OVEN_INTERACT_DISTANCE
	cookPrompt.RequiresLineOfSight = false
	cookPrompt.Enabled = false
	cookPrompt.Parent = base

	-- Présentoir (pizzas cuites) + invitation « Récupérer » posée dessus.
	local pizzas, displayStand = createDisplay(oven, center)
	local takePrompt = Instance.new("ProximityPrompt")
	takePrompt.Name = "TakePrompt"
	takePrompt.ActionText = "Récupérer"
	takePrompt.ObjectText = "Pizza"
	takePrompt.HoldDuration = 0
	takePrompt.MaxActivationDistance = Config.OVEN_INTERACT_DISTANCE
	takePrompt.RequiresLineOfSight = false
	takePrompt.Enabled = false
	takePrompt.Parent = displayStand

	-- Éléments architecturaux coordonnés du four.
	Common.createPart(
		oven,
		"Plinth",
		Vector3.new(8.5, 0.45, 7.5),
		origin + Vector3.new(0, 0.225, 0),
		COLOR_PLINTH,
		Enum.Material.Slate
	)
	Common.createPart(
		oven,
		"HearthLedge",
		Vector3.new(4.8, 0.32, 1.1),
		origin + Vector3.new(0, 0.62, 3.95),
		COLOR_STONE_TRIM,
		Enum.Material.Marble
	)
	Common.createPart(
		oven,
		"ArchLeft",
		Vector3.new(0.55, 2.7, 0.42),
		origin + Vector3.new(-1.95, 1.95, 3.66),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	Common.createPart(
		oven,
		"ArchRight",
		Vector3.new(0.55, 2.7, 0.42),
		origin + Vector3.new(1.95, 1.95, 3.66),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	Common.createPart(
		oven,
		"ArchTop",
		Vector3.new(4.45, 0.52, 0.48),
		origin + Vector3.new(0, 3.32, 3.66),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	Common.createPart(
		oven,
		"Keystone",
		Vector3.new(0.7, 0.72, 0.52),
		origin + Vector3.new(0, 3.45, 3.74),
		COLOR_ACCENT_BRICK,
		Enum.Material.Brick,
		nil,
		false
	)
	-- Bandeau de pierre à la base, corniche sous le dôme et lueur du foyer.
	Common.createPart(
		oven,
		"BaseBand",
		Vector3.new(8.12, 0.3, 7.12),
		origin + Vector3.new(0, 0.62, 0),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	Common.createPart(
		oven,
		"BaseCornice",
		Vector3.new(8.34, 0.34, 7.34),
		origin + Vector3.new(0, 4.48, 0),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	Common.createPart(
		oven,
		"FireGlow",
		Vector3.new(2.2, 1.4, 0.4),
		origin + Vector3.new(0, 1.18, 3.76),
		Color3.fromRGB(255, 128, 28),
		Enum.Material.Neon,
		nil,
		false
	).Transparency = 0.35
	-- Petites braises incandescentes sur le devant du foyer.
	for i, coalOffset in { Vector3.new(-0.9, 0.98, 3.95), Vector3.new(-0.3, 0.92, 4.0), Vector3.new(0.4, 0.96, 3.98), Vector3.new(1.0, 0.9, 3.92) } do
		Common.createPart(
			oven,
			"HearthCoal" .. i,
			Vector3.new(0.24, 0.2, 0.24),
			origin + coalOffset,
			Color3.fromRGB(255, 104, 24),
			Enum.Material.Neon,
			Enum.PartType.Ball,
			false
		)
	end
	Common.createPart(
		oven,
		"FireLog1",
		Vector3.new(0.28, 0.28, 1.8),
		origin + Vector3.new(-0.3, 0.9, 3.72),
		Color3.fromRGB(48, 32, 24),
		Enum.Material.Wood,
		Enum.PartType.Cylinder,
		false
	)
	Common.createPart(
		oven,
		"FireLog2",
		Vector3.new(0.28, 0.28, 1.8),
		origin + Vector3.new(0.3, 0.9, 3.72),
		Color3.fromRGB(48, 32, 24),
		Enum.Material.Wood,
		Enum.PartType.Cylinder,
		false
	)

	local domeBand = Common.createUprightCylinder(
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
	local crest = Common.createPartCF(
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

	Common.createPart(
		oven,
		"ChimneyFlue",
		Vector3.new(1.85, 0.75, 1.85),
		origin + Vector3.new(1.6, 6.46, -1.2),
		COLOR_STONE_TRIM,
		Enum.Material.Concrete,
		nil,
		false
	)
	local chimneyCap = Common.createPart(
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
		Common.createPart(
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
	Common.createPart(
		oven,
		"PeelHandle",
		Vector3.new(0.14, 3.2, 0.14),
		origin + Vector3.new(-4.28, 2.35, 1.3),
		COLOR_WOOD_MED,
		Enum.Material.Wood,
		nil,
		false
	)
	Common.createPart(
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
	local fireLight = Common.addPointLight(fire, "FireLight", Color3.fromRGB(255, 145, 45), 0.8, 8)
	fireLight:SetAttribute("BaseBrightness", 0.8)

	-- Chaleur du dôme : fines volutes lumineuses qui montent au-dessus du four.
	local domeHeat = Instance.new("ParticleEmitter")
	domeHeat.Name = "DomeHeat"
	domeHeat.Color = ColorSequence.new(Color3.fromRGB(255, 214, 160), Color3.fromRGB(255, 170, 96))
	domeHeat.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.65),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	domeHeat.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(1, 1.5),
	})
	domeHeat.Lifetime = NumberRange.new(0.9, 1.6)
	domeHeat.Speed = NumberRange.new(0.8, 1.5)
	domeHeat.Rate = 7
	domeHeat.LightEmission = 0.6
	domeHeat.SpreadAngle = Vector2.new(22, 22)
	domeHeat.Parent = dome

	-- Arche « RETRAIT DES PIZZAS » devant le présentoir (repère de pickup lisible).
	-- Hauteur libre de 5,8 studs sous le panneau : un avatar passe sans le traverser.
	local archZ = 4.6 -- par rapport à l'origine du four (z = center.Z - 1,4)
	for _, ax in { 5.4, 11.6 } do
		local post = Common.createPart(
			ooven,
			"PickupArchPost" .. (if ax < 8 then "W" else "E"),
			Vector3.new(0.26, 6.8, 0.26),
			origin + Vector3.new(ax, 3.4, archZ),
			COLOR_WOOD_DARK,
			Enum.Material.Wood,
			nil,
			false
		)
		post.CastShadow = true
		Common.createPart(
			ooven,
			"PickupArchFoot" .. (if ax < 8 then "W" else "E"),
			Vector3.new(0.5, 0.2, 0.5),
			origin + Vector3.new(ax, 0.1, archZ),
			COLOR_IRON,
			Enum.Material.Metal,
			nil,
			false
		)
	end
	local pickupBeam = Common.createPart(
		ooven,
		"PickupArchBeam",
		Vector3.new(6.8, 0.3, 0.32),
		origin + Vector3.new(8.5, 6.88, archZ),
		COLOR_WOOD_DARK,
		Enum.Material.Wood,
		nil,
		false
	)
	pickupBeam.CastShadow = true
	local pickupBoard = Common.createPart(
		ooven,
		"PickupSignBoard",
		Vector3.new(4.9, 0.92, 0.14),
		origin + Vector3.new(8.5, 6.28, archZ),
		COLOR_SIGN,
		Enum.Material.SmoothPlastic,
		nil,
		false
	)
	Common.addSurfaceText(
		pickupBoard,
		Enum.NormalId.Front,
		"RETRAIT DES PIZZAS",
		COLOR_SIGN,
		COLOR_SIGN_TEXT,
		Enum.Font.GothamBold,
		0.05
	)
	Common.addSurfaceText(
		pickupBoard,
		Enum.NormalId.Back,
		"RETRAIT DES PIZZAS",
		COLOR_SIGN,
		COLOR_SIGN_TEXT,
		Enum.Font.GothamBold,
		0.05
	)
	Common.addPointLight(pickupBoard, "PickupSignLight", Color3.fromRGB(255, 214, 150), 0.6, 9)
	for i = 0, 5 do
		Common.createPart(
			ooven,
			"PickupBulb" .. i,
			Vector3.new(0.2, 0.2, 0.2),
			origin + Vector3.new(5.9 + i * 1.04, 6.6, archZ + 0.12),
			COLOR_NEON_WARM,
			Enum.Material.Neon,
			Enum.PartType.Ball,
			false
		)
	end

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
	label.Text = Oven.makeSignText(ownerName, upgrades)
	label.Parent = billboard

	-- Bandeau d'état au-dessus de la bouche du four (cuisson, pizzas prêtes, commande).
	local statusBillboard = Instance.new("BillboardGui")
	statusBillboard.Name = "Status"
	statusBillboard.Size = UDim2.fromOffset(230, 38)
	statusBillboard.StudsOffset = Vector3.new(0, 3.6, 0)
	statusBillboard.AlwaysOnTop = true
	statusBillboard.MaxDistance = 80
	statusBillboard.Parent = fire

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "Text"
	statusLabel.Size = UDim2.fromScale(1, 1)
	statusLabel.BackgroundColor3 = COLOR_SIGN
	statusLabel.BackgroundTransparency = 0.12
	statusLabel.BorderSizePixel = 0
	statusLabel.TextColor3 = COLOR_SIGN_TEXT
	statusLabel.Font = Enum.Font.GothamBold
	statusLabel.TextScaled = true
	statusLabel.Text = "Aucune commande en attente"
	statusLabel.Parent = statusBillboard

	local statusCorner = Instance.new("UICorner")
	statusCorner.CornerRadius = UDim.new(0, 8)
	statusCorner.Parent = statusLabel

	oven.Parent = parent
	Oven.updateOvenLook(parent :: Model, center, upgrades.oven)

	return {
		signLabel = label,
		prompt = cookPrompt,
		cookPrompt = cookPrompt,
		takePrompt = takePrompt,
		cookAnchor = base,
		takeAnchor = displayStand,
		statusLabel = statusLabel,
		pizzas = pizzas,
	}
end

-- Vacillement doux de la lumière du feu sur toutes les parcelles (une seule boucle légère).
task.spawn(function()
	while true do
		task.wait(0.14)
		local plots = workspace:FindFirstChild("Plots")
		if plots then
			for _, plotModel in plots:GetChildren() do
				local oven = plotModel:FindFirstChild("Oven")
				if oven then
					local fire = oven:FindFirstChild("Fire")
					if fire then
						local light = fire:FindFirstChild("FireLight")
						if light and light:IsA("PointLight") then
							local baseBrightness = light:GetAttribute("BaseBrightness")
							if type(baseBrightness) == "number" then
								light.Brightness = baseBrightness * (0.88 + math.random() * 0.24)
							end
						end
					end
				end
			end
		end
	end
end)

return Oven

--!strict
--[[
	PlotBuilder.StartupSite (module serveur)
	Construit et rafraîchit le chantier d'une parcelle de nouveau joueur (refonte tycoon) :
	- terrain nu : sol de terre, marche d'accès, cônes de chantier (prepareGround, une fois) ;
	- panneau « CHANTIER » avec le contrat en cours (render) ;
	- repères interactifs des contrats « spots » : tas de gravats (clear_lot) et piquets (trace_slab) ;
	- boutons physiques (ProximityPrompt) des constructions du contrat actif : aperçu de la
	  fondation offerte (first_stone), panneaux « Construire » des murs, du four, du comptoir et
	  du présentoir (raise_walls, kitchen, open_service) ;
	- poste « Recruter » du Chef niveau 1 offert pendant open_service.

	Le module ne décide de rien : les règles, les récompenses, les prix et les validations sont
	dans ConstructionRules, ConstructionService et StartupService. Il renvoie les invitations
	créées ; l'appelant les branche et les suit via Lifecycle. Aucun bâtiment, four, comptoir,
	présentoir ni table n'est construit ici.
]]

local ServerStorage = game:GetService("ServerStorage")
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local Common = require(script.Parent:WaitForChild("Common"))
local Foundation = require(script.Parent:WaitForChild("Foundation"))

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
local COLOR_RUBBLE: { Color3 } = {
	Color3.fromRGB(148, 142, 134),
	Color3.fromRGB(124, 118, 110),
	Color3.fromRGB(164, 156, 144),
}
local COLOR_STAKE = Common.COLOR_WOOD_MED
local COLOR_STAKE_DARK = Common.COLOR_WOOD_DARK
local COLOR_STAKE_FLAG = Common.COLOR_ITALY_RED
local COLOR_PREVIEW = Color3.fromRGB(236, 196, 120)
local COLOR_BOARD = Common.COLOR_SIGN
local COLOR_BOARD_HEADER = Color3.fromRGB(255, 196, 96)
local COLOR_BOARD_TEXT = Common.COLOR_SIGN_TEXT
local COLOR_BUTTON = Color3.fromRGB(240, 142, 44)
local COLOR_BUTTON_FREE = Color3.fromRGB(86, 184, 96)
local COLOR_CHEF_HAT = Color3.fromRGB(250, 248, 242)

-- Positions relatives au centre de la parcelle.
local CONE_OFFSETS = { Vector3.new(-5.6, 0, 13.4), Vector3.new(5.6, 0, 13.4) }
local RUBBLE_OFFSETS = {
	Vector3.new(-7.5, 0, -5.5),
	Vector3.new(6.5, 0, -8.5),
	Vector3.new(-8.5, 0, 5.5),
	Vector3.new(8.5, 0, 6.0),
}
local STAKE_OFFSETS = {
	Vector3.new(-12.4, 0, 3.4),
	Vector3.new(12.4, 0, 3.4),
	Vector3.new(0, 0, -14.4),
}
local BOARD_OFFSET = Vector3.new(6.8, 0, 7.2)
local FOUNDATION_PROMPT_OFFSET =
	Vector3.new(0, Common.PLOT_TOP + 1.4, Foundation.SLAB_OFFSET.Z + Foundation.SLAB_SIZE.Z / 2 + 1.6)

-- Panneaux de construction (boutons physiques) : positions relatives au centre de la parcelle.
local BUILD_BUTTON_OFFSETS: { [string]: Vector3 } = {
	walls = Vector3.new(-9.2, 0, 4.9),
	oven = Vector3.new(-0.6, 0, -8.6),
	counter = Vector3.new(0.6, 0, -0.6),
	display = Vector3.new(3.6, 0, -5.4),
}
local CHEF_POST_OFFSET = Vector3.new(-1.4, 0, -2.6)

-- Bouton de construction affiché par le chantier (prix fixé par le serveur).
export type BuildButton = {
	id: string, -- identifiant du catalogue (ex. "walls")
	name: string,
	price: number, -- prix serveur affiché (0 = offerte)
}

-- Vue d'une parcelle chantier, calculée par StartupService à partir de l'état des contrats.
export type View = {
	ownerName: string,
	step: number, -- contrats validés (0 à total)
	total: number,
	allCompleted: boolean,
	activeId: string, -- identifiant du contrat actif ("" si terminé)
	title: string,
	description: string,
	kind: string, -- "spots", "build", "hire" ou "done"
	spotsKind: string, -- "rubble", "stake" ou ""
	spotsCount: number,
	spotsTouched: { [number]: boolean },
	spotsDone: number,
	freeConstruction: string?, -- construction offerte pendant le contrat actif (ex. "foundation")
	freeEmployee: string?, -- employé offert pendant le contrat actif (ex. "chef")
	foundationOwned: boolean,
	waiting: boolean, -- contrat actif sans interaction disponible
	buttons: { BuildButton }, -- constructions à construire pendant le contrat actif
}

-- Invitation créée par le rendu, à brancher par StartupService.
export type PromptSpec = {
	kind: string, -- "spot", "construction" ou "employee"
	contractId: string?,
	index: number?,
	constructionId: string?,
	employeeId: string?,
	prompt: ProximityPrompt,
	anchor: BasePart,
}

export type Visuals = {
	boardLabel: TextLabel,
	prompts: { PromptSpec },
}

-- Crée une invitation standard sur un repère ou un bouton.
local function makePrompt(
	anchor: BasePart,
	name: string,
	actionText: string,
	objectText: string,
	maxDistance: number?
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = maxDistance or ServerConfig.STARTUP_INTERACT_DISTANCE
	prompt.RequiresLineOfSight = false
	prompt.Enabled = true
	prompt.Parent = anchor
	return prompt
end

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

-- Tas de gravats interactif (contrat clear_lot) : pierres décoratives + invitation « Nettoyer ».
local function addRubble(
	parent: Instance,
	center: Vector3,
	offset: Vector3,
	index: number,
	contractId: string,
	prompts: { PromptSpec }
)
	local model = Instance.new("Model")
	model.Name = "Rubble" .. index
	local basePos = center + Vector3.new(offset.X, PLOT_TOP, offset.Z)

	local anchor = Common.createPart(
		model,
		"SpotAnchor",
		Vector3.new(0.6, 0.6, 0.6),
		basePos + Vector3.new(0, 0.9, 0),
		COLOR_RUBBLE[1],
		Enum.Material.SmoothPlastic
	)
	anchor.Transparency = 1

	local stones = {
		{ pos = Vector3.new(0, 0.35, 0), size = Vector3.new(1.7, 0.8, 1.5) },
		{ pos = Vector3.new(1.0, 0.25, 0.55), size = Vector3.new(1.0, 0.55, 0.9) },
		{ pos = Vector3.new(-0.9, 0.22, -0.4), size = Vector3.new(1.1, 0.5, 1.0) },
		{ pos = Vector3.new(0.35, 0.2, -1.05), size = Vector3.new(0.8, 0.45, 0.7) },
		{ pos = Vector3.new(-0.5, 0.18, 1.0), size = Vector3.new(0.7, 0.4, 0.6) },
	}
	for stoneIndex, stone in stones do
		local color = COLOR_RUBBLE[((index + stoneIndex) % #COLOR_RUBBLE) + 1]
		local shape = if stoneIndex % 2 == 0 then Enum.PartType.Ball else Enum.PartType.Block
		Common.createPart(
			model,
			"Stone" .. stoneIndex,
			stone.size,
			basePos + stone.pos,
			color,
			Enum.Material.Slate,
			shape,
			false,
			true
		)
	end

	local prompt = makePrompt(anchor, "CleanPrompt", "Nettoyer", "Gravats")
	table.insert(prompts, {
		kind = "spot",
		contractId = contractId,
		index = index,
		prompt = prompt,
		anchor = anchor,
	})
	model.Parent = parent
end

-- Piquet interactif (contrat trace_slab) : poteau en bois + invitation « Repérer ».
-- Un piquet déjà repéré garde son fanion rouge, sans invitation.
local function addStake(
	parent: Instance,
	center: Vector3,
	offset: Vector3,
	index: number,
	touched: boolean,
	contractId: string,
	prompts: { PromptSpec }
)
	local model = Instance.new("Model")
	model.Name = "Stake" .. index
	local basePos = center + Vector3.new(offset.X, PLOT_TOP, offset.Z)

	local anchor = Common.createPart(
		model,
		"SpotAnchor",
		Vector3.new(0.6, 0.6, 0.6),
		basePos + Vector3.new(0, 1.2, 0),
		COLOR_STAKE,
		Enum.Material.SmoothPlastic
	)
	anchor.Transparency = 1
	Common.createPart(
		model,
		"Post",
		Vector3.new(0.34, 2.1, 0.34),
		basePos + Vector3.new(0, 1.05, 0),
		COLOR_STAKE,
		Enum.Material.Wood,
		nil,
		false,
		true
	)
	Common.createPart(
		model,
		"Cap",
		Vector3.new(0.46, 0.16, 0.46),
		basePos + Vector3.new(0, 2.08, 0),
		COLOR_STAKE_DARK,
		Enum.Material.Wood
	)

	if touched then
		-- Piquet déjà repéré : fanion rouge planté sur le poteau.
		Common.createPart(
			model,
			"Flag",
			Vector3.new(0.78, 0.44, 0.08),
			basePos + Vector3.new(0.56, 1.74, 0),
			COLOR_STAKE_FLAG,
			Enum.Material.Fabric,
			nil,
			false,
			true
		)
	else
		local prompt = makePrompt(anchor, "StakePrompt", "Repérer", "Piquet")
		table.insert(prompts, {
			kind = "spot",
			contractId = contractId,
			index = index,
			prompt = prompt,
			anchor = anchor,
		})
	end
	model.Parent = parent
end

-- Aperçu de la fondation (contrat first_stone, offerte) : contour lumineux au sol,
-- piquets d'angle et invitation « Construire ».
local function addFoundationPreview(parent: Instance, center: Vector3, prompts: { PromptSpec })
	local model = Instance.new("Model")
	model.Name = "FoundationPreview"
	local size = Foundation.SLAB_SIZE
	local slabCenter = center + Foundation.SLAB_OFFSET
	local halfX = size.X / 2
	local halfZ = size.Z / 2
	local outlineY = PLOT_TOP + 0.07

	local anchor = Common.createPart(
		model,
		"BuildAnchor",
		Vector3.new(0.6, 0.6, 0.6),
		center + FOUNDATION_PROMPT_OFFSET,
		COLOR_PREVIEW,
		Enum.Material.SmoothPlastic
	)
	anchor.Transparency = 1

	local strips = {
		{
			name = "OutlineNorth",
			size = Vector3.new(size.X, 0.08, 0.34),
			pos = Vector3.new(slabCenter.X, outlineY, slabCenter.Z - halfZ),
		},
		{
			name = "OutlineSouth",
			size = Vector3.new(size.X, 0.08, 0.34),
			pos = Vector3.new(slabCenter.X, outlineY, slabCenter.Z + halfZ),
		},
		{
			name = "OutlineWest",
			size = Vector3.new(0.34, 0.08, size.Z - 0.34),
			pos = Vector3.new(slabCenter.X - halfX, outlineY, slabCenter.Z),
		},
		{
			name = "OutlineEast",
			size = Vector3.new(0.34, 0.08, size.Z - 0.34),
			pos = Vector3.new(slabCenter.X + halfX, outlineY, slabCenter.Z),
		},
	}
	for _, strip in strips do
		local part =
			Common.createPart(model, strip.name, strip.size, strip.pos, COLOR_PREVIEW, Enum.Material.SmoothPlastic)
		part.Transparency = 0.2
	end
	for _, corner in
		{
			{ name = "PegNW", x = -halfX, z = -halfZ },
			{ name = "PegNE", x = halfX, z = -halfZ },
			{ name = "PegSW", x = -halfX, z = halfZ },
			{ name = "PegSE", x = halfX, z = halfZ },
		}
	do
		Common.createPart(
			model,
			corner.name,
			Vector3.new(0.24, 1.1, 0.24),
			Vector3.new(slabCenter.X + corner.x, PLOT_TOP + 0.55, slabCenter.Z + corner.z),
			COLOR_STAKE_DARK,
			Enum.Material.Wood
		)
	end

	-- Même distance que la validation serveur des boutons de construction (ConstructionService).
	local prompt = makePrompt(
		anchor,
		"BuildFoundationPrompt",
		"Construire",
		"Fondation (offerte)",
		ServerConfig.CONSTRUCTION_INTERACT_DISTANCE
	)
	table.insert(prompts, {
		kind = "construction",
		contractId = nil,
		index = nil,
		constructionId = "foundation",
		employeeId = nil,
		prompt = prompt,
		anchor = anchor,
	})
	model.Parent = parent
end

-- Panneau de construction interactif (bouton physique) : pied, panneau avec le nom et le prix
-- serveur, gros bouton coloré et invitation « Construire ». L'identifiant est fixé par le
-- serveur dans l'invitation : le joueur ne choisit ni le prix ni la construction.
local function addConstructionButton(
	parent: Instance,
	center: Vector3,
	button: BuildButton,
	offset: Vector3,
	prompts: { PromptSpec }
)
	local model = Instance.new("Model")
	model.Name = "BuildButton_" .. button.id
	local basePos = center + Vector3.new(offset.X, PLOT_TOP, offset.Z)
	local priceText = if button.price > 0 then string.format("%d €", button.price) else "offerte"

	local anchor = Common.createPart(
		model,
		"BuildAnchor",
		Vector3.new(0.6, 0.6, 0.6),
		basePos + Vector3.new(0, 1.8, 0),
		COLOR_BUTTON,
		Enum.Material.SmoothPlastic
	)
	anchor.Transparency = 1
	Common.createPart(
		model,
		"Post",
		Vector3.new(0.22, 1.1, 0.22),
		basePos + Vector3.new(0, 0.55, 0),
		COLOR_STAKE_DARK,
		Enum.Material.Wood,
		nil,
		false,
		true
	)
	local panel = Common.createPart(
		model,
		"Panel",
		Vector3.new(2.5, 0.95, 0.16),
		basePos + Vector3.new(0, 1.5, 0),
		COLOR_BOARD,
		Enum.Material.WoodPlanks,
		nil,
		nil,
		true
	)
	local label = string.format("%s\n%s", button.name, priceText)
	Common.addSurfaceText(
		panel,
		Enum.NormalId.Front,
		label,
		COLOR_BOARD,
		COLOR_BOARD_HEADER,
		Enum.Font.GothamBold,
		0.05
	)
	Common.addSurfaceText(panel, Enum.NormalId.Back, label, COLOR_BOARD, COLOR_BOARD_HEADER, Enum.Font.GothamBold, 0.05)
	-- Gros bouton physique sur le dessus du panneau : vert si offert, orange sinon.
	Common.createPart(
		model,
		"Button",
		Vector3.new(0.72, 0.36, 0.72),
		basePos + Vector3.new(0, 2.14, 0),
		if button.price > 0 then COLOR_BUTTON else COLOR_BUTTON_FREE,
		Enum.Material.Neon,
		nil,
		nil,
		true
	)

	local prompt = makePrompt(
		anchor,
		"BuildPrompt",
		"Construire",
		string.format("%s · %s", button.name, priceText),
		ServerConfig.CONSTRUCTION_INTERACT_DISTANCE
	)
	table.insert(prompts, {
		kind = "construction",
		contractId = nil,
		index = nil,
		constructionId = button.id,
		employeeId = nil,
		prompt = prompt,
		anchor = anchor,
	})
	model.Parent = parent
end

-- Poste de recrutement du Chef (offert pendant open_service) : pupitre, toque blanche et
-- invitation « Recruter ».
local function addChefPost(parent: Instance, center: Vector3, prompts: { PromptSpec })
	local model = Instance.new("Model")
	model.Name = "ChefPost"
	local basePos = center + Vector3.new(CHEF_POST_OFFSET.X, PLOT_TOP, CHEF_POST_OFFSET.Z)

	local anchor = Common.createPart(
		model,
		"ChefAnchor",
		Vector3.new(0.6, 0.6, 0.6),
		basePos + Vector3.new(0, 1.8, 0),
		COLOR_BUTTON_FREE,
		Enum.Material.SmoothPlastic
	)
	anchor.Transparency = 1
	Common.createPart(
		model,
		"Post",
		Vector3.new(0.22, 1.1, 0.22),
		basePos + Vector3.new(0, 0.55, 0),
		COLOR_STAKE_DARK,
		Enum.Material.Wood,
		nil,
		false,
		true
	)
	local panel = Common.createPart(
		model,
		"Panel",
		Vector3.new(2.5, 0.95, 0.16),
		basePos + Vector3.new(0, 1.5, 0),
		COLOR_BOARD,
		Enum.Material.WoodPlanks,
		nil,
		nil,
		true
	)
	Common.addSurfaceText(
		panel,
		Enum.NormalId.Front,
		"CHEF\nOFFERT",
		COLOR_BOARD,
		COLOR_BOARD_HEADER,
		Enum.Font.GothamBold,
		0.05
	)
	Common.addSurfaceText(
		panel,
		Enum.NormalId.Back,
		"CHEF\nOFFERT",
		COLOR_BOARD,
		COLOR_BOARD_HEADER,
		Enum.Font.GothamBold,
		0.05
	)
	-- Toque blanche posée sur le pupitre.
	Common.createPart(
		model,
		"ToqueBand",
		Vector3.new(0.62, 0.18, 0.62),
		basePos + Vector3.new(0, 2.08, 0),
		COLOR_CHEF_HAT,
		Enum.Material.SmoothPlastic,
		nil,
		nil,
		true
	)
	Common.createPart(
		model,
		"Toque",
		Vector3.new(0.66, 0.46, 0.66),
		basePos + Vector3.new(0, 2.36, 0),
		COLOR_CHEF_HAT,
		Enum.Material.SmoothPlastic,
		Enum.PartType.Ball,
		nil,
		true
	)

	local prompt = makePrompt(
		anchor,
		"ChefPrompt",
		"Recruter",
		"Chef niveau 1 · offert",
		ServerConfig.CONSTRUCTION_INTERACT_DISTANCE
	)
	table.insert(prompts, {
		kind = "employee",
		contractId = nil,
		index = nil,
		constructionId = nil,
		employeeId = "chef",
		prompt = prompt,
		anchor = anchor,
	})
	model.Parent = parent
end

-- Construit le panneau « CHANTIER » (panneau en bois + affichage lisible de loin).
local function addBoard(parent: Instance, center: Vector3, view: View, boardText: string): TextLabel
	local basePos = center + BOARD_OFFSET + Vector3.new(0, PLOT_TOP, 0)
	local model = Instance.new("Model")
	model.Name = "SiteBoard"
	for _, x in { -2.5, 2.5 } do
		Common.createPart(
			model,
			"Post" .. (if x < 0 then "W" else "E"),
			Vector3.new(0.3, 3.4, 0.3),
			basePos + Vector3.new(x, 1.7, 0),
			COLOR_STAKE_DARK,
			Enum.Material.Wood,
			nil,
			false,
			true
		)
	end
	local panel = Common.createPart(
		model,
		"Panel",
		Vector3.new(6.4, 3.0, 0.24),
		basePos + Vector3.new(0, 4.4, 0),
		COLOR_BOARD,
		Enum.Material.WoodPlanks,
		nil,
		false,
		true
	)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Board"
	billboard.Size = UDim2.fromOffset(320, 140)
	billboard.StudsOffset = Vector3.new(0, 2.5, 0)
	billboard.MaxDistance = 80
	billboard.AlwaysOnTop = false
	billboard.Parent = panel

	local frame = Instance.new("Frame")
	frame.Name = "Card"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = COLOR_BOARD
	frame.BackgroundTransparency = 0.12
	frame.BorderSizePixel = 0
	frame.Parent = billboard
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = frame

	local function addLabel(name: string, height: number, y: number, color: Color3, scaled: boolean): TextLabel
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromOffset(10, y)
		label.Size = UDim2.new(1, -20, 0, height)
		label.Font = if name == "Header" then Enum.Font.GothamBold else Enum.Font.Gotham
		label.TextColor3 = color
		label.TextScaled = scaled
		label.TextWrapped = true
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.Parent = frame
		return label
	end

	local headerText = if view.allCompleted
		then "RESTAURANT · OUVERT"
		else string.format("CHANTIER · ÉTAPE %d/%d", math.min(view.step + 1, view.total), view.total)
	local header = addLabel("Header", 20, 8, COLOR_BOARD_HEADER, false)
	header.TextSize = 14
	header.Text = headerText
	local title = addLabel("Title", 32, 32, COLOR_BOARD_TEXT, true)
	title.Font = Enum.Font.GothamBold
	title.Text = view.title
	local body = addLabel("Body", 66, 68, COLOR_BOARD_TEXT, false)
	body.TextSize = 14
	body.TextYAlignment = Enum.TextYAlignment.Top
	body.Text = boardText

	model.Parent = parent
	return body
end

-- Texte du panneau pour le contrat en cours.
local function makeBoardText(view: View): string
	local active = view.activeId ~= ""
	if not active then
		return "Chantier terminé ! Le restaurant est ouvert : sers tes premiers clients."
	end
	if view.kind == "spots" then
		return string.format("%s\n(%d/%d)", view.description, view.spotsDone, view.spotsCount)
	end
	if view.freeConstruction == "foundation" and not view.foundationOwned then
		return string.format("%s\nFondation offerte : utilise le repère « Construire ».", view.description)
	end
	if view.freeEmployee == "chef" then
		return string.format("%s\nChef niveau 1 offert : utilise le panneau « Recruter ».", view.description)
	end
	if view.waiting then
		return string.format("%s\nNouvelles étapes du chantier bientôt disponibles.", view.description)
	end
	return string.format("%s\nUtilise les panneaux de construction.", view.description)
end

-- (Re)construit le contenu du chantier (panneau, repères, aperçu de fondation) selon la vue.
-- Le terrain (prepareGround) n'est créé qu'une fois ; le dossier StartupSite est recréé.
-- Renvoie le texte du panneau et les invitations à brancher côté serveur.
function StartupSite.render(plot: Model, center: Vector3, view: View): Visuals
	StartupSite.prepareGround(plot, center)

	local previous = plot:FindFirstChild("StartupSite")
	if previous then
		previous:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "StartupSite"

	local boardLabel = addBoard(folder, center, view, makeBoardText(view))

	local spotsFolder = Instance.new("Folder")
	spotsFolder.Name = "Spots"
	spotsFolder.Parent = folder

	local prompts: { PromptSpec } = {}
	if not view.allCompleted then
		if view.kind == "spots" then
			for index = 1, view.spotsCount do
				local touched = view.spotsTouched[index] == true
				if view.spotsKind == "rubble" then
					-- Gravats nettoyés : le tas disparaît.
					if not touched then
						local offset = RUBBLE_OFFSETS[((index - 1) % #RUBBLE_OFFSETS) + 1]
						addRubble(spotsFolder, center, offset, index, view.activeId, prompts)
					end
				elseif view.spotsKind == "stake" then
					local offset = STAKE_OFFSETS[((index - 1) % #STAKE_OFFSETS) + 1]
					addStake(spotsFolder, center, offset, index, touched, view.activeId, prompts)
				end
			end
		else
			-- Contrat « build » ou « hire » : boutons physiques des constructions du contrat actif.
			if view.freeConstruction == "foundation" and not view.foundationOwned then
				addFoundationPreview(spotsFolder, center, prompts)
			end
			for _, button in view.buttons do
				local offset = BUILD_BUTTON_OFFSETS[button.id]
				if button.id ~= "foundation" then
					if offset ~= nil then
						addConstructionButton(spotsFolder, center, button, offset, prompts)
					else
						-- Signal visible dans les journaux Studio : bouton manquant pour ce contrat.
						warn(string.format("Bouton de construction sans position : %s", button.id))
					end
				end
			end
			if view.freeEmployee == "chef" then
				addChefPost(spotsFolder, center, prompts)
			end
		end
	end

	folder.Parent = plot
	return { boardLabel = boardLabel, prompts = prompts }
end

return StartupSite

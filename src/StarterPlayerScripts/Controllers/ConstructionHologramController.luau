--!strict
--[[
	ConstructionHologramController (module client, purement visuel)
	Prévisualisation holographique des emplacements de construction d'une parcelle « startup » :
	- détecte l'emplacement le plus proche du joueur dans la zone de détection (un seul
	  hologramme visible à la fois) grâce aux règles pures HologramRules ;
	- clone le modèle 3D du catalogue (HologramTemplates) exactement à la position finale de
	  la construction et lui donne une apparence futuriste : cyan / bleu électrique,
	  transparence, contours lumineux (Highlight) et léger balayage vertical ;
	- affiche le nom, le prix (lu sur l'emplacement, « GRATUIT » s'il est nul, jamais de
	  symbole monétaire) et une information utile ;
	- actualise l'aperçu au déplacement et le fait disparaître hors de portée ou dès que
	  l'emplacement est débloqué (le serveur retire l'emplacement) ;
	- quand le joueur marche sur l'emplacement, envoie une simple demande de déblocage
	  (RequestSlotUnlock) avec l'identifiant de l'emplacement, avec un délai local par
	  emplacement. Le client ne fixe jamais un prix et ne modifie ni argent ni sauvegarde :
	  toutes les décisions restent au serveur.

	Une seule boucle (RenderStepped) limitée à un calcul toutes les ~0,1 s : aucun travail
	lourd en permanence, aucune création d'instance tant que l'emplacement sélectionné ne change
	pas.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")
local Config = require(Shared:WaitForChild("Config"))
local HologramRules = require(Shared:WaitForChild("HologramRules"))

local RequestSlotUnlock = Remotes:WaitForChild("RequestSlotUnlock") :: RemoteEvent

local ConstructionHologramController = {}

-- Réglages visuels de l'hologramme.
local COLOR_CYAN = Color3.fromRGB(36, 208, 255)
local COLOR_CYAN_LIGHT = Color3.fromRGB(150, 240, 255)
local COLOR_PANEL = Color3.fromRGB(8, 28, 44)
local COLOR_TEXT = Color3.fromRGB(220, 248, 255)
local COLOR_FREE = Color3.fromRGB(130, 255, 190)
local HOLOGRAM_TRANSPARENCY = 0.3
local DETECT_INTERVAL = 0.1 -- secondes entre deux sélections (boucle légère)
local REQUEST_COOLDOWN = 1.25 -- secondes entre deux demandes pour un même emplacement
local LABEL_HEIGHT = 2.2

type Hologram = {
	slotId: string,
	model: Model,
	anchor: Part,
	beam: Part,
	bboxTop: number,
	bboxBottom: number,
	center: Vector3,
}

local hologramFolder: Folder? = nil
local current: Hologram? = nil
local lastRequestAt: { [string]: number } = {}
local lastRefreshAt = 0

local function getHologramFolder(): Folder
	local folder = hologramFolder
	if folder and folder.Parent then
		return folder
	end
	local created = Instance.new("Folder")
	created.Name = "ClientHolograms"
	created.Parent = Workspace
	hologramFolder = created
	return created
end

local function getPlotModel(): Model?
	local plots = Workspace:FindFirstChild("Plots")
	if plots == nil then
		return nil
	end
	local plot = plots:FindFirstChild("Plot_" .. tostring(player.UserId))
	if plot and plot:IsA("Model") then
		return plot
	end
	return nil
end

local function getCharacterPosition(): Vector3?
	local character = player.Character
	if character == nil then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

-- Détruit l'hologramme affiché (changement d'emplacement, sortie de zone, déblocage).
local function clearHologram()
	local active = current
	current = nil
	if active ~= nil and active.model.Parent ~= nil then
		active.model:Destroy()
	end
end

-- Ajoute l'étiquette : nom de l'installation, prix (« GRATUIT » si nul) et information utile.
local function addLabel(anchor: Part, pad: any)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "HologramLabel"
	billboard.Size = UDim2.fromOffset(250, 86)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 70
	billboard.Parent = anchor

	local frame = Instance.new("Frame")
	frame.Name = "Panel"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = COLOR_PANEL
	frame.BackgroundTransparency = 0.25
	frame.BorderSizePixel = 0
	frame.Parent = billboard

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_CYAN
	stroke.Thickness = 1.6
	stroke.Transparency = 0.15
	stroke.Parent = frame

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromOffset(8, 4)
	title.Size = UDim2.new(1, -16, 0, 24)
	title.Font = Enum.Font.GothamBold
	title.TextSize = 18
	title.TextColor3 = COLOR_TEXT
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.Text = string.upper(tostring(pad.name))
	title.Parent = frame

	local priceLabel = Instance.new("TextLabel")
	priceLabel.Name = "Price"
	priceLabel.BackgroundTransparency = 1
	priceLabel.Position = UDim2.fromOffset(8, 28)
	priceLabel.Size = UDim2.new(1, -16, 0, 26)
	priceLabel.Font = Enum.Font.GothamBlack
	priceLabel.TextSize = 22
	priceLabel.TextXAlignment = Enum.TextXAlignment.Center

	local price: number? = nil
	local rawPrice = pad.price
	if typeof(rawPrice) == "number" then
		price = rawPrice
	end
	local priceText = HologramRules.formatPrice(price)
	priceLabel.Text = priceText
	priceLabel.TextColor3 = if price ~= nil and price > 0 then COLOR_CYAN_LIGHT else COLOR_FREE
	priceLabel.Parent = frame

	local infoLabel = Instance.new("TextLabel")
	infoLabel.Name = "Info"
	infoLabel.BackgroundTransparency = 1
	infoLabel.Position = UDim2.fromOffset(8, 56)
	infoLabel.Size = UDim2.new(1, -16, 0, 24)
	infoLabel.Font = Enum.Font.Gotham
	infoLabel.TextSize = 12
	infoLabel.TextColor3 = COLOR_TEXT
	infoLabel.TextWrapped = true
	infoLabel.TextXAlignment = Enum.TextXAlignment.Center
	infoLabel.Text = tostring(pad.info or "")
	infoLabel.Parent = frame

	-- Le panneau est porté par une pièce invisible fixe au-dessus du modèle.
	anchor.Position = anchor.Position + Vector3.new(0, LABEL_HEIGHT, 0)
end

-- Construit l'hologramme d'un emplacement : clone du modèle final, apparence cyan
-- translucide, contours lumineux et balayage vertical.
local function buildHologram(pad: any): Hologram?
	local slotId = tostring(pad.id)
	if Config.ConstructionSlots.get(slotId) == nil then
		return nil
	end
	local templates = ReplicatedStorage:FindFirstChild("HologramTemplates")
	if templates == nil then
		return nil
	end
	local template = templates:FindFirstChild(slotId)
	if template == nil or not template:IsA("Model") then
		return nil
	end

	local clone = template:Clone()
	clone.Name = "Hologram_" .. slotId
	local pivot = clone.WorldPivot
	local rawCenter = pad.plotCenter
	local center: Vector3
	if typeof(rawCenter) == "Vector3" then
		center = rawCenter
	else
		center = Vector3.new(pad.x, 0, pad.z)
	end
	-- Le modèle d'aperçu est construit autour de l'origine (centre de parcelle) : on le
	-- translate exactement au centre de la parcelle pour qu'il se superpose à la
	-- construction finale (même position, mêmes dimensions).
	clone.WorldPivot = CFrame.new()
	if pivot ~= CFrame.new() then
		clone.WorldPivot = pivot
	end
	clone:PivotTo(CFrame.new(center))

	-- 1. Apparence holographique + mesure de l'emprise pour le balayage et l'étiquette.
	local minY, maxY = math.huge, -math.huge
	local minX, maxX = math.huge, -math.huge
	local minZ, maxZ = math.huge, -math.huge
	local count = 0
	for _, descendant in clone:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
			descendant.CastShadow = false
			descendant.Material = Enum.Material.ForceField
			descendant.Color = COLOR_CYAN
			descendant.Transparency = HOLOGRAM_TRANSPARENCY
			local position = descendant.Position
			local half = descendant.Size / 2
			local extent = math.max(half.X, half.Y, half.Z)
			minY = math.min(minY, position.Y - half.Y)
			maxY = math.max(maxY, position.Y + half.Y)
			minX = math.min(minX, position.X - extent)
			maxX = math.max(maxX, position.X + extent)
			minZ = math.min(minZ, position.Z - extent)
			maxZ = math.max(maxZ, position.Z + extent)
			count += 1
		end
	end
	if count == 0 then
		clone:Destroy()
		return nil
	end

	-- 2. Contours lumineux (Highlight cyan autour du modèle).
	local highlight = Instance.new("Highlight")
	highlight.Name = "HologramOutline"
	highlight.FillColor = COLOR_CYAN
	highlight.FillTransparency = 0.78
	highlight.OutlineColor = COLOR_CYAN_LIGHT
	highlight.OutlineTransparency = 0.08
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = clone

	-- 3. Balayage vertical : fine lame lumineuse qui monte et descend le long du modèle.
	local width = math.max(2, maxX - minX + 1)
	local depth = math.max(2, maxZ - minZ + 1)
	local beam = Instance.new("Part")
	beam.Name = "ScanBeam"
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanTouch = false
	beam.CanQuery = false
	beam.CastShadow = false
	beam.Massless = true
	beam.Size = Vector3.new(width, 0.14, depth)
	beam.Material = Enum.Material.Neon
	beam.Color = COLOR_CYAN_LIGHT
	beam.Transparency = 0.35
	local centerX = (minX + maxX) / 2
	local centerZ = (minZ + maxZ) / 2
	local bottom = Vector3.new(centerX, minY + 0.15, centerZ)
	local top = Vector3.new(centerX, maxY, centerZ)
	beam.Position = bottom
	beam.Parent = clone
	TweenService
		:Create(
			beam,
			TweenInfo.new(1.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
			{ Position = top }
		)
		:Play()

	-- 4. Étiquette au-dessus du modèle (pièce invisible, sans collision ni requête).
	local anchor = Instance.new("Part")
	anchor.Name = "LabelAnchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.CastShadow = false
	anchor.Massless = true
	anchor.Transparency = 1
	anchor.Size = Vector3.new(0.2, 0.2, 0.2)
	anchor.Position = Vector3.new(centerX, maxY + 0.4, centerZ)
	anchor.Parent = clone
	addLabel(anchor, pad)

	clone.Parent = getHologramFolder()
	return {
		slotId = slotId,
		model = clone,
		anchor = anchor,
		beam = beam,
		bboxTop = maxY,
		bboxBottom = minY,
		center = Vector3.new(centerX, minY, centerZ),
	}
end

-- Lit les emplacements encore visibles sur la parcelle du joueur (dossier SlotPads).
local function readPads(plotModel: Model): { HologramRules.Pad }
	local pads: { HologramRules.Pad } = {}
	local folder = plotModel:FindFirstChild("SlotPads")
	if folder == nil then
		return pads
	end
	for _, child in folder:GetChildren() do
		if child:IsA("BasePart") then
			local slotId = child:GetAttribute("SlotId")
			if type(slotId) == "string" then
				local radiusRaw = child:GetAttribute("Radius")
				local priceRaw = child:GetAttribute("Price")
				local nameRaw = child:GetAttribute("Name")
				local infoRaw = child:GetAttribute("Info")
				local centerRaw = child:GetAttribute("PlotCenter")
				local floorRaw = child:GetAttribute("FloorY")
				local position = child.Position
				table.insert(pads, {
					id = slotId,
					x = position.X,
					z = position.Z,
					floorY = if typeof(floorRaw) == "number" then floorRaw else position.Y,
					radius = if typeof(radiusRaw) == "number" then radiusRaw else 1.5,
					price = if typeof(priceRaw) == "number" then priceRaw else nil,
					name = if type(nameRaw) == "string" then nameRaw else nil,
					info = if type(infoRaw) == "string" then infoRaw else nil,
					plotCenter = if typeof(centerRaw) == "Vector3" then centerRaw else nil,
				})
			end
		end
	end
	return pads
end

-- Un tic de la boucle : sélectionne l'emplacement le plus proche, met à jour l'hologramme
-- (un seul visible) et envoie une demande de déblocage si le joueur marche sur l'emplacement.
local function refresh(now: number)
	local plotModel = getPlotModel()
	if plotModel == nil then
		clearHologram()
		return
	end
	local position = getCharacterPosition()
	if position == nil then
		clearHologram()
		return
	end
	local pads = readPads(plotModel)
	-- La hauteur est vérifiée par le même prédicat pur que le serveur : l'emplacement n'est
	-- « à débloquer » que si le joueur est dessus, debout sur le sol (pas sur le toit).
	local evaluation = HologramRules.evaluate(
		position.X,
		position.Z,
		pads,
		Config.ConstructionSlots.DETECT_RANGE,
		position.Y,
		Config.ConstructionSlots.isWithinVerticalTolerance
	)
	local visible = evaluation.visible
	if visible == nil then
		clearHologram()
		return
	end
	local visibleId = tostring(visible.id)
	local active = current
	if active ~= nil and active.slotId ~= visibleId then
		clearHologram()
		active = nil
	end
	if current == nil then
		local built = buildHologram(visible :: any)
		if built == nil then
			return
		end
		current = built
	end

	-- Déblocage : le joueur se tient sur l'emplacement affiché, à la bonne hauteur (debout
	-- sur le sol, pas sur le toit). Le client envoie seulement l'identifiant (jamais de prix)
	-- avec un délai local par emplacement ; le serveur revérifie tout (propriétaire,
	-- distance horizontale et verticale, prérequis, Prestige, solde).
	local unlocking = evaluation.unlocking
	if unlocking ~= nil and tostring(unlocking.id) == visibleId then
		local lastRequest = lastRequestAt[visibleId]
		if lastRequest == nil or now - lastRequest >= REQUEST_COOLDOWN then
			lastRequestAt[visibleId] = now
			RequestSlotUnlock:FireServer(visibleId)
		end
	end
end

-- Démarre la surveillance (une seule boucle légère, limitée à ~10 Hz).
function ConstructionHologramController.init()
	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		if now - lastRefreshAt < DETECT_INTERVAL then
			return
		end
		lastRefreshAt = now
		local ok, err = pcall(refresh, now)
		if not ok then
			warn("ConstructionHologramController : " .. tostring(err))
		end
	end)
end

return ConstructionHologramController

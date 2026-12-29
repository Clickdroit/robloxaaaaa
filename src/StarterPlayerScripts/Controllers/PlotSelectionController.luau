--!strict
--[[
	PlotSelectionController (module client)
	Affiche l'aperçu visuel en grille 2x4 des 8 emplacements de la ville :
	- identifie clairement les terrains libres et les terrains occupés (nom du propriétaire) ;
	- autorise la sélection uniquement sur un terrain libre (RequestPlotSelect) ;
	- affiche la position dans la file d'attente lorsque les 8 emplacements sont pris ;
	- se ferme automatiquement dès que le serveur confirme l'attribution ("assigned").
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")
local Config = require(Shared:WaitForChild("Config"))

local PlotSelectionState = Remotes:WaitForChild("PlotSelectionState") :: RemoteEvent
local RequestPlotSelect = Remotes:WaitForChild("RequestPlotSelect") :: RemoteEvent

local PlotSelectionController = {}

type SlotPayload = {
	slot: number,
	available: boolean,
	ownerName: string?,
}

type SelectionPayload = {
	mode: string, -- "select" | "waiting" | "assigned"
	assignedSlot: number?,
	slots: { SlotPayload },
	queuePosition: number?,
	queueCount: number?,
	notice: string?,
}

type SlotCard = {
	button: TextButton,
	stroke: UIStroke,
	statusLabel: TextLabel,
	ownerLabel: TextLabel,
}

local COLOR_BG = Color3.fromRGB(22, 24, 30)
local COLOR_PANEL = Color3.fromRGB(32, 35, 44)
local COLOR_FREE_BG = Color3.fromRGB(34, 72, 54)
local COLOR_FREE_STROKE = Color3.fromRGB(82, 214, 140)
local COLOR_TAKEN_BG = Color3.fromRGB(58, 40, 44)
local COLOR_TAKEN_STROKE = Color3.fromRGB(164, 78, 84)
local COLOR_AVENUE = Color3.fromRGB(54, 58, 68)
local COLOR_TITLE = Color3.fromRGB(255, 214, 120)
local COLOR_TEXT = Color3.fromRGB(240, 242, 248)
local COLOR_MUTED = Color3.fromRGB(178, 184, 198)

local started = false
local overlay: Frame? = nil
local subtitleLabel: TextLabel? = nil
local noticeLabel: TextLabel? = nil
local cardsBySlot: { [number]: SlotCard } = {}
local currentMode = "select"
local lastSelectAt = 0

local function addCorner(parent: GuiObject, radius: number)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = parent
end

local function createSlotCard(parent: Instance, slot: number, streetShort: string): SlotCard
	local button = Instance.new("TextButton")
	button.Name = "Slot_" .. tostring(slot)
	button.AutoButtonColor = false
	button.BackgroundColor3 = COLOR_FREE_BG
	button.BorderSizePixel = 0
	button.Text = ""
	button.LayoutOrder = slot
	button.Parent = parent
	addCorner(button, 10)

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Color = COLOR_FREE_STROKE
	stroke.Parent = button

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 8)
	pad.PaddingBottom = UDim.new(0, 8)
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.Parent = button

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, 0, 0, 22)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.BuilderSansBold
	title.TextSize = 15
	title.TextColor3 = COLOR_TEXT
	title.Text = "Terrain " .. tostring(slot)
	title.Parent = button

	local street = Instance.new("TextLabel")
	street.Name = "Street"
	street.Position = UDim2.fromOffset(0, 22)
	street.Size = UDim2.new(1, 0, 0, 16)
	street.BackgroundTransparency = 1
	street.Font = Enum.Font.BuilderSans
	street.TextSize = 11
	street.TextColor3 = COLOR_MUTED
	street.Text = streetShort
	street.Parent = button

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "Status"
	statusLabel.Position = UDim2.fromOffset(0, 44)
	statusLabel.Size = UDim2.new(1, 0, 0, 20)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = Enum.Font.BuilderSansBold
	statusLabel.TextSize = 13
	statusLabel.TextColor3 = COLOR_FREE_STROKE
	statusLabel.Text = "LIBRE"
	statusLabel.Parent = button

	local ownerLabel = Instance.new("TextLabel")
	ownerLabel.Name = "Owner"
	ownerLabel.Position = UDim2.fromOffset(0, 64)
	ownerLabel.Size = UDim2.new(1, 0, 0, 18)
	ownerLabel.BackgroundTransparency = 1
	ownerLabel.Font = Enum.Font.BuilderSans
	ownerLabel.TextSize = 12
	ownerLabel.TextColor3 = COLOR_TEXT
	ownerLabel.TextTruncate = Enum.TextTruncate.AtEnd
	ownerLabel.Text = "Cliquer pour choisir"
	ownerLabel.Parent = button

	button.Activated:Connect(function()
		if currentMode ~= "select" then
			return
		end
		local now = os.clock()
		if now - lastSelectAt < 0.5 then
			return
		end
		lastSelectAt = now
		RequestPlotSelect:FireServer(slot)
	end)

	return {
		button = button,
		stroke = stroke,
		statusLabel = statusLabel,
		ownerLabel = ownerLabel,
	}
end

local function buildUi(hud: ScreenGui)
	local root = Instance.new("Frame")
	root.Name = "PlotSelectionOverlay"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(10, 12, 16)
	root.BackgroundTransparency = 0.35
	root.Visible = false
	root.ZIndex = 40
	root.Parent = hud
	overlay = root

	local modal = Instance.new("Frame")
	modal.Name = "Modal"
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.fromScale(0.5, 0.5)
	modal.Size = UDim2.new(0.92, 0, 0, 390)
	modal.BackgroundColor3 = COLOR_BG
	modal.BorderSizePixel = 0
	modal.ZIndex = 41
	modal.Parent = root
	addCorner(modal, 14)

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(640, 420)
	sizeConstraint.Parent = modal

	local modalStroke = Instance.new("UIStroke")
	modalStroke.Thickness = 2
	modalStroke.Color = Color3.fromRGB(64, 70, 86)
	modalStroke.Parent = modal

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 16)
	pad.PaddingBottom = UDim.new(0, 16)
	pad.PaddingLeft = UDim.new(0, 18)
	pad.PaddingRight = UDim.new(0, 18)
	pad.Parent = modal

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, 0, 0, 28)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.BuilderSansBold
	title.TextSize = 20
	title.TextColor3 = COLOR_TITLE
	title.Text = "Choisis ton terrain en ville"
	title.ZIndex = 42
	title.Parent = modal

	local sub = Instance.new("TextLabel")
	sub.Name = "Subtitle"
	sub.Position = UDim2.fromOffset(0, 30)
	sub.Size = UDim2.new(1, 0, 0, 20)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.BuilderSans
	sub.TextSize = 13
	sub.TextColor3 = COLOR_MUTED
	sub.Text = "Sélectionne un emplacement libre pour installer ta pizzeria"
	sub.ZIndex = 42
	sub.Parent = modal
	subtitleLabel = sub

	local mapContainer = Instance.new("Frame")
	mapContainer.Name = "CityGrid"
	mapContainer.Position = UDim2.fromOffset(0, 60)
	mapContainer.Size = UDim2.new(1, 0, 0, 250)
	mapContainer.BackgroundColor3 = COLOR_PANEL
	mapContainer.BorderSizePixel = 0
	mapContainer.ZIndex = 42
	mapContainer.Parent = modal
	addCorner(mapContainer, 10)

	local mapPad = Instance.new("UIPadding")
	mapPad.PaddingTop = UDim.new(0, 10)
	mapPad.PaddingBottom = UDim.new(0, 10)
	mapPad.PaddingLeft = UDim.new(0, 10)
	mapPad.PaddingRight = UDim.new(0, 10)
	mapPad.Parent = mapContainer

	local row1 = Instance.new("Frame")
	row1.Name = "RowNorth"
	row1.Size = UDim2.new(1, 0, 0, 96)
	row1.BackgroundTransparency = 1
	row1.ZIndex = 43
	row1.Parent = mapContainer

	local grid1 = Instance.new("UIGridLayout")
	grid1.CellSize = UDim2.new(0.25, -6, 1, 0)
	grid1.CellPadding = UDim2.fromOffset(8, 0)
	grid1.Parent = row1

	for slot = 1, 4 do
		cardsBySlot[slot] = createSlotCard(row1, slot, "Av. Centrale (Nord)")
	end

	local avenue = Instance.new("Frame")
	avenue.Name = "MainAvenue"
	avenue.Position = UDim2.fromOffset(0, 104)
	avenue.Size = UDim2.new(1, 0, 0, 24)
	avenue.BackgroundColor3 = COLOR_AVENUE
	avenue.BorderSizePixel = 0
	avenue.ZIndex = 43
	avenue.Parent = mapContainer
	addCorner(avenue, 6)

	local avenueLabel = Instance.new("TextLabel")
	avenueLabel.Size = UDim2.fromScale(1, 1)
	avenueLabel.BackgroundTransparency = 1
	avenueLabel.Font = Enum.Font.BuilderSansBold
	avenueLabel.TextSize = 11
	avenueLabel.TextColor3 = COLOR_MUTED
	avenueLabel.Text = "━━  AVENUE CENTRALE & PLACE DE LA VILLE  ━━"
	avenueLabel.ZIndex = 44
	avenueLabel.Parent = avenue

	local row2 = Instance.new("Frame")
	row2.Name = "RowSouth"
	row2.Position = UDim2.fromOffset(0, 136)
	row2.Size = UDim2.new(1, 0, 0, 96)
	row2.BackgroundTransparency = 1
	row2.ZIndex = 43
	row2.Parent = mapContainer

	local grid2 = Instance.new("UIGridLayout")
	grid2.CellSize = UDim2.new(0.25, -6, 1, 0)
	grid2.CellPadding = UDim2.fromOffset(8, 0)
	grid2.Parent = row2

	for slot = 5, Config.MAX_PLOTS do
		cardsBySlot[slot] = createSlotCard(row2, slot, "Boul. du Sud")
	end

	local notice = Instance.new("TextLabel")
	notice.Name = "Notice"
	notice.Position = UDim2.fromOffset(0, 322)
	notice.Size = UDim2.new(1, 0, 0, 28)
	notice.BackgroundTransparency = 1
	notice.Font = Enum.Font.BuilderSansBold
	notice.TextSize = 13
	notice.TextColor3 = COLOR_TITLE
	notice.Text = ""
	notice.ZIndex = 42
	notice.Parent = modal
	noticeLabel = notice
end

local function applyState(payload: SelectionPayload)
	if not overlay then
		return
	end
	currentMode = payload.mode or "select"
	if currentMode == "assigned" then
		overlay.Visible = false
		return
	end

	overlay.Visible = true
	if subtitleLabel then
		if currentMode == "waiting" then
			local pos = payload.queuePosition or 1
			local total = payload.queueCount or pos
			subtitleLabel.Text = string.format(
				"Tous les terrains sont occupés. File d'attente : #%d sur %d",
				pos,
				total
			)
		else
			subtitleLabel.Text = "Sélectionne un emplacement libre pour installer ta pizzeria"
		end
	end

	if noticeLabel then
		noticeLabel.Text = payload.notice or ""
	end

	for _, slotInfo in payload.slots do
		local card = cardsBySlot[slotInfo.slot]
		if card then
			local free = slotInfo.available == true
			local selectable = free and currentMode == "select"
			card.button.Active = selectable
			if free then
				card.button.BackgroundColor3 = COLOR_FREE_BG
				card.stroke.Color = COLOR_FREE_STROKE
				card.statusLabel.TextColor3 = COLOR_FREE_STROKE
				card.statusLabel.Text = "LIBRE"
				card.ownerLabel.Text = if selectable then "Cliquer pour choisir" else "En file d'attente"
			else
				card.button.BackgroundColor3 = COLOR_TAKEN_BG
				card.stroke.Color = COLOR_TAKEN_STROKE
				card.statusLabel.TextColor3 = COLOR_TAKEN_STROKE
				card.statusLabel.Text = "OCCUPÉ"
				card.ownerLabel.Text = slotInfo.ownerName or "Autre joueur"
			end
		end
	end
end

function PlotSelectionController.init(hud: ScreenGui)
	if started then
		return
	end
	started = true
	buildUi(hud)
	PlotSelectionState.OnClientEvent:Connect(function(payload: SelectionPayload)
		applyState(payload)
	end)
end

return PlotSelectionController

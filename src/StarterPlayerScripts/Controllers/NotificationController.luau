--!strict
--[[
	NotificationController (module client)
	Affiche des bannières (toasts) empilées en haut de l'écran pour les événements :
	« Pizza prête ! », « Client VIP arrivé ! », « Pas assez d'argent »...
	Chaque bannière apparaît avec un léger fondu, reste un peu puis s'efface.
	Les animations passent par TweenService et task.delay, et les instances
	temporaires sont nettoyées avec Debris : le thread principal n'est jamais bloqué.
	Aussi : alertes de rétention (quête terminée, récompense quotidienne disponible).
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local NotificationController = {}

export type NotificationKind = "info" | "success" | "reward" | "warning" | "error"
export type Placement = "center" | "right"

type Palette = {
	background: Color3,
	accent: Color3,
	text: Color3,
}

local PALETTES: { [NotificationKind]: Palette } = {
	info = {
		background = Color3.fromRGB(42, 32, 27),
		accent = Color3.fromRGB(240, 196, 120),
		text = Color3.fromRGB(255, 244, 224),
	},
	success = {
		background = Color3.fromRGB(28, 46, 32),
		accent = Color3.fromRGB(120, 226, 130),
		text = Color3.fromRGB(236, 255, 238),
	},
	reward = {
		background = Color3.fromRGB(54, 38, 14),
		accent = Color3.fromRGB(255, 208, 80),
		text = Color3.fromRGB(255, 243, 204),
	},
	warning = {
		background = Color3.fromRGB(52, 38, 18),
		accent = Color3.fromRGB(255, 170, 70),
		text = Color3.fromRGB(255, 240, 214),
	},
	error = {
		background = Color3.fromRGB(52, 26, 24),
		accent = Color3.fromRGB(246, 104, 92),
		text = Color3.fromRGB(255, 232, 228),
	},
}

-- Nombre maximal de bannières visibles en même temps.
local MAX_TOASTS = 4

-- Durée d'affichage par défaut (secondes) et durée du fondu de sortie.
local DEFAULT_DURATION = 3.2
local FADE_TIME = 0.22

local container: Frame? = nil
local activeToasts: { Frame } = {}
local placement: Placement = "center"
local topOffset = 12
local nextOrder = 0

-- Applique le placement courant au conteneur :
-- "center" = en haut au centre (écrans larges ou sous la carte), "right" = en haut à droite.
local function applyPlacement(frame: Frame)
	if placement == "right" then
		frame.AnchorPoint = Vector2.new(1, 0)
		frame.Position = UDim2.new(1, -12, 0, topOffset)
		frame.Size = UDim2.new(0.48, 0, 0, 0)
	else
		frame.AnchorPoint = Vector2.new(0.5, 0)
		frame.Position = UDim2.new(0.5, 0, 0, topOffset)
		frame.Size = UDim2.new(1, -24, 0, 0)
	end
end

-- Crée le conteneur des bannières dans le HUD (à appeler une fois au démarrage).
function NotificationController.init(hud: ScreenGui)
	local existing = container
	if existing and existing.Parent then
		return
	end

	local newContainer = Instance.new("Frame")
	newContainer.Name = "ToastContainer"
	newContainer.AutomaticSize = Enum.AutomaticSize.Y
	newContainer.BackgroundTransparency = 1
	newContainer.BorderSizePixel = 0
	newContainer.Active = false
	newContainer.ZIndex = 20
	newContainer.Parent = hud

	-- Largeur en Scale, plafonnée pour rester lisible sur grand écran.
	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MaxSize = Vector2.new(420, 100000)
	sizeConstraint.MinSize = Vector2.new(0, 0)
	sizeConstraint.Parent = newContainer

	local layout = Instance.new("UIListLayout")
	layout.Name = "ToastLayout"
	layout.FillDirection = Enum.FillDirection.Vertical
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Top
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 8)
	layout.Parent = newContainer

	container = newContainer
	applyPlacement(newContainer)
end

-- Choisit où poser les bannières et leur décalage vertical (décidé par le HUD selon l'écran).
function NotificationController.setPlacement(newPlacement: Placement, offsetY: number)
	placement = newPlacement
	topOffset = math.max(0, math.floor(offsetY))
	local current = container
	if current then
		applyPlacement(current)
	end
end

local function removeFromActive(toast: Frame)
	for index, active in activeToasts do
		if active == toast then
			table.remove(activeToasts, index)
			return
		end
	end
end

-- Affiche une bannière. kind vaut "info" par défaut ; duration est en secondes.
function NotificationController.show(message: string, kind: NotificationKind?, duration: number?)
	local parent = container
	if not parent or not parent.Parent then
		return
	end
	local resolvedKind: NotificationKind = if kind then kind else "info"
	local palette = PALETTES[resolvedKind]
	local lifeTime = duration or DEFAULT_DURATION

	-- Limite le nombre de bannières : la plus ancienne laisse sa place.
	if #activeToasts >= MAX_TOASTS then
		local oldest = table.remove(activeToasts, 1)
		if oldest then
			oldest:Destroy()
		end
	end

	nextOrder += 1

	local toast = Instance.new("Frame")
	toast.Name = "Toast"
	toast.LayoutOrder = nextOrder
	toast.Size = UDim2.new(1, 0, 0, 0)
	toast.AutomaticSize = Enum.AutomaticSize.Y
	toast.BackgroundColor3 = palette.background
	toast.BackgroundTransparency = 1
	toast.BorderSizePixel = 0
	toast.ZIndex = 20
	toast.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = toast

	local stroke = Instance.new("UIStroke")
	stroke.Name = "Accent"
	stroke.Color = palette.accent
	stroke.Thickness = 1.5
	stroke.Transparency = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = toast

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 16)
	padding.PaddingRight = UDim.new(0, 16)
	padding.Parent = toast

	local label = Instance.new("TextLabel")
	label.Name = "Message"
	label.Size = UDim2.new(1, 0, 0, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.BackgroundTransparency = 1
	label.Text = message
	label.TextColor3 = palette.text
	label.Font = Enum.Font.GothamBold
	label.TextSize = 16
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextTransparency = 1
	label.ZIndex = 21
	label.Parent = toast

	local scale = Instance.new("UIScale")
	scale.Name = "ToastScale"
	scale.Scale = 0.88
	scale.Parent = toast

	table.insert(activeToasts, toast)

	-- Entrée : fondu + léger rebond (TweenService ne bloque jamais le thread).
	local enterInfo = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(toast, enterInfo, { BackgroundTransparency = 0.06 }):Play()
	TweenService:Create(stroke, enterInfo, { Transparency = 0.25 }):Play()
	TweenService:Create(label, enterInfo, { TextTransparency = 0 }):Play()
	TweenService:Create(scale, TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 })
		:Play()

	-- Sortie différée : fondu inverse puis destruction.
	task.delay(lifeTime, function()
		if toast.Parent == nil then
			return
		end
		removeFromActive(toast)

		local exitInfo = TweenInfo.new(FADE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(toast, exitInfo, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(stroke, exitInfo, { Transparency = 1 }):Play()
		TweenService:Create(label, exitInfo, { TextTransparency = 1 }):Play()
		local exitScale = TweenService:Create(scale, exitInfo, { Scale = 0.94 })
		exitScale:Play()
		exitScale.Completed:Once(function()
			toast:Destroy()
		end)
	end)

	-- Filet de sécurité : la bannière est détruite même si un tween est interrompu.
	Debris:AddItem(toast, lifeTime + FADE_TIME + 1)
end

-- Bannière avec un titre mis en avant au-dessus du message (achats, prestige, événements).
function NotificationController.showWithTitle(
	title: string,
	body: string,
	kind: NotificationKind?,
	duration: number?
)
	NotificationController.show(title .. "\n" .. body, kind, duration)
end

-- Alerte : une quête du jour vient d'être terminée, sa récompense attend d'être réclamée.
function NotificationController.showQuestComplete(questText: string, reward: number)
	NotificationController.show(
		string.format(
			"Quête terminée : %s ! Récompense à réclamer : %s €",
			questText,
			Config.formatMoney(reward)
		),
		"reward",
		5
	)
end

-- Alerte : la récompense quotidienne du jour UTC est disponible.
function NotificationController.showDailyRewardAvailable(day: number)
	NotificationController.show(
		string.format(
			"Récompense quotidienne du jour %d disponible ! Ouvre « Quêtes & récompenses » pour la réclamer.",
			day
		),
		"reward",
		5
	)
end

return NotificationController

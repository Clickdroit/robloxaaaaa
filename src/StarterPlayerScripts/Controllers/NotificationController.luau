--!strict
--[[
	NotificationController (module client)
	Affiche des bannières (toasts) empilées en haut de l'écran pour les événements :
	« Pizza prête ! », « Client VIP arrivé ! », « Pas assez d'argent »...
	Chaque bannière apparaît avec un léger fondu, reste un peu puis s'efface.
	Les animations passent par TweenService et task.delay : le thread principal n'est
	jamais bloqué. Les nœuds d'une bannière (Frame, UIStroke, UIPadding, TextLabel, UIScale)
	sont créés une seule fois puis remis dans un pool et réutilisés : aucune recréation
	d'éléments à chaque notification.
	Aussi : alertes de rétention (quête terminée, récompense quotidienne disponible).
]]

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

type ToastEntry = {
	frame: Frame,
	stroke: UIStroke,
	label: TextLabel,
	scale: UIScale,
	token: number, -- incrémenté à chaque affichage / retrait : invalide les callbacks différés
	tweens: { Tween },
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
local activeToasts: { ToastEntry } = {}
local exitingToasts: { ToastEntry } = {} -- en fondu de sortie, plus dans activeToasts
local toastPool: { ToastEntry } = {}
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

local function cancelTweens(entry: ToastEntry)
	for _, tween in entry.tweens do
		tween:Cancel()
	end
	table.clear(entry.tweens)
end

local function trackTween(entry: ToastEntry, tween: Tween): Tween
	table.insert(entry.tweens, tween)
	tween:Play()
	return tween
end

-- Construit une bannière complète une seule fois (réutilisée ensuite via le pool).
local function buildEntry(): ToastEntry
	local toast = Instance.new("Frame")
	toast.Name = "Toast"
	toast.Size = UDim2.new(1, 0, 0, 0)
	toast.AutomaticSize = Enum.AutomaticSize.Y
	toast.BorderSizePixel = 0
	toast.ZIndex = 20

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = toast

	local stroke = Instance.new("UIStroke")
	stroke.Name = "Accent"
	stroke.Thickness = 1.5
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
	label.Font = Enum.Font.GothamBold
	label.TextSize = 16
	label.TextWrapped = true
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.ZIndex = 21
	label.Parent = toast

	local scale = Instance.new("UIScale")
	scale.Name = "ToastScale"
	scale.Parent = toast

	return {
		frame = toast,
		stroke = stroke,
		label = label,
		scale = scale,
		token = 0,
		tweens = {},
	}
end

-- Prend une bannière dans le pool (ou en crée une si le pool est vide).
local function acquireEntry(): ToastEntry
	local entry = table.remove(toastPool)
	if entry then
		if entry.frame.Parent ~= nil then
			entry.frame.Parent = nil
		end
		return entry
	end
	return buildEntry()
end

local function removeFromActive(entry: ToastEntry)
	for index, active in activeToasts do
		if active == entry then
			table.remove(activeToasts, index)
			return
		end
	end
end

local function removeFromExiting(entry: ToastEntry)
	for index, exiting in exitingToasts do
		if exiting == entry then
			table.remove(exitingToasts, index)
			return
		end
	end
end

-- Rend une bannière au pool : tweens annulés et callbacks différés rendus caducs (jeton).
local function releaseEntry(entry: ToastEntry)
	removeFromActive(entry)
	removeFromExiting(entry)
	entry.token += 1
	cancelTweens(entry)
	entry.frame.Parent = nil
	table.insert(toastPool, entry)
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

	-- Si le HUD (ou le conteneur) est détruit : on annule les tweens, on invalide les
	-- callbacks différés et on libère le pool. La connexion disparaît avec le conteneur.
	newContainer.Destroying:Connect(function()
		if container ~= newContainer then
			return
		end
		container = nil
		-- Bannières affichées ou en fondu de sortie : détruites avec le conteneur, on
		-- annule leurs tweens et on invalide leurs callbacks différés (jeton).
		for _, entry in activeToasts do
			entry.token += 1
			cancelTweens(entry)
		end
		table.clear(activeToasts)
		for _, entry in exitingToasts do
			entry.token += 1
			cancelTweens(entry)
		end
		table.clear(exitingToasts)
		-- Bannières du pool (sans parent) : on les détruit pour ne pas les laisser orphelines.
		for _, entry in toastPool do
			entry.token += 1
			cancelTweens(entry)
			entry.frame:Destroy()
		end
		table.clear(toastPool)
	end)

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

-- Affiche une bannière. kind vaut "info" par défaut ; duration est en secondes.
function NotificationController.show(message: string, kind: NotificationKind?, duration: number?)
	local parent = container
	if not parent or not parent.Parent then
		return
	end
	local resolvedKind: NotificationKind = if kind then kind else "info"
	local palette = PALETTES[resolvedKind]
	local lifeTime = duration or DEFAULT_DURATION

	-- Limite le nombre de bannières : la plus ancienne laisse sa place et retourne au pool.
	if #activeToasts >= MAX_TOASTS then
		local oldest = table.remove(activeToasts, 1)
		if oldest then
			releaseEntry(oldest)
		end
	end

	nextOrder += 1
	local entry = acquireEntry()
	local toast = entry.frame
	local stroke = entry.stroke
	local label = entry.label
	local scale = entry.scale
	entry.token += 1
	local token = entry.token
	table.clear(entry.tweens)

	-- Remise à zéro de la bannière réutilisée (couleurs, textes, opacité, échelle).
	toast.LayoutOrder = nextOrder
	toast.BackgroundColor3 = palette.background
	toast.BackgroundTransparency = 1
	stroke.Color = palette.accent
	stroke.Transparency = 1
	label.Text = message
	label.TextColor3 = palette.text
	label.TextTransparency = 1
	scale.Scale = 0.88
	toast.Parent = parent

	table.insert(activeToasts, entry)

	-- Entrée : fondu + léger rebond (TweenService ne bloque jamais le thread).
	local enterInfo = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	trackTween(entry, TweenService:Create(toast, enterInfo, { BackgroundTransparency = 0.06 }))
	trackTween(entry, TweenService:Create(stroke, enterInfo, { Transparency = 0.25 }))
	trackTween(entry, TweenService:Create(label, enterInfo, { TextTransparency = 0 }))
	trackTween(
		entry,
		TweenService:Create(
			scale,
			TweenInfo.new(0.28, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		)
	)

	-- Sortie différée : fondu inverse puis retour au pool (ou réutilisation entre-temps).
	task.delay(lifeTime, function()
		if entry.token ~= token or toast.Parent ~= parent then
			return
		end
		removeFromActive(entry)
		table.insert(exitingToasts, entry)

		local exitInfo = TweenInfo.new(FADE_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local finished = false
		local function finish()
			if finished or entry.token ~= token then
				return
			end
			finished = true
			releaseEntry(entry)
		end
		trackTween(entry, TweenService:Create(toast, exitInfo, { BackgroundTransparency = 1 }))
		trackTween(entry, TweenService:Create(stroke, exitInfo, { Transparency = 1 }))
		trackTween(entry, TweenService:Create(label, exitInfo, { TextTransparency = 1 }))
		local exitScale = trackTween(entry, TweenService:Create(scale, exitInfo, { Scale = 0.94 }))
		exitScale.Completed:Once(finish)
		-- Filet de sécurité si le tween de sortie est interrompu.
		task.delay(FADE_TIME + 0.5, finish)
	end)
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

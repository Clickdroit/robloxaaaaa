--!strict
--[[
	PrestigeCelebrationView (module client)
	Affiche la célébration plein écran du Prestige : voile sombre, bannière dorée
	(« ★ NOUVELLE FRANCHISE ★ », franchise, multiplicateur, Jetons Étoile, capital de
	départ), effets 3D, flash, sons et notification.
	Le voile, la bannière et les 5 lignes sont créés une seule fois par HUD puis réutilisés
	à chaque Prestige (mêmes noms de nœuds : PrestigeOverlay, Banner, Line1 à Line5).
	Une nouvelle célébration annule proprement la précédente ; si le HUD est détruit, les
	tweens sont annulés, la connexion Destroying est déconnectée et le voile est détruit.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local AudioController = require(script.Parent:WaitForChild("AudioController"))
local EffectsController = require(script.Parent:WaitForChild("EffectsController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))
local UiFactory = require(script.Parent:WaitForChild("UiFactory"))

local PrestigeCelebrationView = {}

type LineStyle = {
	y: number,
	height: number,
	color: Color3,
	font: Enum.Font,
}

local LINE_STYLES: { LineStyle } = {
	{ y = 12, height = 44, color = Color3.fromRGB(255, 214, 100), font = Enum.Font.GothamBlack },
	{ y = 58, height = 28, color = Color3.fromRGB(255, 244, 214), font = Enum.Font.GothamBold },
	{ y = 90, height = 26, color = Color3.fromRGB(150, 240, 170), font = Enum.Font.GothamBold },
	{ y = 120, height = 26, color = Color3.fromRGB(255, 208, 120), font = Enum.Font.GothamBold },
	{ y = 152, height = 24, color = Color3.fromRGB(214, 200, 186), font = Enum.Font.BuilderSans },
}

type Widget = {
	hud: ScreenGui,
	overlay: Frame,
	banner: Frame,
	stroke: UIStroke,
	scale: UIScale,
	labels: { TextLabel },
	tweens: { Tween },
	token: number, -- incrémenté à chaque célébration / destruction : invalide les callbacks différés
	destroyingConnection: RBXScriptConnection?,
}

local widget: Widget? = nil

local function cancelTweens(w: Widget)
	for _, tween in w.tweens do
		tween:Cancel()
	end
	table.clear(w.tweens)
end

-- Remet la célébration dans son état caché, sans la détruire (le widget reste réutilisable).
local function resetWidget(w: Widget)
	cancelTweens(w)
	w.overlay.BackgroundTransparency = 1
	w.banner.BackgroundTransparency = 1
	w.stroke.Transparency = 1
	w.scale.Scale = 0.6
	w.overlay.Visible = false
end

-- Annule tout et détruit le voile (HUD détruit ou changement de HUD).
local function destroyWidget()
	local current = widget
	widget = nil
	if not current then
		return
	end
	current.token += 1
	cancelTweens(current)
	local connection = current.destroyingConnection
	if connection then
		connection:Disconnect()
		current.destroyingConnection = nil
	end
	current.overlay:Destroy()
end

-- Crée le voile, la bannière et les 5 lignes une seule fois, puis les réutilise.
local function getWidget(hud: ScreenGui): Widget
	local current = widget
	if current and current.hud == hud and current.overlay.Parent == hud then
		return current
	end
	destroyWidget()

	local overlay = Instance.new("Frame")
	overlay.Name = "PrestigeOverlay"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundColor3 = Color3.fromRGB(18, 12, 26)
	overlay.BackgroundTransparency = 1
	overlay.BorderSizePixel = 0
	overlay.Active = false
	overlay.Visible = false
	overlay.ZIndex = 30
	overlay.Parent = hud

	local banner = Instance.new("Frame")
	banner.Name = "Banner"
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.fromScale(0.5, 0.45)
	banner.Size = UDim2.new(0.9, 0, 0, 196)
	banner.BackgroundColor3 = Color3.fromRGB(38, 26, 54)
	banner.BackgroundTransparency = 1
	banner.BorderSizePixel = 0
	banner.ZIndex = 31
	banner.Parent = overlay

	local bannerConstraint = Instance.new("UISizeConstraint")
	bannerConstraint.MaxSize = Vector2.new(520, 200)
	bannerConstraint.Parent = banner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = banner
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 208, 80)
	stroke.Thickness = 2.5
	stroke.Transparency = 1
	stroke.Parent = banner
	local scale = Instance.new("UIScale")
	scale.Scale = 0.6
	scale.Parent = banner

	local labels: { TextLabel } = {}
	for index, style in LINE_STYLES do
		local label = Instance.new("TextLabel")
		label.Name = "Line" .. index
		label.Size = UDim2.new(1, -24, 0, style.height)
		label.Position = UDim2.new(0, 12, 0, style.y)
		label.BackgroundTransparency = 1
		label.TextColor3 = style.color
		label.Font = style.font
		label.TextScaled = true
		label.TextWrapped = true
		label.ZIndex = 32
		label.Parent = banner
		labels[index] = label
	end

	local newWidget: Widget = {
		hud = hud,
		overlay = overlay,
		banner = banner,
		stroke = stroke,
		scale = scale,
		labels = labels,
		tweens = {},
		token = 0,
		destroyingConnection = nil,
	}
	newWidget.destroyingConnection = hud.Destroying:Connect(function()
		if widget == newWidget then
			destroyWidget()
		end
	end)
	widget = newWidget
	return newWidget
end

local function trackTween(w: Widget, tween: Tween): Tween
	table.insert(w.tweens, tween)
	tween:Play()
	return tween
end

-- Joue la célébration complète (voile + bannière + effets + sons + notification).
function PrestigeCelebrationView.play(
	hud: ScreenGui,
	rebirths: number,
	starsEarned: number,
	multiplier: number,
	startCash: number,
	plotCenter: Vector3?
)
	local w = getWidget(hud)
	-- Une nouvelle célébration remplace la précédente : tweens annulés, jeton renouvelé.
	resetWidget(w)
	w.token += 1
	local token = w.token

	local overlay = w.overlay
	local banner = w.banner
	local stroke = w.stroke
	local scale = w.scale
	local labels = w.labels

	labels[1].Text = "★ NOUVELLE FRANCHISE ★"
	labels[2].Text = string.format("Prestige %d · Franchise n° %d", rebirths, rebirths)
	labels[3].Text = string.format("Revenus permanents ×%s", UiFactory.formatMultiplier(multiplier))
	labels[4].Text = string.format(
		"+%d ✦ Jetons Étoile · capital de départ : %s €",
		starsEarned,
		Config.formatMoney(startCash)
	)
	labels[5].Text = "Ta pizzeria repart de zéro, tes bonus permanents restent !"

	overlay.Visible = true

	trackTween(w, TweenService:Create(overlay, TweenInfo.new(0.3), { BackgroundTransparency = 0.42 }))
	trackTween(
		w,
		TweenService:Create(
			banner,
			TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 0.04 }
		)
	)
	trackTween(w, TweenService:Create(stroke, TweenInfo.new(0.3), { Transparency = 0.15 }))
	trackTween(
		w,
		TweenService:Create(
			scale,
			TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		)
	)

	-- Sortie différée : fondu inverse puis retour à l'état caché (le widget reste réutilisable).
	task.delay(4.4, function()
		if w.token ~= token then
			return
		end
		local outInfo = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local finished = false
		local function finish()
			if finished or w.token ~= token then
				return
			end
			finished = true
			resetWidget(w)
		end
		trackTween(w, TweenService:Create(overlay, outInfo, { BackgroundTransparency = 1 }))
		local bannerOut = trackTween(w, TweenService:Create(banner, outInfo, { BackgroundTransparency = 1 }))
		trackTween(w, TweenService:Create(stroke, outInfo, { Transparency = 1 }))
		bannerOut.Completed:Once(finish)
		-- Filet de sécurité si le tween de sortie est interrompu.
		task.delay(0.5 + 0.4, finish)
	end)

	-- Effets 3D, flash, sons et bannière.
	EffectsController.prestigeCelebrate(plotCenter, rebirths, starsEarned)
	AudioController.play("prestige")
	task.delay(0.2, function()
		if w.token == token then
			AudioController.playPitch("prestige", 1.0)
		end
	end)
	task.delay(0.42, function()
		if w.token == token then
			AudioController.playPitch("prestigePerk", 1.1)
		end
	end)
	NotificationController.showWithTitle(
		string.format("★ Prestige %d ★", rebirths),
		string.format("+%d ✦ Jetons Étoile · revenus ×%s", starsEarned, UiFactory.formatMultiplier(multiplier)),
		"reward",
		6
	)
end

return PrestigeCelebrationView

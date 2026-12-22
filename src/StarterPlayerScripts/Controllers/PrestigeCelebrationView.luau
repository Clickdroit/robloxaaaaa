--!strict
--[[
	PrestigeCelebrationView (module client)
	Affiche la célébration plein écran du Prestige : voile sombre, bannière dorée
	(« ★ NOUVELLE FRANCHISE ★ », franchise, multiplicateur, Jetons Étoile, capital de
	départ), effets 3D, flash, sons et notification.
	Extrait de PrestigeController pour l'alléger : comportement et noms de nœuds identiques
	(PrestigeOverlay, Banner, Line1 à Line5).
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local AudioController = require(script.Parent:WaitForChild("AudioController"))
local EffectsController = require(script.Parent:WaitForChild("EffectsController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))
local UiFactory = require(script.Parent:WaitForChild("UiFactory"))

local PrestigeCelebrationView = {}

-- Joue la célébration complète (voile + bannière + effets + sons + notification).
function PrestigeCelebrationView.play(
	hud: ScreenGui,
	rebirths: number,
	starsEarned: number,
	multiplier: number,
	startCash: number,
	plotCenter: Vector3?
)
	local overlay = Instance.new("Frame")
	overlay.Name = "PrestigeOverlay"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundColor3 = Color3.fromRGB(18, 12, 26)
	overlay.BackgroundTransparency = 1
	overlay.BorderSizePixel = 0
	overlay.Active = false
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

	local lines = {
		{ text = "★ NOUVELLE FRANCHISE ★", y = 12, height = 44, color = Color3.fromRGB(255, 214, 100), font = Enum.Font.GothamBlack },
		{ text = string.format("Prestige %d · Franchise n° %d", rebirths, rebirths), y = 58, height = 28, color = Color3.fromRGB(255, 244, 214), font = Enum.Font.GothamBold },
		{ text = string.format("Revenus permanents ×%s", UiFactory.formatMultiplier(multiplier)), y = 90, height = 26, color = Color3.fromRGB(150, 240, 170), font = Enum.Font.GothamBold },
		{ text = string.format("+%d ✦ Jetons Étoile · capital de départ : %s €", starsEarned, Config.formatMoney(startCash)), y = 120, height = 26, color = Color3.fromRGB(255, 208, 120), font = Enum.Font.GothamBold },
		{ text = "Ta pizzeria repart de zéro, tes bonus permanents restent !", y = 152, height = 24, color = Color3.fromRGB(214, 200, 186), font = Enum.Font.BuilderSans },
	}
	for index, line in lines do
		local label = Instance.new("TextLabel")
		label.Name = "Line" .. index
		label.Size = UDim2.new(1, -24, 0, line.height)
		label.Position = UDim2.new(0, 12, 0, line.y)
		label.BackgroundTransparency = 1
		label.Text = line.text
		label.TextColor3 = line.color
		label.Font = line.font
		label.TextScaled = true
		label.TextWrapped = true
		label.ZIndex = 32
		label.Parent = banner
	end

	TweenService:Create(overlay, TweenInfo.new(0.3), { BackgroundTransparency = 0.42 }):Play()
	TweenService:Create(
		banner,
		TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ BackgroundTransparency = 0.04 }
	):Play()
	TweenService:Create(stroke, TweenInfo.new(0.3), { Transparency = 0.15 }):Play()
	TweenService:Create(
		scale,
		TweenInfo.new(0.42, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1 }
	):Play()

	task.delay(4.4, function()
		local outInfo = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(overlay, outInfo, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(banner, outInfo, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(stroke, outInfo, { Transparency = 1 }):Play()
		Debris:AddItem(overlay, 1.2)
	end)

	-- Effets 3D, flash, sons et bannière.
	EffectsController.prestigeCelebrate(plotCenter, rebirths, starsEarned)
	AudioController.play("prestige")
	task.delay(0.2, function()
		AudioController.playPitch("prestige", 1.0)
	end)
	task.delay(0.42, function()
		AudioController.playPitch("prestigePerk", 1.1)
	end)
	NotificationController.showWithTitle(
		string.format("★ Prestige %d ★", rebirths),
		string.format("+%d ✦ Jetons Étoile · revenus ×%s", starsEarned, UiFactory.formatMultiplier(multiplier)),
		"reward",
		6
	)
end

return PrestigeCelebrationView

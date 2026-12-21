--!strict
--[[
	Hud (script client)
	Le client AFFICHE seulement :
	- l'argent du joueur (déjà calculé par le serveur dans leaderstats)
	- le niveau du four, les pizzas prêtes et le prix de l'amélioration
	- le bouton d'achat envoie juste une demande au serveur

	Le client ne calcule jamais l'argent gagné et ne décide jamais d'un achat.
	Il adapte aussi la carte à la taille de l'écran (téléphone, tablette, ordinateur).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local RequestUpgrade = Shared:WaitForChild("Remotes"):WaitForChild("RequestUpgrade") :: RemoteEvent

-- Les éléments de l'interface (créés dans StarterGui/HudGui).
local hud = playerGui:WaitForChild("HudGui") :: ScreenGui
local card = hud:WaitForChild("MainCard") :: Frame
local moneyCaption = card:WaitForChild("MoneyCaption") :: TextLabel
local moneyLabel = card:WaitForChild("MoneyLabel") :: TextLabel
local divider = card:WaitForChild("Divider") :: Frame
local levelLabel = card:WaitForChild("LevelLabel") :: TextLabel
local readyLabel = card:WaitForChild("ReadyLabel") :: TextLabel
local saveWarningLabel = card:WaitForChild("SaveWarningLabel") :: TextLabel
local upgradeButton = card:WaitForChild("UpgradeButton") :: TextButton
local padding = card:WaitForChild("UIPadding") :: UIPadding
local layout = card:WaitForChild("UIListLayout") :: UIListLayout
local popupLabel = hud:WaitForChild("PopupLabel") :: TextLabel

-- Sons côté client (volume 0,4 ; ne joue rien si l'identifiant est "").
local function createSound(name: string, soundId: string): Sound
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.Volume = 0.4
	sound.SoundId = soundId
	sound.Parent = hud
	return sound
end

local coinSound = createSound("CoinSound", Config.SOUND_COIN)
local upgradeSound = createSound("UpgradeSound", Config.SOUND_UPGRADE)

local function playSound(sound: Sound)
	if sound.SoundId ~= "" then
		sound:Play()
	end
end

-- L'argent est dans leaderstats ("Argent"), rempli par le serveur.
local leaderstats = player:WaitForChild("leaderstats")
local money = leaderstats:WaitForChild("Argent") :: IntValue

-- Réglages de mise en page (en pixels).
local CARD_MAX_WIDTH = 280 -- largeur maximale de la carte
local CARD_MARGIN = 16 -- marge entre la carte et les bords de l'écran
local SMALL_SCREEN = 500 -- en dessous de 500 pixels de large ou de haut : mode compact

-- Couleurs du bouton selon qu'on peut acheter ou non.
local COLOR_BUTTON_ON = Color3.fromRGB(196, 76, 38)
local COLOR_BUTTON_OFF = Color3.fromRGB(82, 70, 64)
local COLOR_TEXT_ON = Color3.fromRGB(255, 255, 255)
local COLOR_TEXT_OFF = Color3.fromRGB(205, 196, 188)

-- Vrai si l'écran est petit (mode compact).
local isCompact = false

-- Couleurs et animation du popup d'argent.
local COLOR_POPUP_GAIN = Color3.fromRGB(102, 230, 115)
local COLOR_POPUP_SPEND = Color3.fromRGB(240, 95, 85)
local activePopupTween: Tween? = nil
local lastMoney: number? = nil
local lastOvenLevel: number? = nil

local function showMoneyPopup(delta: number)
	if delta == 0 then
		return
	end

	if activePopupTween then
		activePopupTween:Cancel()
		activePopupTween = nil
	end

	local isGain = delta > 0
	local prefix = if isGain then "+" else "−"
	popupLabel.Text = string.format("%s%s €", prefix, Config.formatMoney(math.abs(delta)))
	popupLabel.TextColor3 = if isGain then COLOR_POPUP_GAIN else COLOR_POPUP_SPEND
	popupLabel.TextTransparency = 0
	popupLabel.TextStrokeTransparency = 0.6

	local labelPos = moneyLabel.AbsolutePosition
	local labelSize = moneyLabel.AbsoluteSize
	local startX = labelPos.X + labelSize.X + 8
	local startY = labelPos.Y + labelSize.Y / 2
	popupLabel.Position = UDim2.fromOffset(startX, startY)
	popupLabel.Visible = true

	local tween = TweenService:Create(popupLabel, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromOffset(startX, startY - 22),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	})
	activePopupTween = tween
	tween.Completed:Connect(function(state)
		if activePopupTween == tween and state == Enum.PlaybackState.Completed then
			popupLabel.Visible = false
			activePopupTween = nil
		end
	end)
	tween:Play()
end

-- Affiche l'argent du joueur.
local function refreshMoney()
	local current = money.Value
	moneyLabel.Text = Config.formatMoney(current) .. " €"

	if lastMoney ~= nil then
		local delta = current - lastMoney
		if delta ~= 0 then
			showMoneyPopup(delta)
			if delta > 0 then
				playSound(coinSound)
			end
		end
	end
	lastMoney = current
end

-- Active ou désactive le bouton, avec les bonnes couleurs.
local function setButtonEnabled(enabled: boolean)
	upgradeButton.Active = enabled
	upgradeButton.BackgroundColor3 = if enabled then COLOR_BUTTON_ON else COLOR_BUTTON_OFF
	upgradeButton.TextColor3 = if enabled then COLOR_TEXT_ON else COLOR_TEXT_OFF
end

-- Affiche le four (niveau, pizzas prêtes) et met le bouton à jour.
local function refreshOven()
	local rawLevel = player:GetAttribute("OvenLevel")

	if rawLevel == nil then
		-- Le serveur n'a pas encore créé la parcelle.
		levelLabel.Text = "Préparation de ta parcelle…"
		readyLabel.Text = ""
		upgradeButton.Text = "Chargement…"
		setButtonEnabled(false)
		return
	end

	if rawLevel == 0 then
		-- Toutes les parcelles sont prises : le joueur attend son tour.
		levelLabel.Text = "En attente d'une parcelle…"
		readyLabel.Text = ""
		upgradeButton.Text = "Indisponible"
		setButtonEnabled(false)
		return
	end

	if typeof(rawLevel) ~= "number" then
		-- Valeur inattendue : on ne touche à rien.
		return
	end

	local rawReady = player:GetAttribute("ReadyPizzas")
	local ready = 0
	if typeof(rawReady) == "number" then
		ready = math.clamp(math.floor(rawReady), 0, Config.MAX_READY_PIZZAS)
	end

	local level: number = rawLevel
	if lastOvenLevel ~= nil and level > lastOvenLevel then
		playSound(upgradeSound)
	end
	lastOvenLevel = level

	local value: number = Config.getPizzaValue(level)
	local intervalSeconds: number = Config.PIZZA_INTERVAL_TENTHS / 10
	local isMaxLevel = level >= Config.MAX_OVEN_LEVEL

	levelLabel.Text = string.format("Four à pizza — Niveau %d", level)
	if isCompact then
		readyLabel.Text =
			string.format("%d/%d · %d €/pizza · %g s", ready, Config.MAX_READY_PIZZAS, value, intervalSeconds)
	else
		readyLabel.Text = string.format(
			"Pizzas prêtes : %d/%d · %d € la pizza\n1 pizza toutes les %g s",
			ready,
			Config.MAX_READY_PIZZAS,
			value,
			intervalSeconds
		)
	end
	if isMaxLevel then
		-- Le four est au niveau maximum : plus d'amélioration possible.
		upgradeButton.Text = "Niveau max"
		setButtonEnabled(false)
	else
		local price: number = Config.getOvenPrice(level)
		local canAfford = money.Value >= price
		upgradeButton.Text = string.format("Améliorer — %s €", Config.formatMoney(price))

		-- Le bouton n'est cliquable que si le joueur a assez d'argent.
		-- (Le serveur revérifie quand même : c'est lui qui décide.)
		setButtonEnabled(canAfford)
	end
end

-- Affiche un avertissement si le serveur n'a pas pu charger la fiche du joueur.
local function refreshSaveWarning()
	saveWarningLabel.Visible = player:GetAttribute("SaveFailed") == true
end

-- Adapte la carte à la taille de l'écran (téléphone, tablette, ordinateur).
local function applyLayout()
	local screenSize = hud.AbsoluteSize
	isCompact = screenSize.X < SMALL_SCREEN or screenSize.Y < SMALL_SCREEN

	-- 1. Largeur : 280 pixels au maximum, avec une marge de chaque côté.
	local width = math.min(CARD_MAX_WIDTH, screenSize.X - CARD_MARGIN * 2)
	card.Size = UDim2.new(0, width, 0, 0)
	card.Position = UDim2.new(0, CARD_MARGIN, 0, if isCompact then 6 else 12)

	-- 2. Marges intérieures et espace entre les lignes.
	local paddingPx = if isCompact then 8 else 12
	padding.PaddingTop = UDim.new(0, paddingPx)
	padding.PaddingBottom = UDim.new(0, paddingPx)
	padding.PaddingLeft = UDim.new(0, paddingPx)
	padding.PaddingRight = UDim.new(0, paddingPx)
	layout.Padding = UDim.new(0, if isCompact then 4 else 6)

	-- 3. Petit écran : on cache le décor et on réduit le montant d'argent.
	--    Le bouton, lui, garde sa hauteur de 48 pixels pour rester facile à toucher.
	moneyCaption.Visible = not isCompact
	divider.Visible = not isCompact
	moneyLabel.TextSize = if isCompact then 26 else 30
	moneyLabel.Size = UDim2.new(1, 0, 0, if isCompact then 34 else 38)

	-- 4. Le texte des pizzas tient sur une seule ligne en mode compact.
	readyLabel.TextWrapped = not isCompact
	readyLabel.TextSize = if isCompact then 11 else 12
	readyLabel.Size = UDim2.new(1, 0, 0, if isCompact then 18 else 32)

	-- 5. L'avertissement de sauvegarde reste lisible en mode compact.
	saveWarningLabel.TextSize = if isCompact then 11 else 12
	saveWarningLabel.Size = UDim2.new(1, 0, 0, if isCompact then 28 else 32)

	refreshOven()
end

-- Quand on clique, on envoie seulement une demande au serveur (sans argument).
upgradeButton.Activated:Connect(function()
	RequestUpgrade:FireServer()
end)

-- À chaque changement d'argent, on rafraîchit l'affichage.
money:GetPropertyChangedSignal("Value"):Connect(function()
	refreshMoney()
	refreshOven()
end)

-- À chaque changement de niveau ou de pizzas prêtes (décidé par le serveur), on rafraîchit.
player:GetAttributeChangedSignal("OvenLevel"):Connect(refreshOven)
player:GetAttributeChangedSignal("ReadyPizzas"):Connect(refreshOven)

-- Si le serveur signale que la fiche n'a pas pu être chargée, on affiche l'avertissement.
player:GetAttributeChangedSignal("SaveFailed"):Connect(refreshSaveWarning)

-- Quand la taille de l'écran change (rotation, redimensionnement), on réadapte la carte.
hud:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	applyLayout()
	refreshOven()
end)

-- Premier affichage.
applyLayout()
refreshMoney()
refreshOven()
refreshSaveWarning()

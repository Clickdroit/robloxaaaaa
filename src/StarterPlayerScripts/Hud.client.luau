--!strict
--[[
	Hud (script client)
	Le client AFFICHE seulement :
	- l'argent du joueur (déjà calculé par le serveur dans leaderstats)
	- le niveau du four et le prix de l'amélioration
	- le bouton d'achat envoie juste une demande au serveur

	Le client ne calcule jamais l'argent gagné et ne décide jamais d'un achat.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local RequestUpgrade = Shared:WaitForChild("Remotes"):WaitForChild("RequestUpgrade") :: RemoteEvent

-- Les éléments de l'interface (créés dans StarterGui/HudGui).
local hud = playerGui:WaitForChild("HudGui")
local card = hud:WaitForChild("MainCard")
local moneyLabel = card:WaitForChild("MoneyLabel") :: TextLabel
local levelLabel = card:WaitForChild("LevelLabel") :: TextLabel
local incomeLabel = card:WaitForChild("IncomeLabel") :: TextLabel
local upgradeButton = card:WaitForChild("UpgradeButton") :: TextButton

-- L'argent est dans leaderstats ("Argent"), rempli par le serveur.
local leaderstats = player:WaitForChild("leaderstats")
local money = leaderstats:WaitForChild("Argent") :: IntValue

-- Couleurs du bouton selon qu'on peut acheter ou non.
local COLOR_BUTTON_ON = Color3.fromRGB(196, 76, 38)
local COLOR_BUTTON_OFF = Color3.fromRGB(82, 70, 64)
local COLOR_TEXT_ON = Color3.fromRGB(255, 255, 255)
local COLOR_TEXT_OFF = Color3.fromRGB(205, 196, 188)

-- Affiche l'argent du joueur.
local function refreshMoney()
	moneyLabel.Text = tostring(money.Value) .. " €"
end

-- Active ou désactive le bouton, avec les bonnes couleurs.
local function setButtonEnabled(enabled: boolean)
	upgradeButton.Active = enabled
	upgradeButton.BackgroundColor3 = if enabled then COLOR_BUTTON_ON else COLOR_BUTTON_OFF
	upgradeButton.TextColor3 = if enabled then COLOR_TEXT_ON else COLOR_TEXT_OFF
end

-- Affiche le four (niveau, gain) et met le bouton à jour.
local function refreshOven()
	local rawLevel = player:GetAttribute("OvenLevel")

	if rawLevel == nil then
		-- Le serveur n'a pas encore créé la parcelle.
		levelLabel.Text = "Préparation de ta parcelle…"
		incomeLabel.Text = ""
		upgradeButton.Text = "Chargement…"
		setButtonEnabled(false)
		return
	end

	if rawLevel == 0 then
		-- Toutes les parcelles sont prises : le joueur attend son tour.
		levelLabel.Text = "En attente d'une parcelle…"
		incomeLabel.Text = "Une parcelle se libérera bientôt."
		upgradeButton.Text = "Indisponible"
		setButtonEnabled(false)
		return
	end

	if typeof(rawLevel) ~= "number" then
		-- Valeur inattendue : on ne touche à rien.
		return
	end

	local level: number = rawLevel
	local income: number = Config.getIncome(level)
	local price: number = Config.getUpgradePrice(level)
	local canAfford = money.Value >= price

	levelLabel.Text = string.format("Four à pizza — Niveau %d", level)
	incomeLabel.Text = string.format("+%d € toutes les %d s", income, Config.INCOME_INTERVAL)
	upgradeButton.Text = string.format("Améliorer — %d €", price)

	-- Le bouton n'est cliquable que si le joueur a assez d'argent.
	-- (Le serveur revérifie quand même : c'est lui qui décide.)
	setButtonEnabled(canAfford)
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

-- À chaque changement de niveau (décidé par le serveur), on rafraîchit l'affichage.
player:GetAttributeChangedSignal("OvenLevel"):Connect(refreshOven)

-- Premier affichage.
refreshMoney()
refreshOven()

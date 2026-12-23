--!strict
--[[
	PrestigeController (module client)
	Gère le panneau « ★ Prestige · Nouvelle franchise » :
	- liste des prérequis (améliorations clés + seuil de cash), lus depuis les attributs du joueur ;
	- explication claire de ce qui est PERDU, GARDÉ et GAGNÉ ;
	- confirmation en deux temps avant d'envoyer RequestPrestige (le serveur valide tout) ;
	- boutique de perks permanents achetés avec les Jetons Étoile (RequestPrestigePerk) ;
	- célébration visuelle et sonore quand le serveur envoie PrestigeCelebration :
	  déléguée à PrestigeCelebrationView (overlay plein écran, bannière, effets, sons).
	Les éléments du panneau sont construits avec le helper partagé UiFactory.

	Le client n'accorde jamais rien : il affiche les attributs posés par le serveur
	(Rebirths, PrestigeStars, Perk_<id>, niveaux d'améliorations) et envoie seulement des demandes.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

-- Tous les require() sont regroupés ici, avant les RemoteEvents.
local Config = require(Shared:WaitForChild("Config"))
local AudioController = require(script.Parent:WaitForChild("AudioController"))
local EffectsController = require(script.Parent:WaitForChild("EffectsController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))
local UiFactory = require(script.Parent:WaitForChild("UiFactory"))
local CelebrationView = require(script.Parent:WaitForChild("PrestigeCelebrationView"))

local RequestPrestige = Remotes:WaitForChild("RequestPrestige") :: RemoteEvent
local RequestPrestigePerk = Remotes:WaitForChild("RequestPrestigePerk") :: RemoteEvent
local PrestigeUpdate = Remotes:WaitForChild("PrestigeUpdate") :: RemoteEvent
local PrestigeCelebration = Remotes:WaitForChild("PrestigeCelebration") :: RemoteEvent

local PrestigeController = {}

------------------------------------------------------------------------------
-- Types et couleurs
------------------------------------------------------------------------------

type ReqState = {
	id: string,
	label: string,
	current: number,
	target: number,
	isCash: boolean,
}

type LocalState = {
	rebirths: number,
	stars: number,
	maxed: boolean,
	cost: number,
	reqs: { ReqState },
	canPrestige: boolean,
}

type ReqDef = {
	id: string,
	label: string,
	attr: string,
	target: number,
}

-- Prérequis d'amélioration, dans l'ordre d'affichage (miroir de Config.Prestige.REQUIREMENTS).
local REQ_ORDER: { ReqDef } = {
	{ id = "oven", label = "Four", attr = "OvenLevel", target = Config.Prestige.REQUIREMENTS.oven },
	{ id = "counter", label = "Comptoir", attr = "CounterLevel", target = Config.Prestige.REQUIREMENTS.counter },
	{ id = "display", label = "Présentoir", attr = "DisplayLevel", target = Config.Prestige.REQUIREMENTS.display },
	{
		id = "ovenSpeed",
		label = "Vitesse de cuisson",
		attr = "OvenSpeedLevel",
		target = Config.Prestige.REQUIREMENTS.ovenSpeed,
	},
	{ id = "terrace", label = "Terrasse", attr = "TerraceLevel", target = Config.Prestige.REQUIREMENTS.terrace },
	{ id = "tips", label = "Pourboires", attr = "TipsLevel", target = Config.Prestige.REQUIREMENTS.tips },
}

local COLOR_BUTTON_ON = Color3.fromRGB(196, 76, 38)
local COLOR_BUTTON_OFF = Color3.fromRGB(82, 70, 64)
local COLOR_BUTTON_OWNED = Color3.fromRGB(42, 92, 58)
local COLOR_BUTTON_CLAIM = Color3.fromRGB(176, 122, 30)
local COLOR_BUTTON_DANGER = Color3.fromRGB(168, 46, 40)
local COLOR_BUTTON_PRESTIGE = Color3.fromRGB(110, 72, 168)
local COLOR_TEXT_ON = Color3.fromRGB(255, 255, 255)
local COLOR_TEXT_OFF = Color3.fromRGB(205, 196, 188)
local COLOR_TEXT_GOLD = Color3.fromRGB(255, 240, 204)
local COLOR_OK = Color3.fromRGB(128, 226, 138)
local COLOR_MISSING = Color3.fromRGB(244, 148, 120)
local COLOR_NOTE = Color3.fromRGB(170, 158, 144)

local CONFIRM_DELAY = 6 -- secondes avant que la confirmation en deux temps s'annule toute seule

------------------------------------------------------------------------------
-- Lecture des attributs (posés par le serveur)
------------------------------------------------------------------------------

local function readNumberAttribute(name: string, fallback: number): number
	local raw = player:GetAttribute(name)
	if typeof(raw) == "number" and raw == raw then
		return raw
	end
	return fallback
end

local function readPerkLevels(): { [string]: number }
	local perks: { [string]: number } = {}
	for _, perkId in Config.PRESTIGE_PERK_IDS do
		local def = Config.getPrestigePerk(perkId)
		local level = math.max(0, math.floor(readNumberAttribute("Perk_" .. perkId, 0)))
		if def then
			perks[perkId] = math.min(level, def.maxLevel)
		else
			perks[perkId] = level
		end
	end
	return perks
end

-- Formatage des nombres (partagé avec les autres panneaux).
local formatMultiplier = UiFactory.formatMultiplier

------------------------------------------------------------------------------
-- Initialisation (appelée une fois par Hud.client.luau)
------------------------------------------------------------------------------

function PrestigeController.init(hud: ScreenGui, card: Frame, money: IntValue)
	local prestigeButton = card:WaitForChild("PrestigeButton") :: TextButton
	local panel = hud:WaitForChild("PrestigePanel") :: Frame

	--------------------------------------------------------------------------
	-- Barre de progression vers le prochain Prestige (dans la carte du HUD)
	--------------------------------------------------------------------------

	local progressFrame = Instance.new("Frame")
	progressFrame.Name = "PrestigeProgress"
	progressFrame.LayoutOrder = prestigeButton.LayoutOrder - 1
	progressFrame.Size = UDim2.new(1, 0, 0, 30)
	progressFrame.BackgroundTransparency = 1
	progressFrame.BorderSizePixel = 0
	progressFrame.Parent = card

	local progressLabel = Instance.new("TextLabel")
	progressLabel.Name = "Label"
	progressLabel.Size = UDim2.new(1, 0, 0, 22)
	progressLabel.BackgroundTransparency = 1
	progressLabel.Text = ""
	progressLabel.TextColor3 = Color3.fromRGB(232, 214, 255)
	progressLabel.Font = Enum.Font.BuilderSansBold
	progressLabel.TextScaled = true
	progressLabel.TextWrapped = true
	progressLabel.TextXAlignment = Enum.TextXAlignment.Left
	progressLabel.TextYAlignment = Enum.TextYAlignment.Center
	progressLabel.Parent = progressFrame
	local progressTextLimit = Instance.new("UITextSizeConstraint")
	progressTextLimit.MinTextSize = 9
	progressTextLimit.MaxTextSize = 12
	progressTextLimit.Parent = progressLabel

	local progressTrack = Instance.new("Frame")
	progressTrack.Name = "Track"
	progressTrack.AnchorPoint = Vector2.new(0, 1)
	progressTrack.Position = UDim2.fromScale(0, 1)
	progressTrack.Size = UDim2.new(1, 0, 0, 6)
	progressTrack.BackgroundColor3 = Color3.fromRGB(58, 46, 70)
	progressTrack.BorderSizePixel = 0
	progressTrack.Parent = progressFrame
	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, 3)
	trackCorner.Parent = progressTrack

	local progressFill = Instance.new("Frame")
	progressFill.Name = "Fill"
	progressFill.Size = UDim2.fromScale(0, 1)
	progressFill.BackgroundColor3 = Color3.fromRGB(170, 120, 230)
	progressFill.BorderSizePixel = 0
	progressFill.Parent = progressTrack
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 3)
	fillCorner.Parent = progressFill
	local closeButton = panel:WaitForChild("CloseButton") :: TextButton
	local content = panel:WaitForChild("Content") :: ScrollingFrame

	--------------------------------------------------------------------------
	-- Petites fabriques d'éléments (helper partagé UiFactory, mêmes styles)
	--------------------------------------------------------------------------

	local nextOrder = UiFactory.orderCounter()

	-- Les noms de nœuds et l'ordre d'affichage restent ceux du panneau Prestige.
	local function makeSection(title: string): TextLabel
		local order = nextOrder()
		return UiFactory.section(content, "Section_" .. order, order, title, 13, 22)
	end

	local function makeLabel(height: number, text: string?, color: Color3?): TextLabel
		local order = nextOrder()
		return UiFactory.rowLabel(content, "PrestigeLabel" .. order, order, height, text, color)
	end

	local function makeButton(height: number, text: string?): TextButton
		local order = nextOrder()
		return UiFactory.rowButton(content, "PrestigeButton" .. order, order, height, text)
	end

	local setButtonLook = UiFactory.setButtonLook

	--------------------------------------------------------------------------
	-- Construction du contenu du panneau Prestige
	--------------------------------------------------------------------------

	makeSection("FRANCHISE ACTUELLE")
	local stateLabel = makeLabel(32, "Chargement du prestige…", COLOR_TEXT_GOLD)
	stateLabel.Font = Enum.Font.BuilderSansBold

	makeSection("PRÉREQUIS POUR OUVRIR UNE NOUVELLE FRANCHISE")
	local reqLabels: { [string]: TextLabel } = {}
	for _, req in REQ_ORDER do
		reqLabels[req.id] = makeLabel(22, "…")
	end
	reqLabels["cash"] = makeLabel(22, "…")

	makeSection("NOUVELLE FRANCHISE : CE QUI CHANGE")
	local loseLabel = makeLabel(34, "", COLOR_MISSING)
	local keepLabel = makeLabel(34, "", COLOR_OK)
	local gainLabel = makeLabel(46, "", COLOR_TEXT_GOLD)

	local confirmButton = makeButton(46, "Ouvrir une nouvelle franchise")
	local cancelButton = makeButton(34, "Annuler")
	cancelButton.Visible = false

	makeSection("PERKS PERMANENTS (JETONS ÉTOILE ✦)")
	local perkButtons: { [string]: TextButton } = {}
	for _, perkId in Config.PRESTIGE_PERK_IDS do
		perkButtons[perkId] = makeButton(50, "…")
	end

	local bonusLabel = makeLabel(32, "")
	local noteLabel = makeLabel(
		40,
		"Le Prestige reconstruit ta pizzeria à zéro (décor, améliorations, recettes, employés) mais garde tous tes bonus permanents, tes gamepasses, tes quêtes, ta série quotidienne et tes statistiques.",
		COLOR_NOTE
	)
	for _, child in noteLabel:GetChildren() do
		if child:IsA("UITextSizeConstraint") then
			child.MaxTextSize = 11
		end
	end

	--------------------------------------------------------------------------
	-- État local
	--------------------------------------------------------------------------

	local confirmArmed = false
	local confirmToken = 0
	local notifiedRebirths: number? = nil
	local lastPerkClick = 0
	local panelOpen = false

	local function getLocalState(): LocalState
		local rebirths = math.max(0, math.floor(readNumberAttribute("Rebirths", 0)))
		local stars = math.max(0, math.floor(readNumberAttribute("PrestigeStars", 0)))
		local maxed = rebirths >= Config.Prestige.MAX_REBIRTHS
		local cost = Config.getPrestigeCost(rebirths)
		local allUpgrades = true
		local reqs: { ReqState } = {}
		for _, req in REQ_ORDER do
			local current = math.max(1, math.floor(readNumberAttribute(req.attr, 1)))
			if current < req.target then
				allUpgrades = false
			end
			table.insert(reqs, {
				id = req.id,
				label = req.label,
				current = current,
				target = req.target,
				isCash = false,
			})
		end
		table.insert(reqs, {
			id = "cash",
			label = "Cash disponible",
			current = math.min(money.Value, cost),
			target = cost,
			isCash = true,
		})
		return {
			rebirths = rebirths,
			stars = stars,
			maxed = maxed,
			cost = cost,
			reqs = reqs,
			canPrestige = not maxed and allUpgrades and money.Value >= cost,
		}
	end

	local function disarmConfirm()
		confirmToken += 1
		confirmArmed = false
	end

	--------------------------------------------------------------------------
	-- Affichage : bouton de la carte + panneau
	--------------------------------------------------------------------------

	local function refreshPrestigeButton()
		local state = getLocalState()
		-- Barre de progression vers le prochain Prestige : avancement des prérequis + aperçu
		-- exact des bonus permanents débloqués (Jetons Étoile et multiplicateur de revenus).
		local progress = Config.getPrestigeProgress({
			oven = readNumberAttribute("OvenLevel", 1),
			counter = readNumberAttribute("CounterLevel", 1),
			display = readNumberAttribute("DisplayLevel", 1),
			ovenSpeed = readNumberAttribute("OvenSpeedLevel", 1),
			terrace = readNumberAttribute("TerraceLevel", 1),
			tips = readNumberAttribute("TipsLevel", 1),
		}, money.Value, state.rebirths)
		local percent = math.floor(math.clamp(progress, 0, 1) * 100 + 0.5)
		-- Petit écran : la barre est masquée et le pourcentage passe dans le bouton Prestige
		-- pour garder la carte du HUD assez courte (le détail reste dans le panneau Prestige).
		local compact = card:GetAttribute("Compact") == true
		progressFrame.Visible = not compact
		local percentSuffix = if compact then string.format(" · %d %%", percent) else ""
		local function setButtonText(text: string)
			prestigeButton.Text = text .. percentSuffix
		end
		if state.maxed then
			setButtonText(string.format("★ Prestige max atteint · Franchise n° %d", state.rebirths))
			setButtonLook(prestigeButton, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
		elseif state.canPrestige then
			setButtonText(
				string.format(
					"★ Prestige disponible ! · Franchise n° %d → %d",
					state.rebirths,
					state.rebirths + 1
				)
			)
			setButtonLook(prestigeButton, COLOR_BUTTON_CLAIM, COLOR_TEXT_GOLD)
		else
			setButtonText(string.format("★ Prestige · Franchise n° %d", state.rebirths))
			setButtonLook(prestigeButton, COLOR_BUTTON_PRESTIGE, COLOR_TEXT_GOLD)
		end

		progressFill.Size = UDim2.fromScale(math.clamp(progress, 0.02, 1), 1)
		if state.maxed then
			progressLabel.Text = "★ Franchise au sommet · Prestige maximum atteint"
			progressLabel.TextColor3 = COLOR_TEXT_GOLD
			progressFill.BackgroundColor3 = COLOR_BUTTON_CLAIM
		else
			local nextRebirths = state.rebirths + 1
			local currentMultiplier = formatMultiplier(Config.getPrestigeRevenueMultiplier(state.rebirths))
			local nextMultiplier = formatMultiplier(Config.getPrestigeRevenueMultiplier(nextRebirths))
			local starsNext = Config.getPrestigeStarsReward(state.rebirths)
			local prefix = if state.canPrestige
				then "★ Prêt !"
				else string.format("★ Prestige n° %d :", nextRebirths)
			progressLabel.Text = string.format(
				"%s %d %% · +%d ✦ · revenus ×%s → ×%s",
				prefix,
				percent,
				starsNext,
				currentMultiplier,
				nextMultiplier
			)
			progressLabel.TextColor3 = if state.canPrestige then COLOR_TEXT_GOLD else Color3.fromRGB(232, 214, 255)
			progressFill.BackgroundColor3 = if state.canPrestige
				then COLOR_BUTTON_CLAIM
				else Color3.fromRGB(170, 120, 230)
		end

		-- Alerte unique quand le prestige devient possible pour ce niveau de franchise.
		if state.canPrestige and notifiedRebirths ~= state.rebirths then
			notifiedRebirths = state.rebirths
			NotificationController.showWithTitle(
				"★ Prestige disponible !",
				"Ouvre « ★ Prestige » pour ouvrir une nouvelle franchise et gagner des Jetons Étoile.",
				"reward",
				6
			)
			AudioController.play("reward")
		end
	end

	local refreshPanel: () -> ()

	local function refreshPerks(state: LocalState)
		local perks = readPerkLevels()
		for _, perkId in Config.PRESTIGE_PERK_IDS do
			local def = Config.getPrestigePerk(perkId)
			local button = perkButtons[perkId]
			if def and button then
				local level = perks[perkId] or 0
				if level >= def.maxLevel then
					button.Text = string.format(
						"%s · niv. %d/%d — niveau max\n%s",
						def.name,
						level,
						def.maxLevel,
						def.description
					)
					setButtonLook(button, COLOR_BUTTON_OWNED, COLOR_TEXT_ON)
				else
					local cost = Config.getPrestigePerkCost(perkId, level)
					local canBuy = state.stars >= cost
					button.Text = string.format(
						"%s · niv. %d → %d · %d ✦\n%s",
						def.name,
						level,
						level + 1,
						math.floor(cost),
						def.description
					)
					if canBuy then
						setButtonLook(button, COLOR_BUTTON_CLAIM, COLOR_TEXT_GOLD)
					else
						setButtonLook(button, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
					end
				end
			end
		end
	end

	refreshPanel = function()
		local state = getLocalState()
		local multiplier = Config.getPrestigeRevenueMultiplier(state.rebirths)
		local stateText = string.format(
			"Franchise n° %d · revenus ×%s · ✦ %d Jetons Étoile",
			state.rebirths,
			formatMultiplier(multiplier),
			state.stars
		)
		if state.maxed then
			stateText = stateText .. " · prestige max atteint"
		end
		stateLabel.Text = stateText

		-- 1. Prérequis : ✓ vert quand c'est bon, ✗ rouge avec le manque sinon.
		for _, req in state.reqs do
			local label = reqLabels[req.id]
			if label then
				local done = req.current >= req.target
				if req.isCash then
					label.Text = string.format(
						"%s %s : %s € / %s €",
						if done then "✓" else "✗",
						req.label,
						Config.formatMoney(req.current),
						Config.formatMoney(req.target)
					)
				else
					label.Text = string.format(
						"%s %s : niv. %d / %d",
						if done then "✓" else "✗",
						req.label,
						req.current,
						req.target
					)
				end
				label.TextColor3 = if done then COLOR_OK else COLOR_MISSING
			end
		end

		-- 2. Ce qui est perdu, gardé, gagné.
		local perks = readPerkLevels()
		local nextRebirths = math.min(state.rebirths + 1, Config.Prestige.MAX_REBIRTHS)
		local nextMultiplier = Config.getPrestigeRevenueMultiplier(nextRebirths)
		local starsNext = Config.getPrestigeStarsReward(state.rebirths)
		local startCash = Config.getPrestigeStartCash(perks)
		loseLabel.Text = "Perdu : cash, améliorations, recettes, employés et décor de cette pizzeria."
		keepLabel.Text =
			"Gardé : Rebirths, multiplicateurs, perks, cosmétiques, gamepasses, quêtes, série quotidienne et classement."
		if state.maxed then
			gainLabel.Text = "Prestige maximum atteint : ta franchise est au sommet !"
		else
			gainLabel.Text = string.format(
				"Gagné : franchise n° %d · revenus ×%s → ×%s · +%d ✦ Jetons Étoile · capital de départ : %s €",
				nextRebirths,
				formatMultiplier(multiplier),
				formatMultiplier(nextMultiplier),
				starsNext,
				Config.formatMoney(startCash)
			)
		end

		-- 3. Bouton de confirmation (deux temps : armer puis confirmer).
		if state.maxed then
			confirmButton.Text = "Prestige maximum atteint"
			setButtonLook(confirmButton, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
		elseif confirmArmed then
			confirmButton.Text =
				string.format("⚠ Confirmer : ouvrir la franchise n° %d (pizzeria remise à zéro)", nextRebirths)
			setButtonLook(confirmButton, COLOR_BUTTON_DANGER, COLOR_TEXT_ON)
		elseif state.canPrestige then
			confirmButton.Text = string.format("Ouvrir la franchise n° %d", nextRebirths)
			setButtonLook(confirmButton, COLOR_BUTTON_ON, COLOR_TEXT_ON)
		else
			confirmButton.Text = "Prérequis incomplets"
			setButtonLook(confirmButton, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
		end
		cancelButton.Visible = confirmArmed

		-- 4. Bonus permanents actuels.
		local employeeBonus = math.floor((Config.getPrestigeEmployeeSpeedMultiplier(perks) - 1) * 100 + 0.5)
		local tipBonus = math.floor((Config.getPrestigeTipMultiplier(perks) - 1) * 100 + 0.5)
		local cookReduction = math.floor((1 - Config.getPrestigeCookTimeMultiplier(perks)) * 100 + 0.5)
		local skin = Config.getPrestigeSignSkin(perks)
		local skinText = if skin == "neonSign" then "néon" elseif skin == "goldSign" then "dorée" else "standard"
		bonusLabel.Text = string.format(
			"Bonus permanents actuels : employés +%d %% · pourboires +%d %% · cuisson −%d %% · capital +%s € · enseigne %s",
			employeeBonus,
			tipBonus,
			cookReduction,
			Config.formatMoney(startCash),
			skinText
		)

		-- 5. Perks.
		refreshPerks(state)
	end

	local function setPrestigeOpen(open: boolean)
		panelOpen = open
		panel.Visible = open
		card.Visible = not open
		if open then
			for _, otherName in { "ShopPanel", "RetentionPanel", "LeaderboardPanel", "ReviewPanel" } do
				local other = hud:FindFirstChild(otherName)
				if other and other:IsA("Frame") then
					other.Visible = false
				end
			end
			disarmConfirm()
			refreshPanel()
		else
			disarmConfirm()
		end
	end

	--------------------------------------------------------------------------
	-- Clics
	--------------------------------------------------------------------------

	prestigeButton.Activated:Connect(function()
		EffectsController.bounce(prestigeButton)
		AudioController.play("click")
		if panelOpen then
			setPrestigeOpen(false)
		else
			setPrestigeOpen(true)
		end
	end)

	closeButton.Activated:Connect(function()
		AudioController.play("click")
		setPrestigeOpen(false)
	end)

	confirmButton.Activated:Connect(function()
		EffectsController.bounce(confirmButton)
		local state = getLocalState()
		if state.maxed then
			AudioController.play("error")
			NotificationController.show("Prestige maximum atteint : ta franchise est au sommet !", "info")
			return
		end
		if not state.canPrestige then
			AudioController.play("error")
			local missing: ReqState? = nil
			for _, req in state.reqs do
				if req.current < req.target then
					missing = req
					break
				end
			end
			if missing then
				if missing.isCash then
					NotificationController.show(
						string.format(
							"Il manque %s € pour ouvrir une nouvelle franchise.",
							Config.formatMoney(missing.target - money.Value)
						),
						"error"
					)
				else
					NotificationController.show(
						string.format(
							"%s doit être au niveau %d (actuellement %d).",
							missing.label,
							missing.target,
							missing.current
						),
						"error"
					)
				end
			else
				NotificationController.show("Prérequis incomplets.", "error")
			end
			return
		end

		if not confirmArmed then
			-- Premier clic : on demande une confirmation claire (deuxième clic sous 6 secondes).
			-- Un seul callback différé annule la confirmation : aucune boucle de polling permanente.
			confirmArmed = true
			confirmToken += 1
			local token = confirmToken
			task.delay(CONFIRM_DELAY, function()
				if token == confirmToken and confirmArmed then
					disarmConfirm()
					if panelOpen then
						refreshPanel()
					end
				end
			end)
			AudioController.play("click")
			refreshPanel()
			return
		end

		-- Deuxième clic : demande envoyée au serveur, qui vérifie tout et décide.
		disarmConfirm()
		AudioController.play("prestigePerk")
		confirmButton.Text = "Ouverture de la nouvelle franchise…"
		setButtonLook(confirmButton, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
		RequestPrestige:FireServer()
	end)

	cancelButton.Activated:Connect(function()
		AudioController.play("click")
		disarmConfirm()
		refreshPanel()
	end)

	for _, perkId in Config.PRESTIGE_PERK_IDS do
		local button = perkButtons[perkId]
		button.Activated:Connect(function()
			EffectsController.bounce(button)
			local now = os.clock()
			if now - lastPerkClick < Config.Prestige.PERK_COOLDOWN_SECONDS then
				return
			end
			lastPerkClick = now

			local def = Config.getPrestigePerk(perkId)
			if not def then
				return
			end
			local perks = readPerkLevels()
			local level = perks[perkId] or 0
			if level >= def.maxLevel then
				AudioController.play("click")
				NotificationController.show(string.format("%s est déjà au niveau maximum.", def.name), "info")
				return
			end
			local stars = math.max(0, math.floor(readNumberAttribute("PrestigeStars", 0)))
			local cost = Config.getPrestigePerkCost(perkId, level)
			if stars < cost then
				AudioController.play("error")
				NotificationController.show(
					string.format(
						"Il manque %d ✦ Jetons Étoile pour %s (coût : %d ✦).",
						math.floor(cost - stars),
						def.name,
						math.floor(cost)
					),
					"error"
				)
				return
			end
			AudioController.play("click")
			RequestPrestigePerk:FireServer(perkId)
		end)
	end

	--------------------------------------------------------------------------
	-- Messages du serveur
	--------------------------------------------------------------------------

	PrestigeUpdate.OnClientEvent:Connect(function(payload: any)
		-- Refus du serveur (prérequis, cooldown, distance, achat impossible) : on informe et on débloque.
		if type(payload) == "table" and payload.ok == false then
			local reason = if type(payload.reason) == "string" then payload.reason else "Action refusée."
			NotificationController.show(reason, "error", 4)
			AudioController.play("error")
			disarmConfirm()
			refreshPrestigeButton()
			if panelOpen then
				refreshPanel()
			end
			return
		end
		-- Le serveur a fait évoluer l'état (achat, prestige, perk) : on rafraîchit tout.
		refreshPrestigeButton()
		if panelOpen then
			refreshPanel()
		end
	end)

	PrestigeCelebration.OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local rebirths = if type(payload.rebirths) == "number" then math.max(0, math.floor(payload.rebirths)) else 0
		local starsEarned = if type(payload.starsEarned) == "number"
			then math.max(0, math.floor(payload.starsEarned))
			else 0
		local multiplier = if type(payload.multiplier) == "number" then payload.multiplier else 1
		local startCash = if type(payload.startCash) == "number" then math.max(0, math.floor(payload.startCash)) else 0
		local plotCenter: Vector3? = nil
		if typeof(payload.plotCenter) == "Vector3" then
			plotCenter = payload.plotCenter
		end

		disarmConfirm()
		setPrestigeOpen(false)
		CelebrationView.play(hud, rebirths, starsEarned, multiplier, startCash, plotCenter)
		notifiedRebirths = rebirths
		refreshPrestigeButton()
	end)

	--------------------------------------------------------------------------
	-- Surveillance des attributs et boucle légère
	--------------------------------------------------------------------------

	local function onStateChanged()
		refreshPrestigeButton()
		if panelOpen then
			refreshPanel()
		end
	end

	for _, attributeName in
		{
			"Rebirths",
			"PrestigeStars",
			"OvenLevel",
			"CounterLevel",
			"DisplayLevel",
			"OvenSpeedLevel",
			"TerraceLevel",
			"TipsLevel",
		}
	do
		player:GetAttributeChangedSignal(attributeName):Connect(onStateChanged)
	end
	for _, perkId in Config.PRESTIGE_PERK_IDS do
		player:GetAttributeChangedSignal("Perk_" .. perkId):Connect(onStateChanged)
	end
	money:GetPropertyChangedSignal("Value"):Connect(onStateChanged)
	card:GetAttributeChangedSignal("Compact"):Connect(onStateChanged)

	refreshPrestigeButton()
end

return PrestigeController

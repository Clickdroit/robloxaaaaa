--!strict
--[[
	Hud (script client) — point d'entrée léger
	- initialise les contrôleurs : effets, audio, notifications, guide de démarrage, boutique ;
	- affiche les données décidées par le serveur (argent, niveaux, pizzas prêtes, commandes) ;
	- transmet les demandes d'amélioration (RequestUpgrade) ;
	- écoute SaleCompleted (message serveur -> client) pour les effets de paiement ;
	- écoute EventNotice (Rush du Midi, Heure VIP, Critique Gastronomique) pour afficher les bannières
	  et le compte à rebours de l'événement en cours ;
	- laisse RetentionController gérer les récompenses quotidiennes, les quêtes, le classement
	  du serveur et les avis des visiteurs.

	Le client ne calcule jamais l'argent gagné et ne décide jamais d'un achat.
	Il adapte aussi la carte à la taille de l'écran (téléphone, tablette, ordinateur).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

-- Contrôleurs client (dossier StarterPlayerScripts/Controllers).
local Controllers = script.Parent:WaitForChild("Controllers")

-- Tous les require() sont regroupés ici, avant les RemoteEvents.
local Config = require(Shared:WaitForChild("Config"))
local AudioController = require(Controllers:WaitForChild("AudioController"))
local EffectsController = require(Controllers:WaitForChild("EffectsController"))
local NotificationController = require(Controllers:WaitForChild("NotificationController"))
local OnboardingController = require(Controllers:WaitForChild("OnboardingController"))
local PrestigeController = require(Controllers:WaitForChild("PrestigeController"))
local RetentionController = require(Controllers:WaitForChild("RetentionController"))
local ShopController = require(Controllers:WaitForChild("ShopController"))
local NpcController = require(Controllers:WaitForChild("NpcController"))
local OvenFlameController = require(Controllers:WaitForChild("OvenFlameController"))
local ConstructionHologramController = require(Controllers:WaitForChild("ConstructionHologramController"))
local PlotSelectionController = require(Controllers:WaitForChild("PlotSelectionController"))
local CityController = require(Controllers:WaitForChild("CityController"))

local RequestUpgrade = Remotes:WaitForChild("RequestUpgrade") :: RemoteEvent
-- Effets éphémères (texte 3D, particules, bannière, son) : envoi non fiable, payload < 1000 octets.
-- Une perte de paquet ne change jamais l'état du jeu (argent via leaderstats, événements côté serveur).
local SaleCompleted = Remotes:WaitForChild("SaleCompleted") :: UnreliableRemoteEvent
local EventNotice = Remotes:WaitForChild("EventNotice") :: UnreliableRemoteEvent

-- Les éléments de l'interface (créés dans StarterGui/HudGui).
local hud = playerGui:WaitForChild("HudGui") :: ScreenGui
local card = hud:WaitForChild("MainCard") :: Frame
local moneyCaption = card:WaitForChild("MoneyCaption") :: TextLabel
local moneyLabel = card:WaitForChild("MoneyLabel") :: TextLabel
local moneyBadge = moneyLabel:WaitForChild("MoneyBadge") :: Frame
local divider = card:WaitForChild("Divider") :: Frame
local eventLabel = card:WaitForChild("EventLabel") :: TextLabel
local guideLabel = card:WaitForChild("GuideLabel") :: TextLabel
local ratingLabel = card:WaitForChild("RatingLabel") :: TextLabel
local readyLabel = card:WaitForChild("ReadyLabel") :: TextLabel
local shopButton = card:WaitForChild("ShopButton") :: TextButton
local prestigeButton = card:WaitForChild("PrestigeButton") :: TextButton
local saveWarningLabel = card:WaitForChild("SaveWarningLabel") :: TextLabel
local upgradeOvenButton = card:WaitForChild("UpgradeOvenButton") :: TextButton
local upgradeCounterButton = card:WaitForChild("UpgradeCounterButton") :: TextButton
local upgradeDisplayButton = card:WaitForChild("UpgradeDisplayButton") :: TextButton
local padding = card:WaitForChild("UIPadding") :: UIPadding
local layout = card:WaitForChild("UIListLayout") :: UIListLayout
local popupLabel = hud:WaitForChild("PopupLabel") :: TextLabel

local upgradeButtons: { [string]: TextButton } = {
	oven = upgradeOvenButton,
	counter = upgradeCounterButton,
	display = upgradeDisplayButton,
}

-- Démarrage des contrôleurs : sons, bannières, guide visuel.
AudioController.init()
NotificationController.init(hud)
OnboardingController.init({
	oven = upgradeOvenButton,
	counter = upgradeCounterButton,
	display = upgradeDisplayButton,
	shop = shopButton,
}, guideLabel)
-- PNJ (clients et employés) : états de Humanoid désactivés et animation locale près de la caméra.
NpcController.init()
-- Flammes des fours : vacillement local de la lumière du feu (purement visuel).
OvenFlameController.init()
-- Aperçu holographique des emplacements de construction (purement visuel, un seul à la fois).
ConstructionHologramController.init()
-- Sélection du terrain en grille 2x4 à l'arrivée du joueur.
PlotSelectionController.init(hud)
-- Ville vivante : véhicules et piétons animés localement (calcul déterministe).
task.spawn(function()
	local ok, err = pcall(CityController.init)
	if not ok then
		warn("CityController : " .. tostring(err))
	end
end)

-- L'argent est dans leaderstats ("Argent"), rempli par le serveur.
local leaderstats = player:WaitForChild("leaderstats")
local money = leaderstats:WaitForChild("Argent") :: IntValue

-- Boutique : recettes à débloquer, employés, améliorations du restaurant.
ShopController.init(hud, card, money)

-- Rétention et social : récompenses quotidiennes, quêtes, classement du serveur et avis.
RetentionController.init(hud, card)

-- Prestige / Rebirth : prérequis, confirmation en deux temps, perks et célébration.
PrestigeController.init(hud, card, money)

-- Réglages de mise en page.
local CARD_MARGIN = 12 -- marge entre la carte et les bords de l'écran
local CARD_TOP_COMPACT = 6 -- marge haute en mode compact
local CARD_TOP_NORMAL = 12 -- marge haute en mode normal
local SMALL_SCREEN = 500 -- en dessous de 500 pixels de large ou de haut : mode compact
local WIDE_SCREEN = 900 -- au-dessus : les bannières restent en haut au centre, sans gêner la carte
local LANDSCAPE_MIN_WIDTH = 640 -- téléphone en paysage : les bannières se placent à droite de la carte
local TOAST_GAP = 8 -- espace entre la carte et les bannières sur écran étroit

-- Couleurs des boutons selon qu'on peut acheter ou non.
local COLOR_BUTTON_ON = Color3.fromRGB(196, 76, 38)
local COLOR_BUTTON_OFF = Color3.fromRGB(82, 70, 64)
local COLOR_TEXT_ON = Color3.fromRGB(255, 255, 255)
local COLOR_TEXT_OFF = Color3.fromRGB(205, 196, 188)

-- Vrai si l'écran est petit (mode compact).
local isCompact = false

-- Couleurs et animation du popup d'argent.
local COLOR_POPUP_GAIN = Color3.fromRGB(102, 230, 115)
local COLOR_POPUP_SPEND = Color3.fromRGB(240, 95, 85)
-- Couleurs de la ligne de note (étoiles, service, propreté, décor).
local COLOR_RATING_GOOD = Color3.fromRGB(255, 214, 120)
local COLOR_RATING_LOW = Color3.fromRGB(244, 148, 120)
local COLOR_RATING_GOLD = Color3.fromRGB(255, 224, 110)

-- Seuils de la note globale : au-dessus de 4,5 ★, clients VIP plus fréquents et pourboires renforcés.
local RATING_HIGH_THRESHOLD = 4.5
local RATING_OK_THRESHOLD = 3.5
local activePopupTween: Tween? = nil
local lastMoney: number? = nil
local lastOvenLevel: number? = nil
local lastCounterLevel: number? = nil
local lastDisplayLevel: number? = nil
local lastReady: number? = nil
local lastVip: number? = nil
local lastSaveFailed = false

-- État de chaque amélioration, mis à jour par refreshOven et lu au clic.
type UpgradeStatus = {
	label: string,
	price: number,
	maxed: boolean,
	canAfford: boolean,
}

type UpgradeInfo = {
	id: string,
	label: string,
	level: number,
	maxLevel: number,
	price: number,
}

local upgradeStatus: { [string]: UpgradeStatus } = {
	oven = { label = "Four", price = 0, maxed = false, canAfford = false },
	counter = { label = "Comptoir", price = 0, maxed = false, canAfford = false },
	display = { label = "Présentoir", price = 0, maxed = false, canAfford = false },
}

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
	popupLabel.Text = string.format("%s%s", prefix, Config.formatMoney(math.abs(delta)))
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
	moneyLabel.Text = Config.formatMoney(current) .. ""

	if lastMoney ~= nil then
		local delta = current - lastMoney
		if delta ~= 0 then
			showMoneyPopup(delta)
			-- Plus le gain est gros, plus le badge d'argent rebondit fort.
			EffectsController.bounce(moneyBadge, 1 + math.clamp(math.abs(delta) / 250, 0, 0.7))
			if delta > 0 then
				-- Seul un client qui paie fait augmenter l'argent : son de caisse.
				AudioController.play("cashRegister")
			end
		end
	end
	lastMoney = current
end

-- Change les couleurs d'un bouton (actif = assez d'argent, inactif = grisé).
local function setButtonLook(button: TextButton, enabled: boolean)
	button.BackgroundColor3 = if enabled then COLOR_BUTTON_ON else COLOR_BUTTON_OFF
	button.TextColor3 = if enabled then COLOR_TEXT_ON else COLOR_TEXT_OFF
end

-- Met tous les boutons dans le même état (chargement ou attente) et les rend non cliquables.
local function setAllButtons(text: string)
	for _, button in upgradeButtons do
		button.Text = text
		setButtonLook(button, false)
		button.Active = false
	end
end

-- Met à jour un bouton d'amélioration (texte, niveau max, prix, couleurs).
-- Le bouton reste cliquable dès que le joueur a une parcelle : un clic sans assez d'argent
-- affiche un message et joue le son d'erreur (le serveur reste seul juge de l'achat).
local function updateUpgradeButton(info: UpgradeInfo, available: number)
	local button = upgradeButtons[info.id]
	local status = upgradeStatus[info.id]
	local canAfford = available >= info.price
	status.label = info.label
	status.price = info.price
	if info.level >= info.maxLevel then
		button.Text = string.format("%s niv. %d · niveau max", info.label, info.level)
		status.maxed = true
		status.canAfford = false
		setButtonLook(button, false)
	else
		button.Text = string.format(
			"%s niv. %d → %d · %s",
			info.label,
			info.level,
			info.level + 1,
			Config.formatMoney(info.price)
		)
		status.maxed = false
		status.canAfford = canAfford
		setButtonLook(button, canAfford)
	end
	button.Active = true
end

-- Lit un attribut de niveau (1 par défaut si absent ou invalide).
local function readLevelAttribute(attributeName: string): number
	local raw = player:GetAttribute(attributeName)
	if typeof(raw) == "number" and raw >= 1 then
		return math.floor(raw)
	end
	return 1
end

-- Affiche les niveaux, les pizzas prêtes et met les trois boutons à jour.
local function refreshOven()
	local rawLevel = player:GetAttribute("OvenLevel")

	if rawLevel == nil then
		-- Le serveur n'a pas encore créé la parcelle.
		readyLabel.Text = ""
		setAllButtons("Chargement…")
		return
	end

	if rawLevel == 0 then
		if player:GetAttribute("StartupActive") == true then
			-- Terrain vide : pas encore de service ouvert, on affiche la consigne de démarrage.
			local text = player:GetAttribute("StartupText")
			readyLabel.Text = if typeof(text) == "string" then text else "Terrain vide…"
			setAllButtons("Terrain vide…")
			return
		end
		-- Toutes les parcelles sont prises : le joueur attend son tour.
		readyLabel.Text = ""
		setAllButtons("Indisponible")
		return
	end

	if typeof(rawLevel) ~= "number" then
		-- Valeur inattendue : on ne touche à rien.
		return
	end

	local ovenLevel: number = math.floor(rawLevel)
	local counterLevel = readLevelAttribute("CounterLevel")
	local displayLevel = readLevelAttribute("DisplayLevel")
	local ovenSpeedLevel = readLevelAttribute("OvenSpeedLevel")

	-- Un son et une bannière quand l'un des trois niveaux augmente
	-- (on ignore le premier affichage de chaque attribut).
	local upgradedId: string? = nil
	local newLevel = 0
	if lastOvenLevel ~= nil and ovenLevel > lastOvenLevel then
		upgradedId = "Four"
		newLevel = ovenLevel
	elseif lastCounterLevel ~= nil and counterLevel > lastCounterLevel then
		upgradedId = "Comptoir"
		newLevel = counterLevel
	elseif lastDisplayLevel ~= nil and displayLevel > lastDisplayLevel then
		upgradedId = "Présentoir"
		newLevel = displayLevel
	end
	if upgradedId then
		AudioController.play("upgrade")
		NotificationController.show(
			string.format("Amélioration achetée : %s niveau %d !", upgradedId, newLevel),
			"success"
		)
	end
	lastOvenLevel = ovenLevel
	lastCounterLevel = counterLevel
	lastDisplayLevel = displayLevel

	local capacity = Config.getMaxReady(displayLevel)
	local rawReady = player:GetAttribute("ReadyPizzas")
	local ready = 0
	if typeof(rawReady) == "number" then
		ready = math.clamp(math.floor(rawReady), 0, capacity)
	end

	-- Commandes en attente : clients déjà arrivés ou en route, pas encore servis.
	local rawPending = player:GetAttribute("PendingOrders")
	local pending = 0
	if typeof(rawPending) == "number" then
		pending = math.max(0, math.floor(rawPending))
	end

	-- Clients VIP en attente (attribut décidé par le serveur).
	local rawVip = player:GetAttribute("VipOrders")
	local vipCount = 0
	if typeof(rawVip) == "number" then
		vipCount = math.max(0, math.floor(rawVip))
	end

	-- Une nouvelle pizza vient d'être cuite : ding, particules, texte 3D et bannière.
	if lastReady ~= nil and ready > lastReady then
		AudioController.play("ovenDing")
		NotificationController.show("Pizza prête !", "success")
		EffectsController.onPizzaReady()
		EffectsController.pulse(readyLabel)
	end
	lastReady = ready

	-- Un client VIP vient d'arriver : bannière dorée.
	if lastVip ~= nil and vipCount > lastVip then
		NotificationController.show("Client VIP arrivé !", "reward")
	end
	lastVip = vipCount

	-- Exemple affiché : la première commande du menu (Margherita), aux niveaux actuels.
	local exampleOrder = Config.ORDERS[1]
	local exampleCookText = Config.formatInterval(Config.getCookTenths(exampleOrder, counterLevel, ovenSpeedLevel))
	local examplePriceText = Config.formatMoney(Config.getOrderPrice(exampleOrder, ovenLevel))

	if isCompact then
		readyLabel.Text = string.format("%d/%d · %d en attente · %s", ready, capacity, pending, examplePriceText)
	else
		readyLabel.Text = string.format(
			"Pizzas prêtes : %d/%d · en attente : %d\n%s : %s · %s",
			ready,
			capacity,
			pending,
			exampleOrder.name,
			exampleCookText,
			examplePriceText
		)
	end

	local available = money.Value
	local infos: { UpgradeInfo } = {
		{
			id = "oven",
			label = "Four",
			level = ovenLevel,
			maxLevel = Config.MAX_OVEN_LEVEL,
			price = Config.getOvenPrice(ovenLevel),
		},
		{
			id = "counter",
			label = "Comptoir",
			level = counterLevel,
			maxLevel = Config.COUNTER_MAX_LEVEL,
			price = Config.getCounterPrice(counterLevel),
		},
		{
			id = "display",
			label = "Présentoir",
			level = displayLevel,
			maxLevel = Config.DISPLAY_MAX_LEVEL,
			price = Config.getDisplayPrice(displayLevel),
		},
	}
	for _, info in infos do
		updateUpgradeButton(info, available)
	end
end

-- Dernière note affichée : sert à détecter une hausse ou une baisse de la note globale.
local lastRatingShown: number? = nil
local lastRatingToastAt = 0
local highRatingAnnounced = false

-- Note en une ligne : « ★ 4,6 · Service 82 % · Propreté 100 % · Déco 64 % · VIP ×1,60 ».
-- Le joueur voit d'un coup d'œil ce qui fait monter (servir vite, débarrasser, améliorer)
-- ou baisser (clients partis sans payer, tables sales) sa note.
local function refreshRating()
	local rawLevel = player:GetAttribute("OvenLevel")
	if typeof(rawLevel) ~= "number" or rawLevel <= 0 then
		ratingLabel.Text = ""
		return
	end
	local rawRating = player:GetAttribute("Rating")
	if typeof(rawRating) ~= "number" then
		return
	end
	local rating: number = rawRating
	local function readScore(name: string, fallback: number): number
		local raw = player:GetAttribute(name)
		if typeof(raw) == "number" then
			return math.clamp(math.floor(raw + 0.5), 0, 100)
		end
		return fallback
	end
	local service = readScore("ServiceScore", 55)
	local clean = readScore("Cleanliness", 100)
	local decor = readScore("DecorScore", 0)
	local rawVip = player:GetAttribute("VipBonus")
	local vipPercent = if typeof(rawVip) == "number" then math.max(100, math.floor(rawVip + 0.5)) else 100
	local ratingText = (string.gsub(string.format("%.1f", rating), "%.", ","))

	-- Petit écran : libellés abrégés pour tenir sur une seule ligne.
	local text = if isCompact
		then string.format("★ %s · Svc %d%% · Propr. %d%% · Déco %d%%", ratingText, service, clean, decor)
		else string.format(
			"★ %s · Service %d %% · Propreté %d %% · Déco %d %%",
			ratingText,
			service,
			clean,
			decor
		)
	if vipPercent > 100 then
		text = string.format("%s · VIP ×%d,%02d", text, math.floor(vipPercent / 100), vipPercent % 100)
	end
	ratingLabel.Text = text
	if rating >= RATING_HIGH_THRESHOLD then
		ratingLabel.TextColor3 = COLOR_RATING_GOLD
	elseif rating >= RATING_OK_THRESHOLD then
		ratingLabel.TextColor3 = COLOR_RATING_GOOD
	else
		ratingLabel.TextColor3 = COLOR_RATING_LOW
	end

	local previous = lastRatingShown
	lastRatingShown = rating
	if previous == nil then
		return
	end
	-- Toute hausse fait pulser la ligne ; seules les hausses nettes (≥ 0,1 ★) jouent le son et
	-- affichent une bannière, au plus une fois toutes les 6 s, pour ne pas noyer les événements.
	local delta = rating - previous
	if delta >= 0.05 then
		EffectsController.pulse(ratingLabel)
		local now = os.clock()
		if delta >= 0.1 and now - lastRatingToastAt >= 6 then
			lastRatingToastAt = now
			AudioController.play("starUp")
			NotificationController.show(string.format("Nouvelle note : ★ %s !", ratingText), "reward", 2.6)
		end
	end
	if rating >= RATING_HIGH_THRESHOLD and not highRatingAnnounced then
		highRatingAnnounced = true
		NotificationController.showWithTitle(
			"Note ★ 4,5 atteinte !",
			"Clients VIP plus fréquents et pourboires renforcés.",
			"reward",
			5
		)
		AudioController.play("reward")
	elseif rating < RATING_OK_THRESHOLD - 0.3 then
		highRatingAnnounced = false
	end
end

-- Affiche un avertissement si le serveur n'a pas pu charger la fiche du joueur.
local function refreshSaveWarning()
	local failed = player:GetAttribute("SaveFailed") == true
	saveWarningLabel.Visible = failed
	if failed and not lastSaveFailed then
		NotificationController.show("Sauvegarde impossible : ta progression ne sera pas enregistrée.", "warning", 5)
	end
	lastSaveFailed = failed
end

-- Place les bannières selon l'écran :
-- - téléphone en paysage : à droite de la carte (la hauteur est trop courte pour empiler dessous) ;
-- - grand écran : en haut au centre ;
-- - sinon (portrait, tablette) : juste sous la carte pour ne rien masquer.
local function updateToastOffset()
	local screenSize = hud.AbsoluteSize
	if screenSize.Y < SMALL_SCREEN and screenSize.X >= LANDSCAPE_MIN_WIDTH then
		NotificationController.setPlacement("right", CARD_TOP_COMPACT)
	elseif screenSize.X >= WIDE_SCREEN then
		NotificationController.setPlacement("center", CARD_TOP_NORMAL)
	else
		local cardBottom = (card.AbsolutePosition.Y - hud.AbsolutePosition.Y) + card.AbsoluteSize.Y
		NotificationController.setPlacement("center", math.floor(cardBottom + TOAST_GAP))
	end
end

-- Adapte la carte à la taille de l'écran (téléphone, tablette, ordinateur).
local function applyLayout()
	local screenSize = hud.AbsoluteSize
	isCompact = screenSize.X < SMALL_SCREEN or screenSize.Y < SMALL_SCREEN

	-- 1. Largeur en Scale (toute la largeur utile moins les marges), plafonnée à 300 px
	--    par le UISizeConstraint de MainCard. La carte reste en haut à gauche.
	card.Size = UDim2.new(1, -CARD_MARGIN * 2, 0, 0)
	card.Position = UDim2.fromOffset(CARD_MARGIN, if isCompact then CARD_TOP_COMPACT else CARD_TOP_NORMAL)

	-- 2. Marges intérieures et espace entre les lignes.
	local paddingPx = if isCompact then 6 else 12
	padding.PaddingTop = UDim.new(0, paddingPx)
	padding.PaddingBottom = UDim.new(0, paddingPx)
	padding.PaddingLeft = UDim.new(0, paddingPx)
	padding.PaddingRight = UDim.new(0, paddingPx)
	layout.Padding = UDim.new(0, if isCompact then 3 else 6)

	-- 3. Petit écran : on cache le décor et on réduit le montant d'argent.
	--    Les boutons gardent leur hauteur confortable (52 px) pour rester faciles à toucher.
	moneyCaption.Visible = not isCompact
	divider.Visible = not isCompact
	moneyLabel.TextSize = if isCompact then 26 else 30
	moneyLabel.Size = UDim2.new(1, 0, 0, if isCompact then 32 else 38)

	-- 4. Le texte des pizzas tient sur une seule ligne en mode compact
	--    (le texte est en TextScaled : il s'adapte tout seul à la largeur disponible).
	readyLabel.TextWrapped = not isCompact
	readyLabel.Size = UDim2.new(1, 0, 0, if isCompact then 16 else 32)

	-- 4b. Bandeau d'événement en cours, note et consigne du guide : compacts sur petit écran.
	eventLabel.TextSize = if isCompact then 11 else 12
	eventLabel.Size = UDim2.new(1, 0, 0, if isCompact then 14 else 18)
	guideLabel.TextSize = if isCompact then 11 else 13
	guideLabel.Size = UDim2.new(1, 0, 0, if isCompact then 20 else 30)
	ratingLabel.TextSize = if isCompact then 10 else 12
	ratingLabel.Size = UDim2.new(1, 0, 0, if isCompact then 14 else 18)
	prestigeButton.Size = UDim2.new(1, 0, 0, if isCompact then 32 else 40)

	-- 4c. Boutons : un peu plus bas en mode compact (46 px, au-dessus de la cible tactile de 44 px)
	--     pour que toute la carte (note et Prestige compris) tienne sur un écran de 360 px de haut.
	local upgradeHeight = if isCompact then 46 else 52
	for _, button in { upgradeOvenButton, upgradeCounterButton, upgradeDisplayButton } do
		button.Size = UDim2.new(1, 0, 0, upgradeHeight)
	end
	shopButton.Size = UDim2.new(1, 0, 0, if isCompact then 40 else 44)

	-- 5. L'avertissement de sauvegarde reste lisible en mode compact.
	saveWarningLabel.TextSize = if isCompact then 11 else 12
	saveWarningLabel.Size = UDim2.new(1, 0, 0, if isCompact then 28 else 32)

	-- Indique aux contrôleurs (barre de Prestige) si la carte est en mode compact.
	card:SetAttribute("Compact", isCompact)
	refreshOven()
	refreshRating()
	updateToastOffset()
end

-- Clic sur un bouton d'amélioration : retour immédiat (rebond + son) puis demande au serveur.
local function onUpgradeClicked(id: string, button: TextButton)
	EffectsController.bounce(button)
	AudioController.play("click")

	local rawLevel = player:GetAttribute("OvenLevel")
	if typeof(rawLevel) ~= "number" or rawLevel <= 0 then
		return
	end

	local status = upgradeStatus[id]
	if status.maxed then
		NotificationController.show(string.format("%s est déjà au niveau maximum.", status.label), "info")
		return
	end
	if not status.canAfford then
		AudioController.play("error")
		local missing = math.max(0, status.price - money.Value)
		if missing > 0 then
			NotificationController.show(
				string.format("Pas assez d'argent : il manque %s", Config.formatMoney(missing)),
				"error"
			)
		else
			NotificationController.show("Pas assez d'argent", "error")
		end
		return
	end

	-- Le serveur vérifie tout (prix, niveau, argent) : le client envoie seulement l'axe.
	RequestUpgrade:FireServer(id)
end

upgradeOvenButton.Activated:Connect(function()
	onUpgradeClicked("oven", upgradeOvenButton)
end)
upgradeCounterButton.Activated:Connect(function()
	onUpgradeClicked("counter", upgradeCounterButton)
end)
upgradeDisplayButton.Activated:Connect(function()
	onUpgradeClicked("display", upgradeDisplayButton)
end)

-- À chaque changement d'argent, on rafraîchit l'affichage.
money:GetPropertyChangedSignal("Value"):Connect(function()
	refreshMoney()
	refreshOven()
end)

-- À chaque changement de niveau, de pizzas prêtes ou de clients (décidé par le serveur), on rafraîchit.
player:GetAttributeChangedSignal("OvenLevel"):Connect(refreshOven)
player:GetAttributeChangedSignal("CounterLevel"):Connect(refreshOven)
player:GetAttributeChangedSignal("DisplayLevel"):Connect(refreshOven)
player:GetAttributeChangedSignal("OvenSpeedLevel"):Connect(refreshOven)
player:GetAttributeChangedSignal("ReadyPizzas"):Connect(refreshOven)
player:GetAttributeChangedSignal("PendingOrders"):Connect(refreshOven)
player:GetAttributeChangedSignal("VipOrders"):Connect(refreshOven)
-- Contrats de lancement (parcelle en chantier) : la ligne du HUD suit le contrat en cours.
player:GetAttributeChangedSignal("StartupText"):Connect(refreshOven)
player:GetAttributeChangedSignal("StartupActive"):Connect(refreshOven)

-- Si le serveur signale que la fiche n'a pas pu être chargée, on affiche l'avertissement.
player:GetAttributeChangedSignal("SaveFailed"):Connect(refreshSaveWarning)

-- Note globale et ses composantes (service, propreté, décor, bonus VIP) : ligne du HUD.
for _, attributeName in
	{ "OvenLevel", "Rating", "RatingCount", "ServiceScore", "Cleanliness", "DecorScore", "VipBonus" }
do
	player:GetAttributeChangedSignal(attributeName):Connect(refreshRating)
end

-- Paiement d'un client : le serveur prévient uniquement le propriétaire pour les effets 3D.
SaleCompleted.OnClientEvent:Connect(function(amount: any, price: any, tip: any, vip: any, position: any, badge: any)
	if typeof(amount) ~= "number" or typeof(tip) ~= "number" then
		return
	end
	if typeof(position) ~= "Vector3" then
		return
	end
	local badgeText = if typeof(badge) == "string" then badge else ""
	local priceNumber = if typeof(price) == "number" then price else 0
	EffectsController.onSale(position, amount, tip, vip == true, badgeText, priceNumber)
	-- Gros pourboire, client VIP ou critique : son dédié en plus de la caisse.
	if tip >= math.max(12, priceNumber * 0.6) or vip == true then
		task.delay(0.12, function()
			AudioController.play("bigTip")
		end)
	end
end)

-- Événements dynamiques du serveur (Rush du Midi, Heure VIP, Critique Gastronomique) :
-- bannière d'information + bandeau « événement en cours » avec compte à rebours dans la carte.
type ActiveEvent = {
	name: string,
	endsAt: number,
}
local activeEvents: { [string]: ActiveEvent } = {}
local activeEventOrder: { string } = {}

local function formatEventRemaining(seconds: number): string
	local total = math.max(0, math.floor(seconds + 0.5))
	if total >= 60 then
		return string.format("%d min %02d s", math.floor(total / 60), total % 60)
	end
	return string.format("%d s", total)
end

-- Retire une clé de l'ordre d'affichage (évite les doublons quand un événement revient).
local function removeEventFromOrder(key: string)
	for index = #activeEventOrder, 1, -1 do
		if activeEventOrder[index] == key then
			table.remove(activeEventOrder, index)
		end
	end
end

local function refreshEventLabel()
	local parts: { string } = {}
	local now = os.clock()
	-- Retire les événements terminés (et leur clé de l'ordre) avant d'assembler le bandeau.
	for index = #activeEventOrder, 1, -1 do
		local key = activeEventOrder[index]
		local ev = activeEvents[key]
		if ev == nil or ev.endsAt <= now then
			activeEvents[key] = nil
			table.remove(activeEventOrder, index)
		end
	end
	for _, key in activeEventOrder do
		local ev = activeEvents[key]
		if ev then
			table.insert(parts, string.format("%s · %s", ev.name, formatEventRemaining(ev.endsAt - now)))
		end
	end
	if #parts > 0 then
		eventLabel.Text = "⏳ " .. table.concat(parts, "  |  ")
		eventLabel.Visible = true
	else
		eventLabel.Text = ""
		eventLabel.Visible = false
	end
end

EventNotice.OnClientEvent:Connect(function(kind: any, title: any, message: any, duration: any)
	if type(kind) ~= "string" or type(title) ~= "string" or type(message) ~= "string" then
		return
	end
	local seconds = if type(duration) == "number" and duration > 0 then duration else 0
	local function startEvent(key: string, fallbackDuration: number)
		removeEventFromOrder(key)
		table.insert(activeEventOrder, key)
		activeEvents[key] = { name = title, endsAt = os.clock() + (if seconds > 0 then seconds else fallbackDuration) }
		refreshEventLabel()
	end
	local function stopEvent(key: string)
		activeEvents[key] = nil
		removeEventFromOrder(key)
		refreshEventLabel()
	end

	if kind == "rush" then
		startEvent("rush", 75)
		AudioController.playPitch("eventStart", 1.08)
		EffectsController.flash(Color3.fromRGB(255, 150, 60), 0.16)
		EffectsController.burstAtPlayer("upgrade")
		NotificationController.showWithTitle(title, message, "reward", 6)
	elseif kind == "rushEnd" then
		stopEvent("rush")
		AudioController.play("eventEnd")
		NotificationController.show(title .. " — " .. message, "info", 4)
	elseif kind == "vipNight" then
		startEvent("vipNight", 90)
		AudioController.play("eventStart")
		EffectsController.flash(Color3.fromRGB(255, 208, 80), 0.2)
		EffectsController.burstAtPlayer("reward")
		NotificationController.showWithTitle(title, message, "reward", 6)
	elseif kind == "vipNightEnd" then
		stopEvent("vipNight")
		AudioController.play("eventEnd")
		NotificationController.show(title .. " — " .. message, "info", 4)
	elseif kind == "critic" then
		AudioController.playPitch("eventStart", 1.22)
		EffectsController.flash(Color3.fromRGB(255, 120, 90), 0.14)
		NotificationController.showWithTitle(title, message, "warning", 6)
	else
		NotificationController.show(title .. " — " .. message, "info")
	end
end)

-- Compte à rebours du bandeau d'événement (1 seconde).
task.spawn(function()
	while true do
		task.wait(1)
		if next(activeEvents) ~= nil then
			refreshEventLabel()
		end
	end
end)

-- Quand la taille de l'écran ou de la carte change, on réadapte la mise en page.
hud:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyLayout)
card:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateToastOffset)

-- Premier affichage.
applyLayout()
refreshMoney()
refreshOven()
refreshRating()
refreshSaveWarning()

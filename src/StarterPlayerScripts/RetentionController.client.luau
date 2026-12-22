--!strict
--[[
	RetentionController (script client)
	Affiche et pilote les panneaux de rétention et de social :
	- carte « Quotidien » : récompense quotidienne (7 jours) et boosts actifs ;
	- carte « Quêtes » : 3 quêtes quotidiennes, bouton pour réclamer une quête terminée ;
	- carte « Classement » : top 5 du serveur (chiffre d'affaires et note moyenne) ;
	- panneau d'avis : 5 étoiles quand on entre dans la parcelle d'un autre joueur.

	Le client ne fait qu'afficher l'état envoyé par le serveur et envoyer des demandes
	(ClaimDailyReward, ClaimQuest, SubmitReview(étoiles)). Le serveur valide et décide.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local hud = playerGui:WaitForChild("HudGui") :: ScreenGui

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = Shared:WaitForChild("Remotes")
local ClaimDailyReward = Remotes:WaitForChild("ClaimDailyReward") :: RemoteEvent
local ClaimQuest = Remotes:WaitForChild("ClaimQuest") :: RemoteEvent
local SubmitReview = Remotes:WaitForChild("SubmitReview") :: RemoteEvent
local RetentionState = Remotes:WaitForChild("RetentionState") :: RemoteEvent
local LeaderboardUpdate = Remotes:WaitForChild("LeaderboardUpdate") :: RemoteEvent
local ReviewOffer = Remotes:WaitForChild("ReviewOffer") :: RemoteEvent

-- Éléments existants de la carte principale.
local mainCard = hud:WaitForChild("MainCard") :: Frame
local menuRow = mainCard:WaitForChild("MenuRow") :: Frame
local dailyButton = menuRow:WaitForChild("DailyButton") :: TextButton
local questsButton = menuRow:WaitForChild("QuestsButton") :: TextButton
local leaderboardButton = menuRow:WaitForChild("LeaderboardButton") :: TextButton

-- Carte « Quotidien ».
local dailyCard = hud:WaitForChild("DailyCard") :: Frame
local dailyInfoLabel = dailyCard:WaitForChild("DailyInfoLabel") :: TextLabel
local claimDailyButton = dailyCard:WaitForChild("ClaimDailyButton") :: TextButton
local dailyCloseButton = dailyCard:WaitForChild("DailyCloseButton") :: TextButton

-- Carte « Quêtes ».
local questsCard = hud:WaitForChild("QuestsCard") :: Frame
local questButtons: { TextButton } = {
	questsCard:WaitForChild("Quest1Button") :: TextButton,
	questsCard:WaitForChild("Quest2Button") :: TextButton,
	questsCard:WaitForChild("Quest3Button") :: TextButton,
}
local questsCloseButton = questsCard:WaitForChild("QuestsCloseButton") :: TextButton

-- Carte « Classement ».
local leaderboardCard = hud:WaitForChild("LeaderboardCard") :: Frame
local topRevenueLabel = leaderboardCard:WaitForChild("TopRevenueLabel") :: TextLabel
local topRatingLabel = leaderboardCard:WaitForChild("TopRatingLabel") :: TextLabel
local leaderboardCloseButton = leaderboardCard:WaitForChild("LeaderboardCloseButton") :: TextButton

-- Panneau d'avis (visite d'une parcelle).
local reviewPanel = hud:WaitForChild("ReviewPanel") :: Frame
local reviewTitle = reviewPanel:WaitForChild("ReviewTitle") :: TextLabel
local reviewInfoLabel = reviewPanel:WaitForChild("ReviewInfoLabel") :: TextLabel
local starsRow = reviewPanel:WaitForChild("StarsRow") :: Frame
local starButtons: { TextButton } = {}
for index = 1, Config.REVIEW_MAX_STARS do
	table.insert(starButtons, starsRow:WaitForChild("Star" .. index) :: TextButton)
end
local reviewCloseButton = reviewPanel:WaitForChild("ReviewCloseButton") :: TextButton

------------------------------------------------------------------------------
-- Couleurs et réglages
------------------------------------------------------------------------------

local COLOR_BUTTON_ON = Color3.fromRGB(196, 76, 38)
local COLOR_BUTTON_OFF = Color3.fromRGB(82, 70, 64)
local COLOR_TEXT_ON = Color3.fromRGB(255, 255, 255)
local COLOR_TEXT_OFF = Color3.fromRGB(205, 196, 188)
local COLOR_STAR_ON = Color3.fromRGB(255, 208, 80)
local COLOR_STAR_OFF = Color3.fromRGB(95, 84, 78)

local CARD_MAX_WIDTH = 280
local CARD_MARGIN = 16
local SMALL_SCREEN = 500

local latestState: any = nil
local latestLeaderboard: any = nil
local reviewActive = false
local compact = false

------------------------------------------------------------------------------
-- Petites fonctions
------------------------------------------------------------------------------

local function setButtonEnabled(button: TextButton, enabled: boolean)
	button.Active = enabled
	button.BackgroundColor3 = if enabled then COLOR_BUTTON_ON else COLOR_BUTTON_OFF
	button.TextColor3 = if enabled then COLOR_TEXT_ON else COLOR_TEXT_OFF
end

local function formatRating(value: number): string
	local text = string.format("%.1f", value)
	return (string.gsub(text, "%.", ","))
end

------------------------------------------------------------------------------
-- Affichage de la récompense quotidienne
------------------------------------------------------------------------------

local function refreshDailyCard()
	local daily = if type(latestState) == "table" then latestState.daily else nil
	if type(daily) ~= "table" then
		dailyInfoLabel.Text = "Chargement de la récompense quotidienne…"
		claimDailyButton.Text = "Chargement…"
		setButtonEnabled(claimDailyButton, false)
		return
	end

	local claimDay = 1
	if typeof(daily.claimDay) == "number" then
		claimDay = math.clamp(math.floor(daily.claimDay), 1, Config.DAILY_REWARD_COUNT)
	end
	local rewardText = if type(daily.rewardText) == "string" then daily.rewardText else ""
	local lines: { string } = {}

	if daily.canClaim == true then
		table.insert(lines, string.format("Jour %d/%d prêt : %s", claimDay, Config.DAILY_REWARD_COUNT, rewardText))
		claimDailyButton.Text = string.format("Réclamer le jour %d", claimDay)
		setButtonEnabled(claimDailyButton, true)
	else
		table.insert(
			lines,
			string.format(
				"Déjà réclamé aujourd'hui. Demain : jour %d/%d — %s",
				claimDay,
				Config.DAILY_REWARD_COUNT,
				rewardText
			)
		)
		claimDailyButton.Text = "Récompense déjà réclamée"
		setButtonEnabled(claimDailyButton, false)
	end

	local boostParts: { string } = {}
	if
		typeof(daily.cookBoost) == "number"
		and daily.cookBoost > 1
		and typeof(daily.cookBoostRemaining) == "number"
		and daily.cookBoostRemaining > 0
	then
		table.insert(
			boostParts,
			string.format(
				"cuisson ×%s (%s)",
				Config.formatMultiplier(daily.cookBoost),
				Config.formatSeconds(daily.cookBoostRemaining)
			)
		)
	end
	if
		typeof(daily.tipBoost) == "number"
		and daily.tipBoost > 1
		and typeof(daily.tipBoostRemaining) == "number"
		and daily.tipBoostRemaining > 0
	then
		table.insert(
			boostParts,
			string.format(
				"pourboires ×%s (%s)",
				Config.formatMultiplier(daily.tipBoost),
				Config.formatSeconds(daily.tipBoostRemaining)
			)
		)
	end
	if #boostParts > 0 then
		table.insert(lines, "Boosts actifs : " .. table.concat(boostParts, " · "))
	else
		table.insert(lines, "Aucun boost actif.")
	end

	dailyInfoLabel.Text = table.concat(lines, "\n")
end

------------------------------------------------------------------------------
-- Affichage des quêtes
------------------------------------------------------------------------------

local function refreshQuestsCard()
	local quests = if type(latestState) == "table" then latestState.quests else nil
	for index, button in questButtons do
		local quest = if type(quests) == "table" then (quests :: { any })[index] else nil
		if type(quest) ~= "table" then
			button.Text = "Chargement des quêtes…"
			setButtonEnabled(button, false)
		else
			local text = if type(quest.text) == "string" then quest.text else "Quête"
			local target = if typeof(quest.target) == "number" then math.max(math.floor(quest.target), 1) else 1
			local progress = if typeof(quest.progress) == "number"
				then math.clamp(math.floor(quest.progress), 0, target)
				else 0
			local rewardText = if typeof(quest.reward) == "number" then Config.formatMoney(quest.reward) else "0"

			if quest.claimed == true then
				button.Text = string.format("%s — récompense réclamée", text)
				setButtonEnabled(button, false)
			elseif quest.complete == true then
				button.Text = string.format("%s — Réclamer +%s €", text, rewardText)
				setButtonEnabled(button, true)
			else
				button.Text = string.format("%s (%d/%d) · +%s €", text, progress, target, rewardText)
				setButtonEnabled(button, false)
			end
		end
	end
end

-- Pastille « ! » sur les boutons de la carte principale quand une récompense attend.
local function refreshMainButtons()
	local dailyReady = type(latestState) == "table"
		and type(latestState.daily) == "table"
		and latestState.daily.canClaim == true
	dailyButton.Text = if dailyReady then "Quotidien !" else "Quotidien"

	local questsReady = false
	if type(latestState) == "table" and type(latestState.quests) == "table" then
		for _, quest in latestState.quests :: { any } do
			if type(quest) == "table" and quest.complete == true and quest.claimed ~= true then
				questsReady = true
				break
			end
		end
	end
	questsButton.Text = if questsReady then "Quêtes !" else "Quêtes"
end

local function refreshRetention()
	refreshDailyCard()
	refreshQuestsCard()
	refreshMainButtons()
end

------------------------------------------------------------------------------
-- Affichage du classement
------------------------------------------------------------------------------

local function refreshLeaderboardCard()
	local data = latestLeaderboard
	if type(data) ~= "table" then
		topRevenueLabel.Text = "Chiffre d'affaires\nEn attente du classement…"
		topRatingLabel.Text = "Note moyenne\nEn attente des avis…"
		return
	end

	local revenueLines: { string } = {}
	if type(data.revenue) == "table" then
		for index, entry in data.revenue :: { any } do
			if type(entry) == "table" and type(entry.name) == "string" and typeof(entry.amount) == "number" then
				table.insert(
					revenueLines,
					string.format("%d. %s — %s €", index, entry.name, Config.formatMoney(entry.amount))
				)
			end
		end
	end
	if #revenueLines == 0 then
		table.insert(revenueLines, "Aucune pizzeria pour l'instant")
	end

	local ratingLines: { string } = {}
	if type(data.rating) == "table" then
		for index, entry in data.rating :: { any } do
			if
				type(entry) == "table"
				and type(entry.name) == "string"
				and typeof(entry.average) == "number"
				and typeof(entry.count) == "number"
			then
				table.insert(
					ratingLines,
					string.format(
						"%d. %s — %s/5 (%d avis)",
						index,
						entry.name,
						formatRating(entry.average),
						math.floor(entry.count)
					)
				)
			end
		end
	end
	if #ratingLines == 0 then
		table.insert(ratingLines, "Aucun avis pour l'instant")
	end

	topRevenueLabel.Text = "Chiffre d'affaires\n" .. table.concat(revenueLines, "\n")
	topRatingLabel.Text = "Note moyenne\n" .. table.concat(ratingLines, "\n")
end

------------------------------------------------------------------------------
-- Cartes : ouvrir / fermer
------------------------------------------------------------------------------

local function closeAllCards()
	dailyCard.Visible = false
	questsCard.Visible = false
	leaderboardCard.Visible = false
	mainCard.Visible = true
end

local function openCard(card: Frame)
	dailyCard.Visible = card == dailyCard
	questsCard.Visible = card == questsCard
	leaderboardCard.Visible = card == leaderboardCard
	mainCard.Visible = false
end

dailyButton.Activated:Connect(function()
	if mainCard.Visible then
		openCard(dailyCard)
		refreshDailyCard()
	end
end)

questsButton.Activated:Connect(function()
	if mainCard.Visible then
		openCard(questsCard)
		refreshQuestsCard()
	end
end)

leaderboardButton.Activated:Connect(function()
	if mainCard.Visible then
		openCard(leaderboardCard)
		refreshLeaderboardCard()
	end
end)

dailyCloseButton.Activated:Connect(closeAllCards)
questsCloseButton.Activated:Connect(closeAllCards)
leaderboardCloseButton.Activated:Connect(closeAllCards)

-- Réclamation de la récompense quotidienne (aucun argument).
claimDailyButton.Activated:Connect(function()
	if not claimDailyButton.Active then
		return
	end
	ClaimDailyReward:FireServer()
	-- Évite un double clic ; le serveur renvoie l'état dès que la récompense est accordée.
	claimDailyButton.Active = false
end)

-- Réclamation d'une quête : le client envoie seulement le numéro (1 à 3).
for index, button in questButtons do
	button.Activated:Connect(function()
		if not button.Active then
			return
		end
		ClaimQuest:FireServer(index)
		button.Active = false
	end)
end

------------------------------------------------------------------------------
-- Panneau d'avis (visite d'une parcelle)
------------------------------------------------------------------------------

local function setStarsEnabled(canRate: boolean)
	for _, button in starButtons do
		button.Active = canRate
		button.TextColor3 = if canRate then COLOR_STAR_ON else COLOR_STAR_OFF
	end
end

local function handleReviewOffer(offer: any)
	if type(offer) ~= "table" then
		return
	end
	if offer.active ~= true then
		reviewPanel.Visible = false
		reviewActive = false
		return
	end

	reviewActive = true
	local ownerName = if type(offer.ownerName) == "string" then offer.ownerName else "un joueur"
	reviewTitle.Text = "Pizzeria de " .. ownerName

	local canRate = offer.canRate == true
	local count = if typeof(offer.ratingCount) == "number" then math.max(math.floor(offer.ratingCount), 0) else 0
	local average = if typeof(offer.average) == "number" then offer.average else 0

	if canRate then
		if count > 0 then
			reviewInfoLabel.Text =
				string.format("Note moyenne : %s/5 (%d avis). Laissez votre note :", formatRating(average), count)
		else
			reviewInfoLabel.Text = "Aucun avis pour l'instant. Laissez votre note :"
		end
	else
		local remaining = if typeof(offer.cooldownRemaining) == "number"
			then math.max(math.ceil(offer.cooldownRemaining), 0)
			else 0
		if remaining >= 60 then
			reviewInfoLabel.Text = string.format(
				"Vous avez déjà noté cette pizzeria. Prochain avis dans %d min.",
				math.ceil(remaining / 60)
			)
		else
			reviewInfoLabel.Text =
				string.format("Vous avez déjà noté cette pizzeria. Prochain avis dans %d s.", remaining)
		end
	end

	setStarsEnabled(canRate)
	reviewPanel.Visible = true
end

-- Le client envoie seulement le nombre d'étoiles ; le serveur vérifie la parcelle et le délai.
for index, button in starButtons do
	button.Activated:Connect(function()
		if not reviewActive or not button.Active then
			return
		end
		SubmitReview:FireServer(index)
		setStarsEnabled(false)
	end)
end

reviewCloseButton.Activated:Connect(function()
	reviewPanel.Visible = false
	reviewActive = false
end)

------------------------------------------------------------------------------
-- Mise en page (téléphone, tablette, ordinateur)
------------------------------------------------------------------------------

local function applyLayout()
	local screenSize = hud.AbsoluteSize
	compact = screenSize.X < SMALL_SCREEN or screenSize.Y < SMALL_SCREEN

	local width = math.max(math.min(CARD_MAX_WIDTH, screenSize.X - CARD_MARGIN * 2), 160)
	local top = if compact then 6 else 12
	for _, cardFrame in { dailyCard, questsCard, leaderboardCard } do
		cardFrame.Size = UDim2.new(0, width, 0, 0)
		cardFrame.Position = UDim2.new(0, CARD_MARGIN, 0, top)
	end

	local textSize = if compact then 11 else 12
	dailyInfoLabel.TextSize = textSize
	topRevenueLabel.TextSize = textSize
	topRatingLabel.TextSize = textSize
	for _, button in questButtons do
		button.TextSize = if compact then 11 else 12
	end

	-- Panneau d'avis : en haut à droite sur grand écran, en bas à droite sur petit écran.
	if compact then
		reviewPanel.AnchorPoint = Vector2.new(1, 1)
		reviewPanel.Position = UDim2.new(1, -8, 1, -8)
		reviewPanel.Size = UDim2.new(0, math.max(math.min(260, screenSize.X - 24), 180), 0, 0)
	else
		reviewPanel.AnchorPoint = Vector2.new(1, 0)
		reviewPanel.Position = UDim2.new(1, -12, 0, 12)
		reviewPanel.Size = UDim2.new(0, 260, 0, 0)
	end
end

------------------------------------------------------------------------------
-- Événements et premier affichage
------------------------------------------------------------------------------

RetentionState.OnClientEvent:Connect(function(state: any)
	latestState = state
	refreshRetention()
end)

LeaderboardUpdate.OnClientEvent:Connect(function(data: any)
	latestLeaderboard = data
	refreshLeaderboardCard()
end)

ReviewOffer.OnClientEvent:Connect(handleReviewOffer)

hud:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyLayout)

applyLayout()
refreshRetention()
refreshLeaderboardCard()
reviewPanel.Visible = false
RetentionState:FireServer()

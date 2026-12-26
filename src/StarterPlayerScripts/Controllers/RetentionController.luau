--!strict
--[[
	RetentionController (module client)
	- Récompenses quotidiennes et quêtes du jour : panneau « Quêtes & récompenses »
	  (RetentionPanel), alimenté par RetentionUpdate (envoyé par RetentionService). Envoie
	  seulement ClaimDailyReward (sans argument) et ClaimQuestReward (identifiant de quête) ;
	  le serveur vérifie tout et accorde les récompenses.
	- Classement du serveur : panneau « Classement » (LeaderboardPanel), alimenté par
	  LeaderboardUpdate toutes les 10 secondes (LeaderboardService).
	- Visite & avis : bouton « Laisser un avis » (ReviewButton) visible dans la parcelle d'un
	  autre joueur ; le panneau ReviewPanel permet de choisir de 1 à 5 étoiles et d'envoyer
	  seulement ce nombre (SubmitReview).
	- Alertes : NotificationController.showQuestComplete quand une quête devient terminée et
	  NotificationController.showDailyRewardAvailable quand la récompense du jour est prête.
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

local ClaimDailyReward = Remotes:WaitForChild("ClaimDailyReward") :: RemoteEvent
local ClaimQuestReward = Remotes:WaitForChild("ClaimQuestReward") :: RemoteEvent
local RequestRetentionState = Remotes:WaitForChild("RequestRetentionState") :: RemoteEvent
local SubmitReview = Remotes:WaitForChild("SubmitReview") :: RemoteEvent
local RetentionUpdate = Remotes:WaitForChild("RetentionUpdate") :: RemoteEvent
-- Bannière/son éphémères (payload < 400 octets) : l'état réel passe par RetentionUpdate/ReviewState.
local RetentionNotice = Remotes:WaitForChild("RetentionNotice") :: UnreliableRemoteEvent
local ReviewState = Remotes:WaitForChild("ReviewState") :: RemoteEvent
local LeaderboardUpdate = Remotes:WaitForChild("LeaderboardUpdate") :: RemoteEvent

local RetentionController = {}

------------------------------------------------------------------------------
-- Types et couleurs
------------------------------------------------------------------------------

type DailyView = {
	available: boolean,
	day: number,
	claimedDay: number,
	nextDay: number,
	maxDay: number,
	streak: number,
	reward: {
		cash: number,
		cookBoostPercent: number,
		cookBoostSeconds: number,
		tipBoostPercent: number,
		tipBoostSeconds: number,
		text: string,
	},
}

type QuestView = {
	id: string,
	kind: string,
	text: string,
	target: number,
	progress: number,
	progressText: string?,
	reward: number,
	ready: boolean,
	claimed: boolean,
}

type RetentionView = {
	daily: DailyView,
	quests: { QuestView },
	boosts: { cookPercent: number, cookRemaining: number, tipPercent: number, tipRemaining: number },
}

type LeaderboardEntry = {
	name: string,
	revenue: number,
	average: number,
	ratingCount: number,
	rebirths: number,
}

type LeaderboardView = {
	byRevenue: { LeaderboardEntry },
	byRating: { LeaderboardEntry },
	byPrestige: { LeaderboardEntry },
}

type ReviewView = {
	ownerUserId: number,
	ownerName: string,
	canReview: boolean,
	availableAt: number,
	average: number,
	ratingCount: number,
	reputationPercent: number,
	ambianceStars: number,
}

-- Couleurs des boutons et textes (mêmes tons que la boutique).
local COLOR_BUTTON_ON = Color3.fromRGB(196, 76, 38) -- orange : action possible
local COLOR_BUTTON_OFF = Color3.fromRGB(82, 70, 64) -- gris : inactif / en cours
local COLOR_BUTTON_CLAIM = Color3.fromRGB(176, 122, 30) -- doré : récompense à réclamer
local COLOR_BUTTON_DONE = Color3.fromRGB(42, 92, 58) -- vert : réclamé / terminé
local COLOR_TEXT_ON = Color3.fromRGB(255, 255, 255)
local COLOR_TEXT_OFF = Color3.fromRGB(205, 196, 188)
local COLOR_TEXT_GOLD = Color3.fromRGB(255, 240, 204)
local COLOR_LABEL = Color3.fromRGB(220, 208, 190)
local COLOR_MUTED = Color3.fromRGB(170, 158, 144)
local COLOR_GOLD_ROW = Color3.fromRGB(255, 214, 120)
local COLOR_STAR_OFF = Color3.fromRGB(110, 98, 88)
local COLOR_STAR_ON = Color3.fromRGB(255, 208, 80)
local COLOR_BAR_NORMAL = Color3.fromRGB(107, 77, 41)
local COLOR_BAR_ALERT = Color3.fromRGB(242, 184, 64)
local COLOR_BAR_TEXT_ALERT = Color3.fromRGB(56, 33, 10)

------------------------------------------------------------------------------
-- Lecture des données envoyées par le serveur (validation légère)
------------------------------------------------------------------------------

local function readInt(value: any, default: number, min: number, max: number): number
	if type(value) == "number" and value == value and value >= min and value < math.huge then
		return math.min(math.floor(value), max)
	end
	return default
end

local function readNumber(value: any, default: number): number
	if type(value) == "number" and value == value and value > -math.huge and value < math.huge then
		return value
	end
	return default
end

local function parseRetentionView(raw: any): RetentionView?
	if type(raw) ~= "table" then
		return nil
	end
	local dailyRaw = raw.daily
	local boostsRaw = raw.boosts
	if type(dailyRaw) ~= "table" or type(raw.quests) ~= "table" or type(boostsRaw) ~= "table" then
		return nil
	end
	local rewardRaw = dailyRaw.reward
	if type(rewardRaw) ~= "table" then
		return nil
	end

	local maxDay = readInt(dailyRaw.maxDay, #Config.DAILY_REWARDS, 1, 99)
	local daily: DailyView = {
		available = dailyRaw.available == true,
		day = readInt(dailyRaw.day, 1, 1, maxDay),
		claimedDay = readInt(dailyRaw.claimedDay, 0, 0, maxDay),
		nextDay = readInt(dailyRaw.nextDay, 1, 1, maxDay),
		maxDay = maxDay,
		streak = readInt(dailyRaw.streak, 0, 0, maxDay),
		reward = {
			cash = readInt(rewardRaw.cash, 0, 0, Config.MAX_MONEY),
			cookBoostPercent = readInt(rewardRaw.cookBoostPercent, 0, 0, 100),
			cookBoostSeconds = readInt(rewardRaw.cookBoostSeconds, 0, 0, 86_400),
			tipBoostPercent = readInt(rewardRaw.tipBoostPercent, 0, 0, 1_000),
			tipBoostSeconds = readInt(rewardRaw.tipBoostSeconds, 0, 0, 86_400),
			text = if type(rewardRaw.text) == "string" then rewardRaw.text else "",
		},
	}

	local quests: { QuestView } = {}
	for _, questRaw in raw.quests do
		if type(questRaw) == "table" and type(questRaw.id) == "string" and type(questRaw.text) == "string" then
			local target = readInt(questRaw.target, 1, 1, 1_000_000)
			table.insert(quests, {
				id = questRaw.id,
				kind = if type(questRaw.kind) == "string" then questRaw.kind else "",
				text = questRaw.text,
				target = target,
				progress = readInt(questRaw.progress, 0, 0, target),
				progressText = if type(questRaw.progressText) == "string" then questRaw.progressText else nil,
				reward = readInt(questRaw.reward, 0, 0, Config.MAX_MONEY),
				ready = questRaw.ready == true,
				claimed = questRaw.claimed == true,
			})
		end
	end

	return {
		daily = daily,
		quests = quests,
		boosts = {
			cookPercent = readInt(boostsRaw.cookPercent, 0, 0, 100),
			cookRemaining = readInt(boostsRaw.cookRemaining, 0, 0, 86_400),
			tipPercent = readInt(boostsRaw.tipPercent, 0, 0, 1_000),
			tipRemaining = readInt(boostsRaw.tipRemaining, 0, 0, 86_400),
		},
	}
end

local function parseLeaderboardEntries(raw: any): { LeaderboardEntry }
	local entries: { LeaderboardEntry } = {}
	if type(raw) ~= "table" then
		return entries
	end
	for _, entryRaw in raw do
		if type(entryRaw) == "table" and type(entryRaw.name) == "string" then
			table.insert(entries, {
				name = entryRaw.name,
				revenue = readInt(entryRaw.revenue, 0, 0, Config.MAX_MONEY),
				average = readNumber(entryRaw.average, 0),
				ratingCount = readInt(entryRaw.ratingCount, 0, 0, Config.Reviews.maxRatings),
				rebirths = readInt(entryRaw.rebirths, 0, 0, 1_000),
			})
			if #entries >= Config.Leaderboard.topCount then
				break
			end
		end
	end
	return entries
end

local function parseLeaderboard(raw: any): LeaderboardView?
	if type(raw) ~= "table" then
		return nil
	end
	return {
		byRevenue = parseLeaderboardEntries(raw.byRevenue),
		byRating = parseLeaderboardEntries(raw.byRating),
		byPrestige = parseLeaderboardEntries(raw.byPrestige),
	}
end

local function parseReviewView(raw: any): ReviewView?
	if type(raw) ~= "table" then
		return nil
	end
	if type(raw.ownerName) ~= "string" then
		return nil
	end
	local ownerUserId = readInt(raw.ownerUserId, 0, 0, 9_000_000_000_000)
	if ownerUserId <= 0 then
		return nil
	end
	return {
		ownerUserId = ownerUserId,
		ownerName = raw.ownerName,
		canReview = raw.canReview == true,
		availableAt = readInt(raw.availableAt, 0, 0, 9_000_000_000),
		average = readNumber(raw.average, 0),
		ratingCount = readInt(raw.ratingCount, 0, 0, Config.Reviews.maxRatings),
		reputationPercent = readInt(raw.reputationPercent, 0, 0, 100),
		ambianceStars = readNumber(raw.ambianceStars, 0),
	}
end

-- Durée lisible : 600 -> « 10 min », 125 -> « 2 min 05 s », 45 -> « 45 s ».
local function formatDuration(seconds: number): string
	local total = math.max(0, math.floor(seconds + 0.5))
	local minutes = math.floor(total / 60)
	local rest = total % 60
	if minutes <= 0 then
		return string.format("%d s", rest)
	end
	if rest == 0 then
		return string.format("%d min", minutes)
	end
	return string.format("%d min %02d s", minutes, rest)
end

-- Note moyenne avec une virgule (4.5 -> « 4,5 »).
local function formatAverage(value: number): string
	return (string.gsub(string.format("%.1f", value), "%.", ","))
end

------------------------------------------------------------------------------
-- Initialisation (appelée une fois par Hud.client.luau)
------------------------------------------------------------------------------

function RetentionController.init(hud: ScreenGui, card: Frame)
	-- 1. Éléments créés dans StarterGui/HudGui.
	local bottomBar = hud:WaitForChild("BottomBar") :: Frame
	local retentionButton = bottomBar:WaitForChild("RetentionButton") :: TextButton
	local leaderboardButton = bottomBar:WaitForChild("LeaderboardButton") :: TextButton
	local reviewButton = bottomBar:WaitForChild("ReviewButton") :: TextButton

	local retentionPanel = hud:WaitForChild("RetentionPanel") :: Frame
	local retentionContent = retentionPanel:WaitForChild("Content") :: ScrollingFrame
	local retentionClose = retentionPanel:WaitForChild("CloseButton") :: TextButton

	local leaderboardPanel = hud:WaitForChild("LeaderboardPanel") :: Frame
	local leaderboardContent = leaderboardPanel:WaitForChild("Content") :: ScrollingFrame
	local leaderboardClose = leaderboardPanel:WaitForChild("CloseButton") :: TextButton

	local reviewPanel = hud:WaitForChild("ReviewPanel") :: Frame
	local reviewClose = reviewPanel:WaitForChild("CloseButton") :: TextButton
	local reviewOwnerLabel = reviewPanel:WaitForChild("OwnerLabel") :: TextLabel
	local reviewAverageLabel = reviewPanel:WaitForChild("AverageLabel") :: TextLabel
	local reviewStarsRow = reviewPanel:WaitForChild("StarsRow") :: Frame
	local reviewSubmitButton = reviewPanel:WaitForChild("SubmitButton") :: TextButton
	local reviewInfoLabel = reviewPanel:WaitForChild("InfoLabel") :: TextLabel
	local shopPanel = hud:FindFirstChild("ShopPanel")
	local prestigePanel = hud:FindFirstChild("PrestigePanel")

	-- 2. État local.
	local latestRetention: RetentionView? = nil
	local latestBoard: LeaderboardView? = nil
	local reviewState: ReviewView? = nil
	local lastDailyAvailable: boolean? = nil
	local readyByQuest: { [string]: boolean } = {}
	local selectedStars = 0
	local lastReviewOwnerId: number? = nil
	local submitPending = false
	local openPanelName: string? = nil

	--------------------------------------------------------------------------
	-- Petites fabriques d'éléments pour le contenu des panneaux
	--------------------------------------------------------------------------

	-- Fabriques partagées (UiFactory) : mêmes styles et mêmes nœuds que les autres panneaux.
	-- Les appels gardent les mêmes arguments (parent, nom, ordre, hauteur) qu'avant.
	local makeSection = UiFactory.section
	local makeRowLabel = UiFactory.rowLabel
	local makeRowButton = UiFactory.rowButton
	local setButtonLook = UiFactory.setButtonLook

	--------------------------------------------------------------------------
	-- Contenu du panneau « Quêtes & récompenses »
	--------------------------------------------------------------------------

	makeSection(retentionContent, "DailyTitle", 1, "RÉCOMPENSE QUOTIDIENNE")
	local dailyStatus = makeRowLabel(retentionContent, "DailyStatus", 2, 32)
	dailyStatus.Font = Enum.Font.BuilderSansBold
	dailyStatus.TextColor3 = COLOR_TEXT_GOLD
	local dailyReward = makeRowLabel(retentionContent, "DailyReward", 3, 32)
	local dailyButton = makeRowButton(retentionContent, "DailyButton", 4, 44)
	local boostLabel = makeRowLabel(retentionContent, "BoostLabel", 5, 30)

	makeSection(retentionContent, "QuestTitle", 6, "QUÊTES DU JOUR")
	local questButtons: { TextButton } = {}
	for index = 1, Config.Retention.questCount do
		questButtons[index] = makeRowButton(retentionContent, "QuestButton" .. index, 6 + index, 50)
	end
	local reputationLabel = makeRowLabel(retentionContent, "ReputationLabel", 11, 30)
	local resetNote = makeRowLabel(retentionContent, "ResetNote", 12, 26)
	resetNote.TextColor3 = COLOR_MUTED
	resetNote.Text = "Les quêtes et la récompense quotidienne se réinitialisent chaque jour à 0 h UTC."
	for _, child in resetNote:GetChildren() do
		if child:IsA("UITextSizeConstraint") then
			child.MaxTextSize = 11
		end
	end

	--------------------------------------------------------------------------
	-- Contenu du panneau « Classement »
	--------------------------------------------------------------------------

	local boardHint = makeRowLabel(leaderboardContent, "BoardHint", 1, 22)
	boardHint.Text = "Mise à jour automatique toutes les 10 secondes."
	boardHint.TextColor3 = COLOR_MUTED
	makeSection(leaderboardContent, "RevenueTitle", 2, "TOP CHIFFRE D'AFFAIRES")
	local revenueRows: { TextLabel } = {}
	for index = 1, Config.Leaderboard.topCount do
		revenueRows[index] = makeRowLabel(leaderboardContent, "RevenueRow" .. index, 2 + index, 34)
		revenueRows[index].Text = "—"
	end
	makeSection(leaderboardContent, "RatingTitle", 8, "TOP NOTE GLOBALE (AVIS + AMBIANCE)")
	local ratingRows: { TextLabel } = {}
	for index = 1, Config.Leaderboard.topCount do
		ratingRows[index] = makeRowLabel(leaderboardContent, "RatingRow" .. index, 8 + index, 34)
		ratingRows[index].Text = "—"
	end
	makeSection(leaderboardContent, "PrestigeTitle", 14, "TOP PRESTIGE (REBIRTHS)")
	local prestigeRows: { TextLabel } = {}
	for index = 1, Config.Leaderboard.topCount do
		prestigeRows[index] = makeRowLabel(leaderboardContent, "PrestigeRow" .. index, 14 + index, 34)
		prestigeRows[index].Text = "—"
	end
	local ownSummary = makeRowLabel(leaderboardContent, "OwnSummary", 20, 30)
	ownSummary.TextColor3 = COLOR_MUTED

	--------------------------------------------------------------------------
	-- Ouverture / fermeture des panneaux (un seul ouvert à la fois)
	--------------------------------------------------------------------------

	local refreshRetentionPanel: () -> ()
	local refreshLeaderboardPanel: () -> ()
	local refreshReviewPanel: () -> ()

	-- Compte à rebours du délai d'avis : ne tourne que lorsque le panneau d'avis est ouvert.
	local reviewCountdownActive = false
	local function ensureReviewCountdown()
		if reviewCountdownActive then
			return
		end
		reviewCountdownActive = true
		task.spawn(function()
			while openPanelName == "review" do
				task.wait(1)
				local state = reviewState
				if openPanelName == "review" and state and not state.canReview and not submitPending then
					refreshReviewPanel()
				end
			end
			reviewCountdownActive = false
		end)
	end

	local function setOpenPanel(name: string?)
		openPanelName = name
		if shopPanel and shopPanel:IsA("Frame") then
			shopPanel.Visible = false
		end
		if prestigePanel and prestigePanel:IsA("Frame") then
			prestigePanel.Visible = false
		end
		retentionPanel.Visible = name == "retention"
		leaderboardPanel.Visible = name == "leaderboard"
		reviewPanel.Visible = name == "review"
		card.Visible = name == nil
		if name == "retention" then
			refreshRetentionPanel()
		elseif name == "leaderboard" then
			refreshLeaderboardPanel()
		elseif name == "review" then
			refreshReviewPanel()
			ensureReviewCountdown()
		end
	end

	--------------------------------------------------------------------------
	-- Affichage : récompenses quotidiennes, quêtes et réputation
	--------------------------------------------------------------------------

	local function refreshOwnReputation()
		local rawCount = player:GetAttribute("RatingCount")
		local count = if typeof(rawCount) == "number" then math.max(0, math.floor(rawCount)) else 0
		local rawAmbiance = player:GetAttribute("AmbianceStars")
		local ambiance = if typeof(rawAmbiance) == "number" then rawAmbiance else 0
		local rawRating = player:GetAttribute("Rating")
		local rating = if typeof(rawRating) == "number" then rawRating else 0
		local rawClean = player:GetAttribute("Cleanliness")
		local clean = if typeof(rawClean) == "number" then math.clamp(math.floor(rawClean + 0.5), 0, 100) else 100
		local rawService = player:GetAttribute("ServiceScore")
		local service = if typeof(rawService) == "number" then math.clamp(math.floor(rawService + 0.5), 0, 100) else 55
		local rawDecor = player:GetAttribute("DecorScore")
		local decor = if typeof(rawDecor) == "number" then math.clamp(math.floor(rawDecor + 0.5), 0, 100) else 0
		local rawBonus = player:GetAttribute("RatingBonus")
		local bonus = if typeof(rawBonus) == "number" then math.max(0, math.floor(rawBonus)) else 0
		local rawVip = player:GetAttribute("VipBonus")
		local vipPercent = if typeof(rawVip) == "number" then math.max(100, math.floor(rawVip + 0.5)) else 100

		-- Détail en un coup d'œil : note globale et les 3 éléments qui la font monter ou baisser.
		local breakdown = string.format(
			"★ %s · Service %d %% · Propreté %d %% · Déco %d %% · pourboires +%d %% · VIP ×%d,%02d",
			formatAverage(rating),
			service,
			clean,
			decor,
			bonus,
			math.floor(vipPercent / 100),
			vipPercent % 100
		)
		local advice = "Monte : servir vite, débarrasser les tables, améliorer le four, le comptoir, le présentoir et débloquer des recettes. "
			.. "Baisse : clients partis sans payer, tables sales. Note ≥ ★ 4,5 : plus de clients VIP."
		if count <= 0 then
			local noReview =
				"Aucun avis visiteur pour l'instant : la note vient de l'ambiance (service, propreté, décor). Les visiteurs peuvent la noter de 1 à 5 étoiles !"
			reputationLabel.Text = noReview .. "\n" .. breakdown .. "\n" .. advice
			ownSummary.Text = "Pas encore d'avis visiteur · " .. breakdown
			return
		end
		local text =
			string.format("Note globale (%d avis + ambiance ★ %s) : %s", count, formatAverage(ambiance), breakdown)
		reputationLabel.Text = text .. "\n" .. advice
		ownSummary.Text = text
	end

	refreshRetentionPanel = function()
		local view = latestRetention
		if not view then
			dailyStatus.Text = "Chargement des récompenses…"
			dailyReward.Text = ""
			dailyButton.Text = "Chargement…"
			setButtonLook(dailyButton, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
			boostLabel.Text = ""
			for _, button in questButtons do
				button.Text = "Chargement…"
				setButtonLook(button, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
			end
			refreshOwnReputation()
			return
		end

		-- 1. Récompense quotidienne.
		local daily = view.daily
		local streakText = if daily.streak > 1 then string.format(" · série : %d jours", daily.streak) else ""
		if daily.available then
			dailyStatus.Text =
				string.format("Jour %d sur %d — récompense disponible !%s", daily.day, daily.maxDay, streakText)
			dailyReward.Text = daily.reward.text
			dailyButton.Text = string.format("Réclamer la récompense du jour %d", daily.day)
			setButtonLook(dailyButton, COLOR_BUTTON_CLAIM, COLOR_TEXT_GOLD)
		else
			dailyStatus.Text =
				string.format("Jour %d sur %d — déjà réclamée aujourd'hui%s", daily.day, daily.maxDay, streakText)
			dailyReward.Text = string.format(
				"Prochaine récompense demain : jour %d (%s)",
				daily.nextDay,
				Config.getDailyRewardText(Config.getDailyReward(daily.nextDay))
			)
			dailyButton.Text = "Revenez demain pour la récompense suivante"
			setButtonLook(dailyButton, COLOR_BUTTON_DONE, COLOR_TEXT_OFF)
		end

		-- 2. Bonus temporaires actifs.
		local boostParts: { string } = {}
		if view.boosts.cookPercent > 0 and view.boosts.cookRemaining > 0 then
			table.insert(
				boostParts,
				string.format(
					"cuisson −%d %% (%s)",
					view.boosts.cookPercent,
					formatDuration(view.boosts.cookRemaining)
				)
			)
		end
		if view.boosts.tipPercent > 0 and view.boosts.tipRemaining > 0 then
			table.insert(
				boostParts,
				string.format(
					"pourboires +%d %% (%s)",
					view.boosts.tipPercent,
					formatDuration(view.boosts.tipRemaining)
				)
			)
		end
		if #boostParts > 0 then
			boostLabel.Text = "Bonus actifs : " .. table.concat(boostParts, " · ")
		else
			boostLabel.Text = "Aucun bonus temporaire actif."
		end

		-- 3. Les 3 quêtes du jour.
		for index, button in questButtons do
			local quest = view.quests[index]
			if quest then
				if quest.claimed then
					button.Text =
						string.format("✓ %s — réclamée (+%s €)", quest.text, Config.formatMoney(quest.reward))
					setButtonLook(button, COLOR_BUTTON_DONE, COLOR_TEXT_OFF)
				elseif quest.ready then
					button.Text = string.format(
						"✓ %s — terminée ! Touchez pour réclamer %s €",
						quest.text,
						Config.formatMoney(quest.reward)
					)
					setButtonLook(button, COLOR_BUTTON_CLAIM, COLOR_TEXT_GOLD)
				else
					button.Text = string.format(
						"%s — %s · récompense : %s €",
						quest.text,
						quest.progressText or string.format("%d/%d", quest.progress, quest.target),
						Config.formatMoney(quest.reward)
					)
					setButtonLook(button, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
				end
			else
				button.Text = "—"
				setButtonLook(button, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
			end
		end

		-- 4. Réputation de la pizzeria du joueur.
		refreshOwnReputation()
	end

	-- Badge du bouton du bas : doré quand une récompense ou une quête attend le joueur.
	local function refreshRetentionBadge()
		local view = latestRetention
		local alert = false
		if view then
			if view.daily.available then
				alert = true
			end
			for _, quest in view.quests do
				if quest.ready then
					alert = true
				end
			end
		end
		if alert then
			retentionButton.BackgroundColor3 = COLOR_BAR_ALERT
			retentionButton.TextColor3 = COLOR_BAR_TEXT_ALERT
			retentionButton.Text = "Quêtes & récompenses (!)"
		else
			retentionButton.BackgroundColor3 = COLOR_BAR_NORMAL
			retentionButton.TextColor3 = COLOR_TEXT_GOLD
			retentionButton.Text = "Quêtes & récompenses"
		end
	end

	--------------------------------------------------------------------------
	-- Affichage : classement du serveur
	--------------------------------------------------------------------------

	refreshLeaderboardPanel = function()
		local board = latestBoard
		if not board then
			for index, label in revenueRows do
				label.Text = if index == 1 then "Chargement du classement…" else ""
				label.TextColor3 = COLOR_LABEL
			end
			for _, label in ratingRows do
				label.Text = ""
			end
			for _, label in prestigeRows do
				label.Text = ""
			end
			refreshOwnReputation()
			return
		end
		for index, label in revenueRows do
			local entry = board.byRevenue[index]
			if entry then
				label.Text = string.format("%d. %s — %s €", index, entry.name, Config.formatMoney(entry.revenue))
				label.TextColor3 = if index == 1 then COLOR_GOLD_ROW else COLOR_LABEL
			else
				label.Text = if index == 1 and #board.byRevenue == 0
					then "Aucune pizzeria active pour le moment."
					else "—"
				label.TextColor3 = COLOR_LABEL
			end
		end
		for index, label in ratingRows do
			local entry = board.byRating[index]
			if entry then
				label.Text = string.format(
					"%d. %s — ★ %s (%d avis)",
					index,
					entry.name,
					formatAverage(entry.average),
					entry.ratingCount
				)
				label.TextColor3 = if index == 1 then COLOR_GOLD_ROW else COLOR_LABEL
			else
				label.Text = if index == 1 and #board.byRating == 0
					then "Aucune pizzeria notée pour le moment."
					else "—"
				label.TextColor3 = COLOR_LABEL
			end
		end
		for index, label in prestigeRows do
			local entry = board.byPrestige[index]
			if entry then
				label.Text = string.format(
					"%d. %s — ★ %d Rebirths · %s €",
					index,
					entry.name,
					entry.rebirths,
					Config.formatMoney(entry.revenue)
				)
				label.TextColor3 = if index == 1 then COLOR_GOLD_ROW else COLOR_LABEL
			else
				label.Text = if index == 1 and #board.byPrestige == 0
					then "Aucune franchise prestigieuse pour le moment."
					else "—"
				label.TextColor3 = COLOR_LABEL
			end
		end
		refreshOwnReputation()
	end

	--------------------------------------------------------------------------
	-- Affichage : avis sur la pizzeria visitée
	--------------------------------------------------------------------------

	local function refreshStars()
		for index = 1, 5 do
			local star = reviewStarsRow:FindFirstChild("Star" .. index)
			if star and star:IsA("TextButton") then
				star.TextColor3 = if index <= selectedStars then COLOR_STAR_ON else COLOR_STAR_OFF
				star.Text = if index <= selectedStars then "★" else "☆"
			end
		end
	end

	refreshReviewPanel = function()
		local state = reviewState
		if not state then
			reviewOwnerLabel.Text = "Aucune pizzeria visitée"
			reviewAverageLabel.Text = ""
			reviewInfoLabel.Text = "Entre dans la parcelle d'un autre joueur pour laisser un avis."
			reviewSubmitButton.Text = "Envoyer mon avis"
			setButtonLook(reviewSubmitButton, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
			refreshStars()
			return
		end

		reviewOwnerLabel.Text = string.format("Pizzeria de %s", state.ownerName)
		if state.ratingCount > 0 then
			reviewAverageLabel.Text = string.format(
				"Note globale : ★ %s (%d avis) · ambiance ★ %s · bonus de pourboires +%d %%",
				formatAverage(state.average),
				state.ratingCount,
				formatAverage(state.ambianceStars),
				state.reputationPercent
			)
		else
			reviewAverageLabel.Text = string.format(
				"Aucun avis pour le moment. Ambiance actuelle : ★ %s.",
				formatAverage(state.ambianceStars)
			)
		end
		refreshStars()

		if submitPending then
			reviewSubmitButton.Text = "Envoi en cours…"
			setButtonLook(reviewSubmitButton, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
			return
		end

		if state.canReview then
			if selectedStars > 0 then
				reviewSubmitButton.Text =
					string.format("Envoyer %d %s", selectedStars, if selectedStars > 1 then "étoiles" else "étoile")
				setButtonLook(reviewSubmitButton, COLOR_BUTTON_ON, COLOR_TEXT_ON)
			else
				reviewSubmitButton.Text = "Choisissez une note (1 à 5 étoiles)"
				setButtonLook(reviewSubmitButton, COLOR_BUTTON_OFF, COLOR_TEXT_OFF)
			end
			reviewInfoLabel.Text = "Votre avis augmente la note moyenne et le bonus de pourboires du propriétaire."
		else
			reviewSubmitButton.Text = "Avis déjà donné"
			setButtonLook(reviewSubmitButton, COLOR_BUTTON_DONE, COLOR_TEXT_OFF)
			local remaining = state.availableAt - os.time()
			if remaining > 0 then
				reviewInfoLabel.Text = string.format(
					"Un seul avis par pizzeria toutes les %s. Nouvel avis possible dans %s.",
					formatDuration(Config.Reviews.cooldownSeconds),
					formatDuration(remaining)
				)
			else
				reviewInfoLabel.Text = "Vous pouvez de nouveau noter cette pizzeria."
			end
		end
	end

	--------------------------------------------------------------------------
	-- Clics : boutons du bas et boutons des panneaux
	--------------------------------------------------------------------------

	local function togglePanel(name: string)
		if openPanelName == name then
			setOpenPanel(nil)
		else
			setOpenPanel(name)
		end
	end

	retentionButton.Activated:Connect(function()
		EffectsController.bounce(retentionButton)
		AudioController.play("click")
		togglePanel("retention")
	end)
	leaderboardButton.Activated:Connect(function()
		EffectsController.bounce(leaderboardButton)
		AudioController.play("click")
		togglePanel("leaderboard")
	end)
	reviewButton.Activated:Connect(function()
		EffectsController.bounce(reviewButton)
		AudioController.play("click")
		togglePanel("review")
	end)
	retentionClose.Activated:Connect(function()
		AudioController.play("click")
		setOpenPanel(nil)
	end)
	leaderboardClose.Activated:Connect(function()
		AudioController.play("click")
		setOpenPanel(nil)
	end)
	reviewClose.Activated:Connect(function()
		AudioController.play("click")
		setOpenPanel(nil)
	end)

	-- Récompense quotidienne : le serveur vérifie la date UTC et accorde (ou refuse) tout seul.
	dailyButton.Activated:Connect(function()
		EffectsController.bounce(dailyButton)
		local view = latestRetention
		if not view or not view.daily.available then
			AudioController.play("click")
			NotificationController.show("La récompense du jour est déjà réclamée. Revenez demain !", "info")
			return
		end
		AudioController.play("click")
		ClaimDailyReward:FireServer()
	end)

	-- Quêtes : un clic sur une quête terminée envoie seulement son identifiant.
	for index, button in questButtons do
		button.Activated:Connect(function()
			local view = latestRetention
			local quest = if view then view.quests[index] else nil
			if not quest then
				return
			end
			EffectsController.bounce(button)
			AudioController.play("click")
			if quest.claimed then
				NotificationController.show("Cette quête est déjà réclamée.", "info")
				return
			end
			if not quest.ready then
				NotificationController.show(
					string.format(
						"Quête en cours : %s (%s).",
						quest.text,
						quest.progressText or string.format("%d/%d", quest.progress, quest.target)
					),
					"info"
				)
				return
			end
			ClaimQuestReward:FireServer(quest.id)
		end)
	end

	-- Étoiles de l'avis : sélection locale, puis envoi du nombre d'étoiles au serveur.
	for index = 1, 5 do
		local star = reviewStarsRow:FindFirstChild("Star" .. index)
		if star and star:IsA("TextButton") then
			star.Activated:Connect(function()
				local state = reviewState
				if not state then
					return
				end
				EffectsController.bounce(star)
				AudioController.play("click")
				if not state.canReview then
					NotificationController.show("Vous avez déjà donné un avis à cette pizzeria récemment.", "info")
					return
				end
				selectedStars = index
				refreshReviewPanel()
			end)
		end
	end

	reviewSubmitButton.Activated:Connect(function()
		local state = reviewState
		if not state or submitPending then
			return
		end
		EffectsController.bounce(reviewSubmitButton)
		AudioController.play("click")
		if not state.canReview then
			NotificationController.show("Vous avez déjà donné un avis à cette pizzeria récemment.", "info")
			return
		end
		if selectedStars < 1 then
			AudioController.play("error")
			NotificationController.show("Choisissez une note de 1 à 5 étoiles.", "info")
			return
		end
		submitPending = true
		refreshReviewPanel()
		SubmitReview:FireServer(selectedStars)
		task.delay(2, function()
			if submitPending then
				submitPending = false
				refreshReviewPanel()
			end
		end)
	end)

	--------------------------------------------------------------------------
	-- Messages du serveur
	--------------------------------------------------------------------------

	RetentionUpdate.OnClientEvent:Connect(function(raw: any)
		local view = parseRetentionView(raw)
		if not view then
			return
		end
		local firstView = latestRetention == nil
		latestRetention = view

		-- Alerte : récompense quotidienne disponible (à l'arrivée ou au changement de jour UTC).
		local dailyAvailable = view.daily.available
		local previousAvailable = lastDailyAvailable
		lastDailyAvailable = dailyAvailable
		if dailyAvailable and previousAvailable ~= true then
			if firstView then
				task.delay(1.5, function()
					local current = latestRetention
					if current and current.daily.available then
						NotificationController.showDailyRewardAvailable(current.daily.day)
						AudioController.play("upgrade")
					end
				end)
			else
				NotificationController.showDailyRewardAvailable(view.daily.day)
				AudioController.play("upgrade")
			end
		end

		-- Alerte : quête terminée (transition en cours → prête, ou déjà prête au premier état reçu).
		local previousReady = readyByQuest
		local newReady: { [string]: boolean } = {}
		for _, quest in view.quests do
			newReady[quest.id] = quest.ready
			if quest.ready and previousReady[quest.id] ~= true then
				NotificationController.showQuestComplete(quest.text, quest.reward)
				AudioController.play("upgrade")
			end
		end
		readyByQuest = newReady

		refreshRetentionBadge()
		refreshRetentionPanel()
	end)

	RetentionNotice.OnClientEvent:Connect(function(kind: any, title: any, message: any)
		if type(kind) ~= "string" or type(title) ~= "string" or type(message) ~= "string" then
			return
		end
		if kind == "review" then
			NotificationController.show(title .. " — " .. message, "reward", 6)
			AudioController.play("ovenDing")
			EffectsController.burstAtPlayer("reward")
		elseif kind == "reviewThanks" then
			NotificationController.show(title .. " — " .. message, "success", 5)
			AudioController.play("coin")
		elseif kind == "daily" then
			NotificationController.show(title .. " — " .. message, "reward", 6)
			AudioController.play("reward")
			EffectsController.flash(Color3.fromRGB(255, 208, 80), 0.3)
			EffectsController.burstAtPlayer("reward")
		elseif kind == "quest" then
			NotificationController.show(title .. " — " .. message, "success", 5)
			AudioController.play("reward")
			EffectsController.burstAtPlayer("reward")
		elseif kind == "clean" then
			NotificationController.show(title .. " — " .. message, "success", 3)
			AudioController.play("pop")
		elseif kind == "contract" then
			-- Contrat de lancement validé (récompense versée par le serveur).
			NotificationController.show(title .. " — " .. message, "reward", 5)
			AudioController.play("reward")
			EffectsController.burstAtPlayer("reward")
		elseif kind == "critic" then
			NotificationController.show(title .. " — " .. message, "reward", 6)
			AudioController.play("starUp")
			EffectsController.burstAtPlayer("reward")
			EffectsController.flash(Color3.fromRGB(255, 208, 80), 0.18)
		else
			NotificationController.show(title .. " — " .. message, "info")
		end
	end)

	ReviewState.OnClientEvent:Connect(function(raw: any)
		submitPending = false
		local state = parseReviewView(raw)
		local newOwnerId = if state then state.ownerUserId else nil
		reviewState = state
		if state then
			reviewButton.Visible = true
			reviewButton.Text = "★ Laisser un avis"
			if newOwnerId ~= nil and newOwnerId ~= lastReviewOwnerId then
				selectedStars = 0
				NotificationController.show(
					string.format(
						"Vous visitez la pizzeria de %s — laissez un avis avec « ★ Laisser un avis » !",
						state.ownerName
					),
					"info",
					4
				)
			end
			lastReviewOwnerId = newOwnerId
		else
			reviewButton.Visible = false
			lastReviewOwnerId = nil
			selectedStars = 0
			if openPanelName == "review" then
				setOpenPanel(nil)
			end
		end
		refreshReviewPanel()
	end)

	LeaderboardUpdate.OnClientEvent:Connect(function(raw: any)
		local board = parseLeaderboard(raw)
		if not board then
			return
		end
		latestBoard = board
		refreshLeaderboardPanel()
	end)

	--------------------------------------------------------------------------
	-- Surveillance des attributs et démarrage
	--------------------------------------------------------------------------

	player:GetAttributeChangedSignal("Rating"):Connect(refreshOwnReputation)
	player:GetAttributeChangedSignal("RatingCount"):Connect(refreshOwnReputation)
	player:GetAttributeChangedSignal("RatingBonus"):Connect(refreshOwnReputation)
	player:GetAttributeChangedSignal("AmbianceStars"):Connect(refreshOwnReputation)
	player:GetAttributeChangedSignal("Cleanliness"):Connect(refreshOwnReputation)
	player:GetAttributeChangedSignal("ServiceScore"):Connect(refreshOwnReputation)
	player:GetAttributeChangedSignal("DecorScore"):Connect(refreshOwnReputation)
	player:GetAttributeChangedSignal("VipBonus"):Connect(refreshOwnReputation)

	refreshRetentionBadge()
	refreshOwnReputation()

	-- Demande l'état complet au serveur (les messages envoyés avant l'arrivée du script sont perdus).
	RequestRetentionState:FireServer()
end

return RetentionController

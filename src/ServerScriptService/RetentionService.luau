--!strict
--[[
	RetentionService (module serveur)
	Garde les joueurs grâce aux récompenses quotidiennes et aux quêtes du jour.

	- Récompense quotidienne (7 jours) : une seule par jour UTC (os.time()). La série avance
	  tant que le joueur réclame au moins une fois toutes les 48 h ; au-delà, elle repart au
	  jour 1. Chaque jour donne une récompense croissante : argent, boost temporaire de cuisson
	  et/ou bonus temporaire de pourboires. Les horodatages (lastClaimAt, day) sont enregistrés
	  dans la fiche du joueur par PlayerStore (champs daily et quests).
	- Quêtes quotidiennes : 3 objectifs tirés chaque jour UTC dans ServerConfig.QUESTS (mêmes quêtes
	  pour tous les joueurs du serveur). La progression est suivie côté serveur : TycoonServer
	  appelle addProgress quand un client paie, qu'une amélioration est achetée ou qu'un avis
	  est donné. La récompense se réclame avec le RemoteEvent ClaimQuestReward (identifiant
	  de quête uniquement, tout est revérifié ici).
	- Le client ne fait qu'afficher l'état envoyé par RetentionUpdate et demander
	  ClaimDailyReward / ClaimQuestReward. Aucune attente entre la vérification et la
	  modification de l'état ; la sauvegarde vient après.
	- Le prestige (Rebirth) ne touche pas à ces données : la série quotidienne, les quêtes
	  du jour et les boosts temporaires sont conservés quand le joueur ouvre une nouvelle
	  franchise (voir TycoonServer et PlayerStore).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local ServerStorage = game:GetService("ServerStorage")
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local Remotes = Shared:WaitForChild("Remotes")
local ClaimDailyReward = Remotes:WaitForChild("ClaimDailyReward") :: RemoteEvent
local ClaimQuestReward = Remotes:WaitForChild("ClaimQuestReward") :: RemoteEvent
local RetentionUpdate = Remotes:WaitForChild("RetentionUpdate") :: RemoteEvent
-- Bannière/son éphémères (payload < 400 octets) : l'état réel passe par RetentionUpdate.
local RetentionNotice = Remotes:WaitForChild("RetentionNotice") :: UnreliableRemoteEvent

-- Délais anti-spam des demandes (secondes, horloge locale du serveur).
local DAILY_CLAIM_COOLDOWN = 0.5
local QUEST_CLAIM_COOLDOWN = 0.3
-- Période de la boucle d'entretien : minuit UTC, récompense disponible, fin des boosts.
local MAINTENANCE_INTERVAL = 10
local SECONDS_PER_DAY = 86_400
local QUEST_ID_MAX_LENGTH = 32

-- Rappels fournis par TycoonServer.
export type Hooks = {
	addMoney: (player: Player, amount: number) -> (),
	savePlayer: (player: Player) -> boolean,
}

export type DailySave = {
	lastClaimAt: number,
	day: number,
}

export type QuestSave = {
	day: number,
	progress: { [string]: number },
	claimed: { [string]: boolean },
}

type DailyState = DailySave
type QuestState = QuestSave
type BoostState = {
	cookPercent: number,
	cookUntil: number, -- os.clock() de fin du boost de cuisson
	tipPercent: number,
	tipUntil: number, -- os.clock() de fin du bonus de pourboires
}
type RetentionState = {
	daily: DailyState,
	quests: QuestState,
	boost: BoostState,
}
type DailyOffer = {
	available: boolean,
	day: number, -- jour à réclamer (ou déjà réclamé aujourd'hui)
	claimedDay: number, -- dernier jour réclamé (0 = aucun)
	nextDay: number, -- jour suivant dans le cycle de 7
}

local RetentionService = {}

local statesByPlayer: { [Player]: RetentionState } = {}
local lastDailyClaim: { [Player]: number } = {}
local lastQuestClaim: { [Player]: number } = {}
local signaturesByPlayer: { [Player]: string } = {}
local hooks: Hooks? = nil
local started = false

------------------------------------------------------------------------------
-- Jour UTC et calcul de l'offre quotidienne
------------------------------------------------------------------------------

-- Numéro du jour UTC pour un horodatage os.time().
local function utcDayOf(timestamp: number): number
	return math.floor(timestamp / SECONDS_PER_DAY)
end

-- Vrai si les deux horodatages tombent le même jour UTC.
local function sameUtcDay(a: number, b: number): boolean
	return utcDayOf(a) == utcDayOf(b)
end

-- Calcule la récompense quotidienne proposée au joueur.
-- - jamais réclamée : jour 1 disponible ;
-- - déjà réclamée aujourd'hui (même jour UTC) : rien à réclamer ;
-- - plus de 48 h sans réclamer : la série est réinitialisée (retour au jour 1) ;
-- - sinon : jour suivant dans le cycle de 7 (retour au jour 1 après le jour 7).
local function getDailyOffer(daily: DailyState, now: number): DailyOffer
	local count = #Config.DAILY_REWARDS
	if daily.lastClaimAt <= 0 or daily.day <= 0 then
		return { available = true, day = 1, claimedDay = 0, nextDay = if count > 1 then 2 else 1 }
	end
	local claimed = math.clamp(math.floor(daily.day), 1, count)
	local nextDay = (claimed % count) + 1
	if sameUtcDay(daily.lastClaimAt, now) then
		return { available = false, day = claimed, claimedDay = claimed, nextDay = nextDay }
	end
	if now - daily.lastClaimAt > ServerConfig.DAILY_MISSED_SECONDS then
		return { available = true, day = 1, claimedDay = 0, nextDay = if count > 1 then 2 else 1 }
	end
	return { available = true, day = nextDay, claimedDay = claimed, nextDay = (nextDay % count) + 1 }
end

-- Si le jour UTC a changé, les quêtes du jour repartent de zéro. Renvoie true si réinitialisé.
local function refreshQuestDay(state: RetentionState, now: number): boolean
	local today = utcDayOf(now)
	if state.quests.day ~= today then
		state.quests.day = today
		state.quests.progress = {}
		state.quests.claimed = {}
		return true
	end
	return false
end

-- Cherche une quête du jour par son identifiant (nil si elle ne fait pas partie des 3 actives).
local function findTodayQuest(questId: string, utcDay: number): ServerConfig.QuestDef?
	for _, quest in ServerConfig.getDailyQuests(utcDay) do
		if quest.id == questId then
			return quest
		end
	end
	return nil
end

-- Note globale du joueur en dixièmes d'étoile (0 si absente ou invalide).
local function getRatingTenths(player: Player): number
	local raw = player:GetAttribute("Rating")
	if type(raw) ~= "number" or raw ~= raw then
		return 0
	end
	return math.clamp(math.floor(raw * 10 + 0.5), 0, 50)
end

-- Progression d'une quête du jour : pour « rating », la note courante (en dixièmes) est lue
-- en direct sur l'attribut Rating du joueur ; sinon c'est la progression enregistrée.
local function questProgress(quest: ServerConfig.QuestDef, state: RetentionState, player: Player): number
	if quest.kind == "rating" then
		return math.min(quest.target, getRatingTenths(player))
	end
	return math.clamp(state.quests.progress[quest.id] or 0, 0, quest.target)
end

-- État lisible de la progression d'une quête (« 3,6/4,0 ★ » pour la note, « 2/6 » sinon).
local function questProgressText(quest: ServerConfig.QuestDef, progress: number): string
	if quest.kind == "rating" then
		return string.format(
			"★ %d,%d/%d,%d",
			math.floor(progress / 10),
			progress % 10,
			math.floor(quest.target / 10),
			quest.target % 10
		)
	end
	return string.format("%d/%d", progress, quest.target)
end

-- Signature compacte de l'état affiché : sert à détecter un changement (minuit UTC, fin d'un
-- boost, note globale pour une quête « rating »).
local function stateSignature(state: RetentionState, now: number, player: Player?): string
	local offer = getDailyOffer(state.daily, now)
	local clock = os.clock()
	local cookActive = state.boost.cookPercent > 0 and state.boost.cookUntil > clock
	local tipActive = state.boost.tipPercent > 0 and state.boost.tipUntil > clock
	local ratingTenths = if player then getRatingTenths(player) else 0
	return string.format(
		"%d|%s|%d|%d|%s|%d|%s|%d|%d",
		utcDayOf(now),
		tostring(offer.available),
		offer.day,
		offer.claimedDay,
		tostring(cookActive),
		state.boost.cookPercent,
		tostring(tipActive),
		state.boost.tipPercent,
		ratingTenths
	)
end

------------------------------------------------------------------------------
-- État envoyé au client
------------------------------------------------------------------------------

-- Construit l'affichage complet (récompense du jour, 3 quêtes, boosts actifs).
local function buildView(state: RetentionState, now: number, player: Player): { [string]: any }
	local offer = getDailyOffer(state.daily, now)
	local reward = Config.getDailyReward(offer.day)
	local utcDay = utcDayOf(now)

	local questsView: { any } = {}
	for _, quest in ServerConfig.getDailyQuests(utcDay) do
		local progress = questProgress(quest, state, player)
		local claimed = state.quests.claimed[quest.id] == true
		table.insert(questsView, {
			id = quest.id,
			kind = quest.kind,
			text = ServerConfig.getQuestText(quest),
			target = quest.target,
			progress = progress,
			progressText = questProgressText(quest, progress),
			reward = quest.reward,
			ready = progress >= quest.target and not claimed,
			claimed = claimed,
		})
	end

	local clock = os.clock()
	local cookActive = state.boost.cookPercent > 0 and state.boost.cookUntil > clock
	local tipActive = state.boost.tipPercent > 0 and state.boost.tipUntil > clock

	return {
		daily = {
			available = offer.available,
			day = offer.day,
			claimedDay = offer.claimedDay,
			nextDay = offer.nextDay,
			maxDay = #Config.DAILY_REWARDS,
			streak = offer.claimedDay, -- jours consécutifs déjà validés (0 = série à démarrer)
			reward = {
				cash = reward.cash,
				cookBoostPercent = reward.cookBoostPercent,
				cookBoostSeconds = reward.cookBoostSeconds,
				tipBoostPercent = reward.tipBoostPercent,
				tipBoostSeconds = reward.tipBoostSeconds,
				text = Config.getDailyRewardText(reward),
			},
		},
		quests = questsView,
		boosts = {
			cookPercent = if cookActive then state.boost.cookPercent else 0,
			cookRemaining = if cookActive then math.ceil(state.boost.cookUntil - clock) else 0,
			tipPercent = if tipActive then state.boost.tipPercent else 0,
			tipRemaining = if tipActive then math.ceil(state.boost.tipUntil - clock) else 0,
		},
	}
end

-- Envoie l'état courant au client (si le joueur est encore dans la partie).
local function sendState(player: Player)
	local state = statesByPlayer[player]
	if not state then
		return
	end
	local now = os.time()
	signaturesByPlayer[player] = stateSignature(state, now, player)
	if player.Parent == Players then
		RetentionUpdate:FireClient(player, buildView(state, now, player))
	end
end

------------------------------------------------------------------------------
-- API publique
------------------------------------------------------------------------------

-- Charge (ou initialise) la rétention d'un joueur à partir de sa fiche PlayerStore.
function RetentionService.loadPlayer(player: Player, daily: any, quests: any)
	local state: RetentionState = {
		daily = { lastClaimAt = 0, day = 0 },
		quests = { day = 0, progress = {}, claimed = {} },
		boost = { cookPercent = 0, cookUntil = 0, tipPercent = 0, tipUntil = 0 },
	}

	if type(daily) == "table" then
		if type(daily.lastClaimAt) == "number" and daily.lastClaimAt > 0 and daily.lastClaimAt < math.huge then
			state.daily.lastClaimAt = math.floor(daily.lastClaimAt)
			if type(daily.day) == "number" and daily.day >= 1 and daily.day < math.huge then
				state.daily.day = math.clamp(math.floor(daily.day), 1, #Config.DAILY_REWARDS)
			end
		end
	end

	if type(quests) == "table" then
		if type(quests.day) == "number" and quests.day >= 0 and quests.day < math.huge then
			state.quests.day = math.floor(quests.day)
		end
		if type(quests.progress) == "table" then
			for id, value in quests.progress do
				local quest = if type(id) == "string" then ServerConfig.getQuest(id) else nil
				if quest and type(value) == "number" and value >= 0 and value < math.huge then
					state.quests.progress[id] = math.min(math.floor(value), quest.target)
				end
			end
		end
		if type(quests.claimed) == "table" then
			for id, value in quests.claimed do
				if value == true and type(id) == "string" and ServerConfig.getQuest(id) ~= nil then
					state.quests.claimed[id] = true
				end
			end
		end
	end

	statesByPlayer[player] = state
	refreshQuestDay(state, os.time())
	sendState(player)
end

-- Oublie toutes les données de rétention d'un joueur qui quitte la partie.
function RetentionService.unloadPlayer(player: Player)
	statesByPlayer[player] = nil
	lastDailyClaim[player] = nil
	lastQuestClaim[player] = nil
	signaturesByPlayer[player] = nil
end

-- Copie de la récompense quotidienne pour la sauvegarde (PlayerStore).
function RetentionService.getDailyData(player: Player): DailySave
	local state = statesByPlayer[player]
	if not state then
		return { lastClaimAt = 0, day = 0 }
	end
	return { lastClaimAt = state.daily.lastClaimAt, day = state.daily.day }
end

-- Copie des quêtes du jour pour la sauvegarde (PlayerStore).
function RetentionService.getQuestData(player: Player): QuestSave
	local state = statesByPlayer[player]
	if not state then
		return { day = 0, progress = {}, claimed = {} }
	end
	local progress: { [string]: number } = table.clone(state.quests.progress)
	local claimed: { [string]: boolean } = table.clone(state.quests.claimed)
	return { day = state.quests.day, progress = progress, claimed = claimed }
end

-- Envoie l'état de rétention au client (réponse à RequestRetentionState).
function RetentionService.sendState(player: Player)
	sendState(player)
end

-- Ajoute de la progression aux quêtes du jour dont la famille correspond (serve, earn, upgrade, review).
function RetentionService.addProgress(player: Player, kind: string, amount: number)
	local state = statesByPlayer[player]
	if not state then
		return
	end
	-- `not (amount >= 1)` est vrai pour un nombre negatif, NaN ou infini.
	if type(kind) ~= "string" or type(amount) ~= "number" or not (amount >= 1) or amount >= math.huge then
		return
	end
	local gain = math.floor(amount)
	if gain < 1 then
		return
	end

	local now = os.time()
	local changed = refreshQuestDay(state, now)
	for _, quest in ServerConfig.getDailyQuests(utcDayOf(now)) do
		if quest.kind == kind and state.quests.claimed[quest.id] ~= true then
			local current = state.quests.progress[quest.id] or 0
			if current < quest.target then
				state.quests.progress[quest.id] = math.min(quest.target, current + gain)
				changed = true
			end
		end
	end
	if changed then
		sendState(player)
	end
end

-- Réclame la récompense quotidienne du jour. Renvoie true si elle a été accordée.
function RetentionService.claimDaily(player: Player): boolean
	local state = statesByPlayer[player]
	local currentHooks = hooks
	if not state or not currentHooks then
		return false
	end

	local nowClock = os.clock()
	local last = lastDailyClaim[player]
	if last and nowClock - last < DAILY_CLAIM_COOLDOWN then
		return false
	end
	lastDailyClaim[player] = nowClock

	local now = os.time()
	refreshQuestDay(state, now)
	local offer = getDailyOffer(state.daily, now)
	if not offer.available then
		return false
	end
	local reward = Config.getDailyReward(offer.day)

	-- 1. Vérifications terminées : on modifie l'état et on paie tout de suite (aucune attente).
	state.daily.lastClaimAt = now
	state.daily.day = offer.day
	if reward.cookBoostPercent > 0 and reward.cookBoostSeconds > 0 then
		state.boost.cookPercent = reward.cookBoostPercent
		state.boost.cookUntil = nowClock + reward.cookBoostSeconds
	end
	if reward.tipBoostPercent > 0 and reward.tipBoostSeconds > 0 then
		state.boost.tipPercent = reward.tipBoostPercent
		state.boost.tipUntil = nowClock + reward.tipBoostSeconds
	end
	if reward.cash > 0 then
		currentHooks.addMoney(player, reward.cash)
	end

	-- 2. On prévient le client, puis on sauvegarde la fiche.
	RetentionNotice:FireClient(
		player,
		"daily",
		string.format("Récompense du jour %d réclamée !", offer.day),
		Config.getDailyRewardText(reward)
	)
	sendState(player)
	currentHooks.savePlayer(player)
	return true
end

-- Réclame la récompense d'une quête du jour terminée. Renvoie true si elle a été accordée.
function RetentionService.claimQuest(player: Player, questId: any): boolean
	local state = statesByPlayer[player]
	local currentHooks = hooks
	if not state or not currentHooks then
		return false
	end
	if type(questId) ~= "string" or #questId == 0 or #questId > QUEST_ID_MAX_LENGTH then
		return false
	end

	local nowClock = os.clock()
	local last = lastQuestClaim[player]
	if last and nowClock - last < QUEST_CLAIM_COOLDOWN then
		return false
	end
	lastQuestClaim[player] = nowClock

	local now = os.time()
	refreshQuestDay(state, now)
	local quest = findTodayQuest(questId, utcDayOf(now))
	if not quest then
		return false
	end
	if state.quests.claimed[quest.id] == true then
		return false
	end
	local progress = questProgress(quest, state, player)
	if progress < quest.target then
		return false
	end

	-- 1. Vérifications terminées : on marque la quête et on paie tout de suite.
	state.quests.claimed[quest.id] = true
	state.quests.progress[quest.id] = quest.target
	currentHooks.addMoney(player, quest.reward)

	-- 2. On prévient le client, puis on sauvegarde la fiche.
	RetentionNotice:FireClient(
		player,
		"quest",
		"Quête terminée !",
		string.format("« %s » — +%s €", ServerConfig.getQuestText(quest), Config.formatMoney(quest.reward))
	)
	sendState(player)
	currentHooks.savePlayer(player)
	return true
end

-- Multiplicateur de temps de cuisson du boost quotidien actif (1 = aucun boost).
function RetentionService.getCookTimeMultiplier(player: Player): number
	local state = statesByPlayer[player]
	if not state then
		return 1
	end
	local boost = state.boost
	if boost.cookPercent > 0 and boost.cookUntil > os.clock() then
		return math.max(0.25, 1 - boost.cookPercent / 100)
	end
	return 1
end

-- Multiplicateur de pourboires du bonus quotidien actif (1 = aucun bonus).
function RetentionService.getTipMultiplier(player: Player): number
	local state = statesByPlayer[player]
	if not state then
		return 1
	end
	local boost = state.boost
	if boost.tipPercent > 0 and boost.tipUntil > os.clock() then
		return 1 + boost.tipPercent / 100
	end
	return 1
end

-- Démarre les RemoteEvents et la boucle d'entretien (à appeler une seule fois par TycoonServer).
function RetentionService.init(newHooks: Hooks)
	hooks = newHooks
	if started then
		return
	end
	started = true

	-- Récompense quotidienne : aucun argument accepté, tout est décidé par le serveur.
	ClaimDailyReward.OnServerEvent:Connect(function(player: Player)
		RetentionService.claimDaily(player)
	end)

	-- Quête : le client envoie seulement l'identifiant de la quête qu'il veut réclamer.
	ClaimQuestReward.OnServerEvent:Connect(function(player: Player, questId: any)
		RetentionService.claimQuest(player, questId)
	end)

	-- Boucle d'entretien : passage au jour UTC suivant (nouvelles quêtes, récompense du jour)
	-- et fin des boosts temporaires. On n'envoie l'état que s'il a réellement changé.
	task.spawn(function()
		while true do
			task.wait(MAINTENANCE_INTERVAL)
			local now = os.time()
			for player, state in statesByPlayer do
				refreshQuestDay(state, now)
				local signature = stateSignature(state, now, player)
				if signaturesByPlayer[player] ~= signature then
					sendState(player)
				end
			end
		end
	end)
end

return RetentionService

--!strict
--[[
	RetentionService (module serveur)
	Gère la rétention des joueurs :
	- récompense quotidienne sur 7 jours (argent, boost de cuisson, bonus de pourboires) ;
	- 3 quêtes quotidiennes générées par jour UTC, avec progression et récompense à réclamer.

	Le serveur décide de tout : le client ne fait qu'afficher l'état envoyé par
	RetentionState et demander une réclamation (ClaimDailyReward, ClaimQuest).
	Les récompenses ne sont accordées qu'après vérification côté serveur.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = Shared:WaitForChild("Remotes")
local ClaimDailyReward = Remotes:WaitForChild("ClaimDailyReward") :: RemoteEvent
local ClaimQuest = Remotes:WaitForChild("ClaimQuest") :: RemoteEvent
local RetentionState = Remotes:WaitForChild("RetentionState") :: RemoteEvent
local Notify = Remotes:WaitForChild("Notify") :: RemoteEvent

local SECONDS_PER_DAY = 86400
local DAILY_CLAIM_COOLDOWN = 0.2
local QUEST_CLAIM_COOLDOWN = 0.2
local STATE_REQUEST_COOLDOWN = 0.25
local DAY_CHANGE_CHECK_INTERVAL = 30

type DailyState = {
	lastClaimAt: number,
	streak: number,
	cookBoost: number,
	cookBoostUntil: number,
	tipBoost: number,
	tipBoostUntil: number,
}

type QuestEntryState = {
	progress: number,
	claimed: boolean,
}

type QuestPayload = {
	key: string,
	kind: string,
	text: string,
	target: number,
	reward: number,
	progress: number,
	claimed: boolean,
	complete: boolean,
}

type PlayerRetention = {
	daily: DailyState,
	questDay: number,
	quests: { QuestEntryState },
	lastDailyRequest: number,
	lastQuestRequest: number,
	lastStateRequest: number,
}

-- Partie de la fiche joueur gérée par ce module.
export type SavedRetention = {
	daily: DailyState,
	quests: { day: number, entries: { QuestEntryState } },
}

export type SnapshotRetention = SavedRetention

export type Context = {
	addMoney: (player: Player, amount: number) -> (),
}

local RetentionService = {}

-- Pour chaque joueur chargé : son état de rétention (jamais pour un joueur non chargé).
local retentionByPlayer: { [Player]: PlayerRetention } = {}
local context: Context? = nil

------------------------------------------------------------------------------
-- Petites fonctions
------------------------------------------------------------------------------

-- Numéro du jour UTC pour un horodatage (os.time()).
local function utcDay(timestamp: number): number
	return math.floor(timestamp / SECONDS_PER_DAY)
end

local function defaultDaily(): DailyState
	return {
		lastClaimAt = 0,
		streak = 0,
		cookBoost = 1,
		cookBoostUntil = 0,
		tipBoost = 1,
		tipBoostUntil = 0,
	}
end

local function defaultQuests(): { QuestEntryState }
	local quests: { QuestEntryState } = {}
	for index = 1, Config.DAILY_QUEST_COUNT do
		quests[index] = { progress = 0, claimed = false }
	end
	return quests
end

-- La récompense du jour est-elle disponible ?
-- Oui si jamais réclamée, si plus de 48 h se sont écoulées (série réinitialisée),
-- ou si le jour UTC a changé depuis la dernière réclamation.
local function canClaimDaily(daily: DailyState, now: number): boolean
	if daily.lastClaimAt <= 0 then
		return true
	end
	if now - daily.lastClaimAt > Config.DAILY_RESET_SECONDS then
		return true
	end
	return utcDay(now) > utcDay(daily.lastClaimAt)
end

-- Jour de la série qui sera réclamé (aujourd'hui si disponible, sinon le prochain jour).
local function computeClaimDay(daily: DailyState, now: number): number
	local count = Config.DAILY_REWARD_COUNT
	if daily.lastClaimAt <= 0 or now - daily.lastClaimAt > Config.DAILY_RESET_SECONDS then
		return 1
	end
	local streak = math.clamp(math.floor(daily.streak), 0, count)
	if streak == 0 then
		return 1
	end
	return (streak % count) + 1
end

-- Applique un boost temporaire sans affaiblir un boost déjà actif.
local function applyBoost(
	currentMultiplier: number,
	currentUntil: number,
	newMultiplier: number,
	newSeconds: number,
	now: number
): (number, number)
	if newMultiplier <= 1 or newSeconds <= 0 then
		return currentMultiplier, currentUntil
	end
	if currentUntil > now then
		if newMultiplier > currentMultiplier then
			return newMultiplier, now + newSeconds
		elseif newMultiplier == currentMultiplier then
			return currentMultiplier, math.max(currentUntil, now + newSeconds)
		end
		return currentMultiplier, currentUntil
	end
	return newMultiplier, now + newSeconds
end

-- Si le jour UTC a changé, les 3 quêtes sont régénérées à zéro.
-- Renvoie true si l'état a changé.
local function refreshQuestDay(state: PlayerRetention, now: number): boolean
	local today = utcDay(now)
	if state.questDay == today then
		return false
	end
	state.questDay = today
	state.quests = defaultQuests()
	return true
end

local function buildPayload(player: Player, state: PlayerRetention)
	local now = os.time()
	local today = utcDay(now)
	local defs = Config.getDailyQuests(state.questDay, player.UserId)

	local quests: { QuestPayload } = {}
	for index, def in defs do
		local entry = state.quests[index]
		if not entry then
			entry = { progress = 0, claimed = false }
			state.quests[index] = entry
		end
		local progress = math.clamp(entry.progress, 0, def.target)
		table.insert(quests, {
			key = def.key,
			kind = def.kind,
			text = def.text,
			target = def.target,
			reward = def.reward,
			progress = progress,
			claimed = entry.claimed,
			complete = progress >= def.target,
		})
	end

	local claimDay = computeClaimDay(state.daily, now)
	local reward = Config.getDailyReward(claimDay)
	local cookActive = state.daily.cookBoost > 1 and state.daily.cookBoostUntil > now
	local tipActive = state.daily.tipBoost > 1 and state.daily.tipBoostUntil > now

	return {
		day = today,
		daily = {
			canClaim = canClaimDaily(state.daily, now),
			streak = state.daily.streak,
			claimDay = claimDay,
			rewardText = Config.formatDailyReward(reward),
			cash = reward.cash,
			cookBoost = if cookActive then state.daily.cookBoost else 1,
			cookBoostRemaining = if cookActive then state.daily.cookBoostUntil - now else 0,
			tipBoost = if tipActive then state.daily.tipBoost else 1,
			tipBoostRemaining = if tipActive then state.daily.tipBoostUntil - now else 0,
		},
		quests = quests,
	}
end

-- Envoie l'état complet de rétention au client du joueur.
local function sendState(player: Player)
	local state = retentionByPlayer[player]
	if not state then
		return
	end
	RetentionState:FireClient(player, buildPayload(player, state))
end

------------------------------------------------------------------------------
-- API publique
------------------------------------------------------------------------------

-- Prépare l'état d'un joueur chargé (saved = nil si le chargement a échoué).
function RetentionService.onPlayerLoaded(player: Player, saved: SavedRetention?)
	local daily = defaultDaily()
	local quests = defaultQuests()
	local questDay = 0

	if saved then
		daily = {
			lastClaimAt = saved.daily.lastClaimAt,
			streak = saved.daily.streak,
			cookBoost = saved.daily.cookBoost,
			cookBoostUntil = saved.daily.cookBoostUntil,
			tipBoost = saved.daily.tipBoost,
			tipBoostUntil = saved.daily.tipBoostUntil,
		}
		questDay = saved.quests.day
		for index = 1, Config.DAILY_QUEST_COUNT do
			local entry = saved.quests.entries[index]
			if entry then
				quests[index] = { progress = entry.progress, claimed = entry.claimed }
			end
		end
	end

	local state: PlayerRetention = {
		daily = daily,
		questDay = questDay,
		quests = quests,
		lastDailyRequest = -1,
		lastQuestRequest = -1,
		lastStateRequest = -1,
	}
	retentionByPlayer[player] = state
	refreshQuestDay(state, os.time())
end

-- Oublie toutes les données d'un joueur (appelé à son départ).
function RetentionService.removePlayer(player: Player)
	retentionByPlayer[player] = nil
end

-- Envoie l'état au client (utile juste après l'arrivée).
function RetentionService.syncPlayer(player: Player)
	sendState(player)
end

-- Copie l'état de rétention pour la sauvegarde (tables neuves).
function RetentionService.buildSnapshot(player: Player): SnapshotRetention?
	local state = retentionByPlayer[player]
	if not state then
		return nil
	end
	local entries: { QuestEntryState } = {}
	for index = 1, Config.DAILY_QUEST_COUNT do
		local entry = state.quests[index] or { progress = 0, claimed = false }
		entries[index] = { progress = entry.progress, claimed = entry.claimed }
	end
	return {
		daily = {
			lastClaimAt = state.daily.lastClaimAt,
			streak = state.daily.streak,
			cookBoost = state.daily.cookBoost,
			cookBoostUntil = state.daily.cookBoostUntil,
			tipBoost = state.daily.tipBoost,
			tipBoostUntil = state.daily.tipBoostUntil,
		},
		quests = { day = state.questDay, entries = entries },
	}
end

-- Progression des quêtes quand une pizza est servie (montant gagné = pizza + pourboire).
function RetentionService.onPizzaServed(player: Player, earned: number)
	local state = retentionByPlayer[player]
	if not state then
		return
	end
	local now = os.time()
	local changed = refreshQuestDay(state, now)
	local defs = Config.getDailyQuests(state.questDay, player.UserId)
	for index, def in defs do
		local entry = state.quests[index]
		if entry and not entry.claimed and entry.progress < def.target then
			if def.kind == "serve" then
				entry.progress = math.min(entry.progress + 1, def.target)
				changed = true
			elseif def.kind == "earn" then
				local gain = math.max(math.floor(earned), 0)
				if gain > 0 then
					entry.progress = math.min(entry.progress + gain, def.target)
					changed = true
				end
			end
		end
	end
	if changed then
		sendState(player)
	end
end

-- Progression des quêtes quand une amélioration est achetée.
function RetentionService.onUpgradeBought(player: Player)
	local state = retentionByPlayer[player]
	if not state then
		return
	end
	local now = os.time()
	local changed = refreshQuestDay(state, now)
	local defs = Config.getDailyQuests(state.questDay, player.UserId)
	for index, def in defs do
		local entry = state.quests[index]
		if entry and not entry.claimed and entry.progress < def.target and def.kind == "upgrade" then
			entry.progress = math.min(entry.progress + 1, def.target)
			changed = true
		end
	end
	if changed then
		sendState(player)
	end
end

-- Multiplicateur de cuisson actif (1 si aucun boost).
function RetentionService.getCookBoost(player: Player): number
	local state = retentionByPlayer[player]
	if not state then
		return 1
	end
	local now = os.time()
	if state.daily.cookBoost > 1 and state.daily.cookBoostUntil > now then
		return state.daily.cookBoost
	end
	return 1
end

-- Multiplicateur de pourboires actif (1 si aucun bonus).
function RetentionService.getTipBoost(player: Player): number
	local state = retentionByPlayer[player]
	if not state then
		return 1
	end
	local now = os.time()
	if state.daily.tipBoost > 1 and state.daily.tipBoostUntil > now then
		return state.daily.tipBoost
	end
	return 1
end

-- Réclamation de la récompense quotidienne (aucun argument utilisé).
local function onClaimDaily(player: Player)
	local state = retentionByPlayer[player]
	local ctx = context
	if not state or not ctx then
		return
	end

	local clock = os.clock()
	if clock - state.lastDailyRequest < DAILY_CLAIM_COOLDOWN then
		return
	end
	state.lastDailyRequest = clock

	local now = os.time()
	refreshQuestDay(state, now)
	if not canClaimDaily(state.daily, now) then
		sendState(player)
		return
	end

	local claimDay = computeClaimDay(state.daily, now)
	local reward = Config.getDailyReward(claimDay)
	state.daily.lastClaimAt = now
	state.daily.streak = claimDay
	state.daily.cookBoost, state.daily.cookBoostUntil =
		applyBoost(state.daily.cookBoost, state.daily.cookBoostUntil, reward.cookBoost, reward.cookBoostSeconds, now)
	state.daily.tipBoost, state.daily.tipBoostUntil =
		applyBoost(state.daily.tipBoost, state.daily.tipBoostUntil, reward.tipBoost, reward.tipBoostSeconds, now)

	-- Vérification et récompense dans le même fil, sans attente.
	ctx.addMoney(player, reward.cash)
	sendState(player)
	Notify:FireClient(
		player,
		"daily",
		string.format("Jour %d réclamé : %s", claimDay, Config.formatDailyReward(reward))
	)
end

-- Réclamation d'une quête (argument : numéro de quête 1 à 3).
local function onClaimQuest(player: Player, index: any)
	local state = retentionByPlayer[player]
	local ctx = context
	if not state or not ctx then
		return
	end

	if
		type(index) ~= "number"
		or index ~= index
		or index < 1
		or index > Config.DAILY_QUEST_COUNT
		or index ~= math.floor(index)
	then
		return
	end
	local slot = math.floor(index)

	local clock = os.clock()
	if clock - state.lastQuestRequest < QUEST_CLAIM_COOLDOWN then
		return
	end
	state.lastQuestRequest = clock

	local now = os.time()
	refreshQuestDay(state, now)
	local defs = Config.getDailyQuests(state.questDay, player.UserId)
	local def = defs[slot]
	local entry = state.quests[slot]
	if not def or not entry then
		return
	end
	if entry.claimed or entry.progress < def.target then
		sendState(player)
		return
	end

	entry.claimed = true
	ctx.addMoney(player, def.reward)
	sendState(player)
	Notify:FireClient(player, "quest", string.format("Quête récompensée : +%s €", Config.formatMoney(def.reward)))
end

-- Branche les messages et la boucle de changement de jour.
function RetentionService.start(ctx: Context)
	context = ctx

	ClaimDailyReward.OnServerEvent:Connect(function(player: Player)
		onClaimDaily(player)
	end)
	ClaimQuest.OnServerEvent:Connect(onClaimQuest)

	-- Le client demande l'état à son arrivée (réponse envoyée à tous ses scripts locaux).
	RetentionState.OnServerEvent:Connect(function(player: Player)
		local state = retentionByPlayer[player]
		if not state then
			return
		end
		local clock = os.clock()
		if clock - state.lastStateRequest < STATE_REQUEST_COOLDOWN then
			return
		end
		state.lastStateRequest = clock
		sendState(player)
	end)

	-- Change de jour UTC pendant que le joueur est connecté : nouvelles quêtes à minuit UTC.
	task.spawn(function()
		while true do
			task.wait(DAY_CHANGE_CHECK_INTERVAL)
			local now = os.time()
			for player, state in retentionByPlayer do
				if refreshQuestDay(state, now) then
					sendState(player)
				end
			end
		end
	end)
end

return RetentionService

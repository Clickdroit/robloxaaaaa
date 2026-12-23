--!strict
--[[
	EventService (module serveur)
	Déclenche les événements dynamiques du serveur :
	- le « Rush du Midi » : afflux de clients (ils arrivent presque 2× plus vite) et
	  pourboires ×2,5 pendant 75 s ;
	- l'« Heure VIP » : beaucoup plus de clients VIP (chance ×2,5 ; leur facture est ×2)
	  et pourboires ×2 pendant 75 s ;
	- le « Critique Gastronomique » : client spécial envoyé régulièrement sur la parcelle
	  d'un joueur. S'il est servi avec plus de 55 % de patience, il paie ×3 et ajoute
	  5 étoiles à la note du propriétaire (voir OvenService).

	Le module ne touche jamais à l'argent : il fournit le multiplicateur de pourboire courant,
	le multiplicateur de chance VIP et le multiplicateur d'intervalle entre clients (lus par
	TycoonServer / OvenService / AmbianceService), et prévient les clients avec
	l'UnreliableRemoteEvent « EventNotice » (kind, titre, message, durée en secondes ;
	payload < 250 octets : une bannière perdue n'a aucun effet sur le jeu).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ServerStorage = game:GetService("ServerStorage")
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local Remotes = Shared:WaitForChild("Remotes")
-- Effets éphémères (bannière + compte à rebours côté client) : perte sans conséquence.
local EventNotice = Remotes:WaitForChild("EventNotice") :: UnreliableRemoteEvent

local EventService = {}

export type ActiveEvent = {
	kind: string, -- "rush" ou "vipNight"
	name: string,
	tipMultiplier: number,
	endsAt: number, -- horloge (os.clock) de fin de l'événement
}

-- Rappels fournis par TycoonServer.
export type Hooks = {
	-- Liste des joueurs qui ont une parcelle active (candidats pour un Critique Gastronomique).
	getActivePlayers: () -> { Player },
	-- Fait apparaître un Critique Gastronomique sur la parcelle du joueur. Renvoie false si impossible.
	spawnCritic: (player: Player) -> boolean,
}

local hooks: Hooks? = nil
local activeRush: ActiveEvent? = nil
local activeVipNight: ActiveEvent? = nil
local started = false

-- Texte lisible d'une durée en secondes (« 1 min 15 s », « 45 secondes »).
local function formatDuration(seconds: number): string
	if seconds >= 60 then
		local minutes = math.floor(seconds / 60)
		local rest = math.floor(seconds % 60)
		if rest == 0 then
			return string.format("%d minute%s", minutes, if minutes > 1 then "s" else "")
		end
		return string.format("%d min %02d s", minutes, rest)
	end
	return string.format("%d secondes", seconds)
end

-- Multiplicateur lisible avec une virgule (2.5 -> "2,5", 2 -> "2").
local function formatMultiplier(value: number): string
	local rounded = math.floor(value * 10 + 0.5) / 10
	if rounded == math.floor(rounded) then
		return tostring(math.floor(rounded))
	end
	return (string.format("%.1f", rounded):gsub("%.", ","))
end

-- Vrai si un événement est encore actif (horloge locale du serveur).
local function isActive(event: ActiveEvent?): boolean
	return event ~= nil and os.clock() < event.endsAt
end

-- Démarre le Rush du Midi : prévient tous les clients et active l'afflux de clients + pourboires.
local function startRush()
	local ev = ServerConfig.Events
	local now = os.clock()
	activeRush = {
		kind = "rush",
		name = ev.rushName,
		tipMultiplier = ev.rushTipMultiplier,
		endsAt = now + ev.rushDurationSeconds,
	}
	EventNotice:FireAllClients(
		"rush",
		string.format("%s !", ev.rushName),
		string.format(
			"Clients ×%s et pourboires ×%s pendant %s — sors les pizzas !",
			formatMultiplier(1 / ev.rushSpawnMultiplier),
			formatMultiplier(ev.rushTipMultiplier),
			formatDuration(ev.rushDurationSeconds)
		),
		ev.rushDurationSeconds
	)
end

-- Termine le Rush du Midi et prévient tous les clients.
local function stopRush()
	if activeRush == nil then
		return
	end
	activeRush = nil
	EventNotice:FireAllClients(
		"rushEnd",
		string.format("%s terminé", ServerConfig.Events.rushName),
		"Les clients reviennent au rythme normal."
	)
end

-- Démarre l'Heure VIP : plus de clients VIP (gros billets) et pourboires boostés.
local function startVipNight()
	local ev = ServerConfig.Events
	activeVipNight = {
		kind = "vipNight",
		name = ev.vipNightName,
		tipMultiplier = ev.vipTipMultiplier,
		endsAt = os.clock() + ev.vipDurationSeconds,
	}
	EventNotice:FireAllClients(
		"vipNight",
		string.format("%s !", ev.vipNightName),
		string.format(
			"Clients VIP ×%s (facture ×%s) et pourboires ×%s pendant %s !",
			formatMultiplier(ev.vipChanceMultiplier),
			formatMultiplier(ServerConfig.VIP_PAY_MULTIPLIER),
			formatMultiplier(ev.vipTipMultiplier),
			formatDuration(ev.vipDurationSeconds)
		),
		ev.vipDurationSeconds
	)
end

-- Termine l'Heure VIP et prévient tous les clients.
local function stopVipNight()
	if activeVipNight == nil then
		return
	end
	activeVipNight = nil
	EventNotice:FireAllClients(
		"vipNightEnd",
		string.format("%s terminée", ServerConfig.Events.vipNightName),
		"Les pourboires reviennent à la normale."
	)
end

-- Multiplicateur de pourboire en cours : Rush du Midi ×2,5, Heure VIP ×2 (cumulables).
function EventService.getTipMultiplier(): number
	local multiplier = 1
	local rush = activeRush
	if rush and os.clock() < rush.endsAt then
		multiplier *= rush.tipMultiplier
	end
	local vipNight = activeVipNight
	if vipNight and os.clock() < vipNight.endsAt then
		multiplier *= vipNight.tipMultiplier
	end
	return multiplier
end

-- Multiplicateur de l'intervalle entre deux clients (×0,55 pendant le Rush du Midi, ×1 sinon).
function EventService.getSpawnIntervalMultiplier(): number
	local rush = activeRush
	if rush and os.clock() < rush.endsAt then
		return ServerConfig.Events.rushSpawnMultiplier
	end
	return 1
end

-- Multiplicateur de la probabilité qu'un client soit VIP (×2,5 pendant l'Heure VIP, ×1 sinon).
function EventService.getVipChanceMultiplier(): number
	local vipNight = activeVipNight
	if vipNight and os.clock() < vipNight.endsAt then
		return ServerConfig.Events.vipChanceMultiplier
	end
	return 1
end

-- Vrai si un événement global (Rush ou Heure VIP) est en cours.
function EventService.isEventActive(): boolean
	return isActive(activeRush) or isActive(activeVipNight)
end

-- Événement global en cours (nil si aucun). Sert au HUD et aux tests.
function EventService.getActiveEvent(): ActiveEvent?
	if isActive(activeRush) then
		return activeRush
	elseif isActive(activeVipNight) then
		return activeVipNight
	end
	return nil
end

-- Liste des événements actifs (Rush et/ou Heure VIP).
function EventService.getActiveEvents(): { ActiveEvent }
	local list: { ActiveEvent } = {}
	if isActive(activeRush) then
		table.insert(list, activeRush :: ActiveEvent)
	end
	if isActive(activeVipNight) then
		table.insert(list, activeVipNight :: ActiveEvent)
	end
	return list
end

-- Démarre les deux boucles d'événements (à appeler une seule fois par TycoonServer).
function EventService.init(newHooks: Hooks)
	if started then
		return
	end
	started = true
	hooks = newHooks
	local ev = ServerConfig.Events

	-- 1. Rush du Midi : premier événement après firstDelaySeconds, puis un toutes les
	--    (rushDurationSeconds + intervalSeconds) secondes.
	task.spawn(function()
		task.wait(ev.firstDelaySeconds)
		while true do
			startRush()
			task.wait(ev.rushDurationSeconds)
			stopRush()
			task.wait(ev.intervalSeconds)
		end
	end)

	-- 1 bis. Heure VIP : première soirée après vipFirstDelaySeconds, puis une toutes les
	--        (vipDurationSeconds + vipIntervalSeconds) secondes (décalée par rapport au Rush).
	task.spawn(function()
		task.wait(ev.vipFirstDelaySeconds)
		while true do
			startVipNight()
			task.wait(ev.vipDurationSeconds)
			stopVipNight()
			task.wait(ev.vipIntervalSeconds)
		end
	end)

	-- 2. Critique Gastronomique : délai aléatoire, puis tirage parmi les parcelles actives.
	--    Si la parcelle tirée est pleine, on essaie un autre joueur ; sinon on retente après 12 s.
	task.spawn(function()
		while true do
			local delay = ev.criticMinDelaySeconds
				+ (ev.criticMaxDelaySeconds - ev.criticMinDelaySeconds) * math.random()
			task.wait(delay)
			local currentHooks = hooks
			if currentHooks then
				local candidates = currentHooks.getActivePlayers()
				if #candidates > 0 and math.random() < ev.criticChance then
					local startIndex = math.random(1, #candidates)
					local spawned = false
					for offset = 0, #candidates - 1 do
						local player = candidates[((startIndex + offset - 1) % #candidates) + 1]
						if currentHooks.spawnCritic(player) then
							spawned = true
							EventNotice:FireClient(
								player,
								"critic",
								"Critique Gastronomique !",
								string.format(
									"Sers-le vite : facture ×%d et +%d ★ à ta note si sa patience reste au-dessus de %d %%.",
									ev.criticPayMultiplier,
									ev.criticRatingBonus,
									math.floor(ev.criticPatienceThreshold * 100 + 0.5)
								)
							)
							break
						end
					end
					if not spawned then
						task.wait(12)
					end
				end
			end
		end
	end)
end

return EventService

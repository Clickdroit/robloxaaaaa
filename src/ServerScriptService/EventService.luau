--!strict
--[[
	EventService (module serveur)
	Déclenche les événements dynamiques du serveur :
	- le « Rush du Midi » : événement périodique qui multiplie les pourboires (×2 pendant 2 min) ;
	- la « Soirée VIP » : événement périodique qui attire les clients VIP (probabilité ×2,6)
	  et augmente les pourboires (×1,5 pendant 90 s) ;
	- le « Critique Culinaire » : client spécial envoyé de temps en temps sur la parcelle
	  d'un joueur. S'il est servi avec plus de la moitié de sa patience, il paie ×3.

	Le module ne touche jamais à l'argent : il fournit le multiplicateur de pourboire courant,
	le multiplicateur de chance VIP (lus par TycoonServer) et prévient les clients avec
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
	-- Liste des joueurs qui ont une parcelle active (candidats pour un Critique Culinaire).
	getActivePlayers: () -> { Player },
	-- Fait apparaître un Critique Culinaire sur la parcelle du joueur. Renvoie false si impossible.
	spawnCritic: (player: Player) -> boolean,
}

local hooks: Hooks? = nil
local activeRush: ActiveEvent? = nil
local activeVipNight: ActiveEvent? = nil
local started = false

-- Texte lisible d'une durée en secondes (« 2 minutes », « 1 min 30 s », « 30 secondes »).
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

-- Vrai si un événement est encore actif (horloge locale du serveur).
local function isActive(event: ActiveEvent?): boolean
	return event ~= nil and os.clock() < event.endsAt
end

-- Démarre le Rush du Midi : prévient tous les clients et active le multiplicateur de pourboire.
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
			"Pourboires ×%s pendant %s !",
			tostring(ev.rushTipMultiplier),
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
		"Les pourboires reviennent à la normale."
	)
end

-- Démarre la Soirée VIP : plus de clients VIP et pourboires boostés.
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
			"Clients VIP ×%s et pourboires ×%s pendant %s !",
			tostring(ev.vipChanceMultiplier),
			tostring(ev.vipTipMultiplier),
			formatDuration(ev.vipDurationSeconds)
		),
		ev.vipDurationSeconds
	)
end

-- Termine la Soirée VIP et prévient tous les clients.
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

-- Multiplicateur de pourboire en cours : Rush du Midi ×2, Soirée VIP ×1,5 (cumulables).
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

-- Multiplicateur de la probabilité qu'un client soit VIP (×2,6 pendant la Soirée VIP, ×1 sinon).
function EventService.getVipChanceMultiplier(): number
	local vipNight = activeVipNight
	if vipNight and os.clock() < vipNight.endsAt then
		return ServerConfig.Events.vipChanceMultiplier
	end
	return 1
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

-- Liste des événements actifs (Rush et/ou Soirée VIP).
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

	-- 1 bis. Soirée VIP : première soirée après vipFirstDelaySeconds, puis une toutes les
	--        (vipDurationSeconds + vipIntervalSeconds) secondes.
	task.spawn(function()
		task.wait(ev.vipFirstDelaySeconds)
		while true do
			startVipNight()
			task.wait(ev.vipDurationSeconds)
			stopVipNight()
			task.wait(ev.vipIntervalSeconds)
		end
	end)

	-- 2. Critique Culinaire : délai aléatoire, puis tirage parmi les parcelles actives.
	--    En cas d'échec (parcelle pleine), on retente après 15 secondes.
	task.spawn(function()
		while true do
			local delay = ev.criticMinDelaySeconds
				+ (ev.criticMaxDelaySeconds - ev.criticMinDelaySeconds) * math.random()
			task.wait(delay)
			local currentHooks = hooks
			if currentHooks then
				local candidates = currentHooks.getActivePlayers()
				if #candidates > 0 and math.random() < ev.criticChance then
					local player = candidates[math.random(1, #candidates)]
					if currentHooks.spawnCritic(player) then
						EventNotice:FireClient(
							player,
							"critic",
							"Critique Culinaire !",
							string.format(
								"Sers-le vite : paiement ×%d si sa patience reste au-dessus de %d %%.",
								ev.criticPayMultiplier,
								math.floor(ev.criticPatienceThreshold * 100 + 0.5)
							)
						)
					else
						task.wait(15)
					end
				end
			end
		end
	end)
end

return EventService

--!strict
--[[
	EventService (module serveur)
	Déclenche les événements dynamiques du serveur :
	- le « Rush du Midi » : événement périodique qui multiplie les pourboires (×2 pendant 2 min) ;
	- le « Critique Culinaire » : client spécial envoyé de temps en temps sur la parcelle
	  d'un joueur. S'il est servi avec plus de la moitié de sa patience, il paie ×3.

	Le module ne touche jamais à l'argent : il fournit le multiplicateur de pourboire courant
	(lu par TycoonServer) et prévient les clients avec le RemoteEvent « EventNotice ».
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = Shared:WaitForChild("Remotes")
local EventNotice = Remotes:WaitForChild("EventNotice") :: RemoteEvent

local EventService = {}

export type ActiveEvent = {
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
local started = false

-- Texte lisible d'une durée en secondes (« 2 minutes », « 30 secondes »).
local function formatDuration(seconds: number): string
	if seconds >= 60 and seconds % 60 == 0 then
		local minutes = seconds / 60
		return string.format("%d minute%s", minutes, if minutes > 1 then "s" else "")
	end
	return string.format("%d secondes", seconds)
end

-- Démarre le Rush du Midi : prévient tous les clients et active le multiplicateur de pourboire.
local function startRush()
	local ev = Config.Events
	local now = os.clock()
	activeRush = {
		name = ev.rushName,
		tipMultiplier = ev.rushTipMultiplier,
		endsAt = now + ev.rushDurationSeconds,
	}
	EventNotice:FireAllClients(
		"rush",
		string.format("%s !", ev.rushName),
		string.format("Pourboires ×%d pendant %s !", ev.rushTipMultiplier, formatDuration(ev.rushDurationSeconds))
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
		string.format("%s terminé", Config.Events.rushName),
		"Les pourboires reviennent à la normale."
	)
end

-- Multiplicateur de pourboire en cours (×2 pendant le Rush du Midi, ×1 le reste du temps).
function EventService.getTipMultiplier(): number
	local rush = activeRush
	if rush and os.clock() < rush.endsAt then
		return rush.tipMultiplier
	end
	return 1
end

-- Événement global en cours (nil si aucun). Sert au HUD et aux tests.
function EventService.getActiveEvent(): ActiveEvent?
	local rush = activeRush
	if rush and os.clock() < rush.endsAt then
		return rush
	end
	return nil
end

-- Démarre les deux boucles d'événements (à appeler une seule fois par TycoonServer).
function EventService.init(newHooks: Hooks)
	if started then
		return
	end
	started = true
	hooks = newHooks
	local ev = Config.Events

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

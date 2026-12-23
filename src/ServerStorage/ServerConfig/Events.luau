--!strict
--[[
	ServerConfig.Events
	Événements dynamiques (Rush du Midi, Critique Culinaire, Soirée VIP).
	Réservé au serveur : les clients reçoivent seulement les bannières EventNotice.
]]

local Events = {}

Events.Events = {
	-- Rush du Midi : un événement périodique qui double les pourboires pendant 2 minutes.
	firstDelaySeconds = 90, -- délai avant le premier Rush après le démarrage du serveur
	intervalSeconds = 180, -- délai entre la fin d'un Rush et le début du suivant
	rushDurationSeconds = 120,
	rushTipMultiplier = 2,
	rushName = "Rush du Midi",
	-- Critique Culinaire : un client spécial qui arrive de temps en temps chez un joueur.
	criticMinDelaySeconds = 75,
	criticMaxDelaySeconds = 180,
	criticChance = 0.5, -- probabilité qu'un créneau fasse vraiment venir un critique
	criticPatienceThreshold = 0.5, -- au-dessus de 50 % de patience restante : paiement ×3
	criticPayMultiplier = 3,
	-- Soirée VIP : un événement périodique qui attire les clients VIP et booste les pourboires.
	vipNightName = "Soirée VIP",
	vipFirstDelaySeconds = 160, -- délai avant la première Soirée VIP après le démarrage du serveur
	vipDurationSeconds = 90,
	vipIntervalSeconds = 210, -- délai entre la fin d'une Soirée VIP et la suivante
	vipTipMultiplier = 1.5,
	vipChanceMultiplier = 2.6, -- probabilité de clients VIP multipliée pendant la Soirée VIP
}

return Events

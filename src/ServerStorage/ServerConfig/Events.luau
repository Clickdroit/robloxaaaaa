--!strict
--[[
	ServerConfig.Events
	Événements dynamiques (Rush du Midi, Critique Gastronomique, Heure VIP).
	Réservé au serveur : les clients reçoivent seulement les bannières EventNotice.

	Rythme : les deux événements globaux alternent sans se chevaucher — un Rush du Midi
	(75 s), 35 s de rythme normal, une Heure VIP (75 s), 35 s de rythme normal, puis un
	Rush… (un événement global démarre toutes les 110 s). Un Critique passe chez un joueur
	actif toutes les 60 à 120 secondes. Chaque événement change donc la façon de jouer
	pendant 1 à 2 minutes, avec une vraie pause entre deux pour que ça reste une rupture.
]]

local Events = {}

Events.Events = {
	-- Rush du Midi : un afflux de clients (ils arrivent presque 2× plus vite) et de gros pourboires.
	firstDelaySeconds = 60, -- délai avant le premier Rush après le démarrage du serveur
	intervalSeconds = 145, -- pause après la fin d'un Rush (début du suivant : 75 + 145 = 220 s après)
	rushDurationSeconds = 75,
	rushTipMultiplier = 2.5,
	rushSpawnMultiplier = 0.55, -- intervalle entre deux clients × 0,55 pendant le Rush
	rushName = "Rush du Midi",
	-- Critique Gastronomique : un client spécial qui arrive de temps en temps chez un joueur.
	-- S'il est servi avec assez de patience : facture ×3 et +5 étoiles ajoutées à la note.
	criticMinDelaySeconds = 60,
	criticMaxDelaySeconds = 120,
	criticChance = 0.65, -- probabilité qu'un créneau fasse vraiment venir un critique
	criticPatienceThreshold = 0.55, -- au-dessus de 55 % de patience restante : paiement ×3 + avis 5★
	criticPayMultiplier = 3,
	criticRatingBonus = 5, -- étoiles ajoutées à la note du propriétaire si le critique est conquis
	-- Heure VIP : un événement périodique qui attire les clients VIP (gros billets) et booste les pourboires.
	vipNightName = "Heure VIP",
	vipFirstDelaySeconds = 170, -- démarre 35 s après la fin du premier Rush (60 + 75 + 35)
	vipDurationSeconds = 75,
	vipIntervalSeconds = 145, -- pause après la fin d'une Heure VIP (même rythme que le Rush)
	vipTipMultiplier = 2,
	vipChanceMultiplier = 2.5, -- probabilité de clients VIP multipliée pendant l'Heure VIP
}

return Events

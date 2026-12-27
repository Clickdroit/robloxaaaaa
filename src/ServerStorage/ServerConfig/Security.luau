--!strict
--[[
	ServerConfig.Security
	Seuils anti-triche, délais anti-spam et limites réservés au serveur.
	Ces valeurs ne sont jamais répliquées au client.
]]

local Security = {}

-- Distance maximale (studs) entre le joueur et sa parcelle pour une demande d'achat.
Security.MAX_UPGRADE_DISTANCE = 28

-- Délai anti-spam entre deux demandes d'achat ou de nettoyage (secondes).
Security.UPGRADE_COOLDOWN = 0.2

-- Distances et délais des interactions avec le four et les clients (vérifiés côté serveur).
Security.OVEN_INTERACT_DISTANCE = 12
Security.SERVE_DISTANCE = 12
Security.OVEN_ACTION_COOLDOWN = 0.2
Security.SERVE_ACTION_COOLDOWN = 0.2

-- Contrats de lancement (chantier) : distance et délai anti-spam des interactions (gravats, piquets).
Security.STARTUP_INTERACT_DISTANCE = 12
Security.STARTUP_ACTION_COOLDOWN = 0.2

-- Boutons de construction du chantier (murs, four, comptoir, présentoir, poste du Chef) :
-- distance et délai anti-spam des interactions.
Security.CONSTRUCTION_INTERACT_DISTANCE = 12
Security.CONSTRUCTION_ACTION_COOLDOWN = 0.2

-- Pas de la boucle de cuisson (secondes) : un tic = un dixième de seconde.
Security.PRODUCTION_TICK = 0.1

-- Prestige : anti-spam des demandes et plafonds.
Security.PRESTIGE_COOLDOWN_SECONDS = 6
Security.PRESTIGE_REQUEST_DISTANCE = Security.MAX_UPGRADE_DISTANCE
Security.PRESTIGE_MAX_STARS = 1_000_000

-- Avis : anti-spam des demandes et longueur de l'historique gardé par joueur.
-- (Le client ne lit que cooldownSeconds et maxRatings dans Config.Reviews.)
Security.REVIEW_SUBMIT_COOLDOWN = 0.5
Security.REVIEW_DETECT_INTERVAL = 0.5
Security.REVIEW_MAX_HISTORY = 50

return Security

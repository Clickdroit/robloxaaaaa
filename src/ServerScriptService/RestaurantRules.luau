--!strict
--[[
	RestaurantRules (module serveur, pur Luau : aucune API Roblox)
	Règles d'ouverture du restaurant d'une parcelle « startup » (refonte tycoon) :
	- ouverture autorisée seulement quand tous les contrats de lancement sont validés ;
	- ouverture unique : une parcelle déjà ouverte n'est jamais rouverte (aucun doublon) ;
	- ancien joueur (legacy) : parcelle complète déjà en service, jamais concernée ;
	- gardes communes des interactions de service (propriétaire, restaurant ouvert, distance,
	  anti-spam), identiques pour le four, le présentoir et le service d'un client.

	Module sans require : testable hors Studio avec Lune. Il ne modifie jamais l'état : il
	renvoie un motif de refus (nil = accepté).
]]

-- Gardes d'une demande d'ouverture du restaurant.
export type OpenGuard = {
	plotKind: string, -- type de parcelle ("startup" attendu)
	legacy: boolean, -- ancien joueur (restaurant complet d'origine)
	completed: boolean, -- tous les contrats de lancement sont validés
	opened: boolean, -- restaurant déjà ouvert sur cette parcelle
}

-- Gardes d'une interaction de service (cuisiner, récupérer, servir).
export type ServiceGuard = {
	ownerMatches: boolean, -- le déclencheur est propriétaire de cette parcelle
	restaurantOpen: boolean, -- restaurant ouvert (parcelle startup) ou parcelle legacy
	nearEnough: boolean, -- distance serveur <= limite
	cooldownReady: boolean, -- délai anti-spam écoulé
}

local RestaurantRules = {}

-- Motif de refus d'une ouverture, ou nil si l'ouverture est acceptée.
-- Ordre : ancien joueur, type de parcelle, déjà ouverte, chantier incomplet.
function RestaurantRules.checkOpening(guard: OpenGuard): string?
	if guard.legacy then
		return "legacy"
	end
	if guard.plotKind ~= "startup" then
		return "plot"
	end
	if guard.opened then
		return "already_open"
	end
	if not guard.completed then
		return "incomplete"
	end
	return nil
end

-- Motif de refus d'une interaction de service, ou nil si elle est acceptée.
-- Ordre : propriétaire, restaurant ouvert, distance, anti-spam.
function RestaurantRules.checkInteraction(guard: ServiceGuard): string?
	if not guard.ownerMatches then
		return "owner"
	end
	if not guard.restaurantOpen then
		return "closed"
	end
	if not guard.nearEnough then
		return "distance"
	end
	if not guard.cooldownReady then
		return "cooldown"
	end
	return nil
end

return RestaurantRules

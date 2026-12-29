--!strict
--[[
	ConstructionSlotRules (module serveur, pur Luau : aucune API Roblox)
	Règles du déblocage des emplacements de construction :
	- gardes d'une interaction (propriétaire, parcelle de chantier, non legacy, distance,
	  anti-spam) ;
	- achat unique : construction connue, pas déjà possédée, prérequis remplis, Prestige
	  minimal, solde suffisant (0 ne débite rien), prix toujours lu dans le catalogue serveur ;
	- reconstruction idempotente : éléments possédés mais absents de la parcelle ;
	- accès aux améliorations, recettes et employés selon les équipements réellement construits
	  (aucune exception artificielle : le four, le comptoir et le présentoir sont nécessaires).

	Le module n'a aucun require : le catalogue (Config.Constructions) est passé en argument par
	ConstructionService et EconomyService, ce qui le rend testable hors Studio avec Lune.
	Il ne modifie jamais l'état : il renvoie un motif de refus (nil = accepté) ou la valeur à
	appliquer (prix, identifiants à reconstruire).
]]

export type ConstructionDef = {
	id: string,
	name: string,
	description: string,
	info: string,
	kind: any, -- "structure", "equipment", "furniture", "decor" ou "extension"
	price: number,
	prerequisites: { string },
	zone: string,
	minPrestige: number,
	unlocksZone: string?,
	unlocksRecipe: string?,
}

export type Catalog = {
	LIST: { ConstructionDef },
	ById: { [string]: ConstructionDef },
	prerequisitesMet: (id: string, owned: { [string]: boolean }) -> boolean,
}

export type Owned = { [string]: boolean }
export type Present = { [string]: boolean }

-- Gardes d'une demande de déblocage (revérifiées côté serveur à chaque déclenchement).
export type InteractionGuard = {
	ownerMatches: boolean, -- le demandeur est propriétaire de cette parcelle
	plotKind: string, -- type de parcelle ("startup" attendu)
	nearEnough: boolean, -- distance serveur : rayon + tolérance horizontale ET bonne hauteur
	cooldownReady: boolean, -- délai anti-spam écoulé
	legacy: boolean, -- ancien joueur (aucun emplacement de chantier)
}

local ConstructionSlotRules = {}

-- Éléments nécessaires au service réel des clients (CustomerService + OvenService).
ConstructionSlotRules.SERVICE_IDS = { "oven", "counter", "display" } :: { string }

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Motif de refus d'une interaction, ou nil si elle est acceptée.
-- Ordre : propriétaire, parcelle de chantier, ancien joueur, distance, anti-spam.
function ConstructionSlotRules.checkInteraction(guard: InteractionGuard): string?
	if not guard.ownerMatches then
		return "owner"
	end
	if guard.plotKind ~= "startup" then
		return "plot"
	end
	if guard.legacy then
		return "legacy"
	end
	if not guard.nearEnough then
		return "distance"
	end
	if not guard.cooldownReady then
		return "cooldown"
	end
	return nil
end

-- Prix serveur d'une construction (lu dans le catalogue, jamais envoyé par le client).
-- nil si l'identifiant est inconnu ou si le prix est invalide.
function ConstructionSlotRules.getPrice(catalog: Catalog, id: string): number?
	local def = catalog.ById[id]
	if def == nil then
		return nil
	end
	local price = def.price
	if not isFiniteNumber(price) or price < 0 then
		return nil
	end
	return price
end

-- Motif de refus d'un déblocage d'emplacement, ou nil s'il est accepté.
-- Un déblocage gratuit (prix 0) ne débite rien ; un déblocage payant exige un solde suffisant.
function ConstructionSlotRules.checkUnlock(
	catalog: Catalog,
	id: string,
	owned: Owned,
	money: number,
	rebirths: number
): string?
	local def = catalog.ById[id]
	if def == nil then
		return "unknown"
	end
	if owned[id] == true then
		return "owned"
	end
	if not catalog.prerequisitesMet(id, owned) then
		return "prerequisites"
	end
	if not isFiniteNumber(def.minPrestige) or def.minPrestige < 0 then
		return "prestige"
	end
	if not isFiniteNumber(rebirths) or rebirths < def.minPrestige then
		return "prestige"
	end
	local price = ConstructionSlotRules.getPrice(catalog, id)
	if price == nil then
		return "price"
	end
	if not isFiniteNumber(money) or money < price then
		return "money"
	end
	return nil
end

-- Constructions possédées mais absentes de la parcelle, dans l'ordre du catalogue
-- (reconstruction idempotente à la reconnexion : un élément déjà présent n'est jamais recréé).
function ConstructionSlotRules.getMissingConstructions(catalog: Catalog, owned: Owned, present: Present): { string }
	local missing: { string } = {}
	for _, def in catalog.LIST do
		if owned[def.id] == true and present[def.id] ~= true then
			table.insert(missing, def.id)
		end
	end
	return missing
end

-- Vrai si le service des clients peut ouvrir : four, comptoir et présentoir construits.
function ConstructionSlotRules.isServiceReady(owned: Owned): boolean
	for _, id in ConstructionSlotRules.SERVICE_IDS do
		if owned[id] ~= true then
			return false
		end
	end
	return true
end

-- Motif de refus d'une amélioration du restaurant, ou nil si elle est accessible.
-- Chaque amélioration dépend de l'équipement construit correspondant.
function ConstructionSlotRules.checkUpgrade(id: string, owned: Owned): string?
	if id == "oven" or id == "ovenSpeed" then
		return if owned.oven == true then nil else "equipment"
	elseif id == "counter" then
		return if owned.counter == true then nil else "equipment"
	elseif id == "display" then
		return if owned.display == true then nil else "equipment"
	elseif id == "tips" then
		return if ConstructionSlotRules.isServiceReady(owned) then nil else "service"
	elseif id == "terrace" then
		return if owned.terrace == true then nil else "equipment"
	end
	return "unknown"
end

-- Motif de refus d'un déblocage de recette payante, ou nil s'il est accessible.
-- Les recettes se vendent au service : four, comptoir et présentoir sont nécessaires.
function ConstructionSlotRules.checkRecipe(_id: string, owned: Owned): string?
	if ConstructionSlotRules.isServiceReady(owned) then
		return nil
	end
	return "service"
end

-- Motif de refus d'un recrutement ou d'une amélioration d'employé, ou nil si accessible.
-- Le Chef cuit au four ; le Serveur a besoin du service complet (comptoir et présentoir).
function ConstructionSlotRules.checkEmployee(id: string, owned: Owned): string?
	if id == "chef" then
		return if owned.oven == true then nil else "equipment"
	elseif id == "serveur" then
		return if ConstructionSlotRules.isServiceReady(owned) then nil else "service"
	end
	return "unknown"
end

return ConstructionSlotRules

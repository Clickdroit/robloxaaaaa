--!strict
--[[
	ConstructionRules (module serveur, pur Luau : aucune API Roblox)
	Règles des boutons de construction du chantier (refonte tycoon) :
	- constructions proposées par le contrat actif (une construction hors contrat n'a pas de bouton) ;
	- prérequis du catalogue, achat unique, prix serveur (0 € pour la construction offerte) ;
	- employé offert : Chef niveau 1 uniquement pendant le contrat open_service, une seule fois ;
	- gardes d'une interaction (propriétaire, parcelle de chantier, distance, anti-spam, legacy) ;
	- reconstruction idempotente : éléments possédés mais absents de la parcelle.

	Le module n'a aucun require : le catalogue (Config.Constructions) et la liste des contrats
	(Config.Startup.LIST) sont passés en argument par ConstructionService, ce qui le rend
	testable hors Studio avec Lune. Il ne modifie jamais l'état : il renvoie un motif de refus
	(nil = accepté) ou la valeur à appliquer (prix, identifiants à reconstruire).
]]

export type ConstructionKind = "structure" | "equipment" | "furniture" | "decor" | "extension"

export type ConstructionDef = {
	id: string,
	name: string,
	description: string,
	kind: ConstructionKind,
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

export type RequirementKind = "construction" | "recipe" | "employee"

export type Requirement = {
	kind: RequirementKind,
	id: string,
	level: number?,
}

export type ContractKind = "spots" | "build" | "hire"

export type Contract = {
	id: string,
	title: string,
	description: string,
	kind: ContractKind,
	spotsKind: string?,
	spotsCount: number?,
	requires: { Requirement },
	reward: number,
	unlocksConstruction: string?,
	unlocksEmployee: string?,
}

export type Owned = { [string]: boolean }
export type Employees = { [string]: number }
export type Present = { [string]: boolean }

-- Gardes d'une interaction de bouton (revérifiées côté serveur à chaque déclenchement).
export type InteractionGuard = {
	ownerMatches: boolean, -- le déclencheur est propriétaire de cette parcelle
	plotKind: string, -- type de parcelle ("startup" attendu)
	nearEnough: boolean, -- distance serveur <= limite
	cooldownReady: boolean, -- délai anti-spam écoulé
	legacy: boolean, -- ancien joueur (aucun bouton de chantier)
}

local ConstructionRules = {}

-- Constructions du chantier dans leur ordre de construction (reconstruction à la reconnexion).
ConstructionRules.PROGRESSION_IDS = { "foundation", "walls", "oven", "counter", "display" } :: { string }

-- Seul employé offert par un contrat de lancement : le Chef, au niveau 1.
ConstructionRules.FREE_EMPLOYEE_ID = "chef"
ConstructionRules.FREE_EMPLOYEE_LEVEL = 1

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- Vrai si le contrat actif demande ou offre cette construction (elle a donc un bouton).
-- Les constructions optionnelles (fenêtres, porte, toiture, éclairage...) ne sont demandées
-- par aucun contrat : elles ne sont jamais proposées pendant le chantier.
function ConstructionRules.isOfferedByContract(contract: Contract?, id: string): boolean
	if contract == nil then
		return false
	end
	if contract.unlocksConstruction == id then
		return true
	end
	for _, requirement in contract.requires do
		if requirement.kind == "construction" and requirement.id == id then
			return true
		end
	end
	return false
end

-- Identifiants des constructions demandées ou offertes par un contrat, dans l'ordre du contrat,
-- sans doublon (ex. first_stone -> { "foundation" }, kitchen -> { "oven", "counter" }).
function ConstructionRules.getOfferedIds(contract: Contract?): { string }
	local ids: { string } = {}
	if contract == nil then
		return ids
	end
	local seen: { [string]: boolean } = {}
	for _, requirement in contract.requires do
		if requirement.kind == "construction" and seen[requirement.id] ~= true then
			seen[requirement.id] = true
			table.insert(ids, requirement.id)
		end
	end
	local unlocked = contract.unlocksConstruction
	if unlocked ~= nil and seen[unlocked] ~= true then
		seen[unlocked] = true
		table.insert(ids, unlocked)
	end
	return ids
end

-- Vrai si la construction est offerte gratuitement pendant le contrat actif
-- (prix 0 € : seule la fondation du contrat first_stone est concernée aujourd'hui).
function ConstructionRules.isFree(contract: Contract?, id: string): boolean
	return contract ~= nil and contract.unlocksConstruction == id
end

-- Prix serveur d'une construction : 0 € si elle est offerte pendant le contrat actif,
-- sinon le prix du catalogue. nil si l'identifiant est inconnu.
function ConstructionRules.getPrice(catalog: Catalog, id: string, isFree: boolean): number?
	local def = catalog.ById[id]
	if def == nil then
		return nil
	end
	if isFree then
		return 0
	end
	return def.price
end

-- Motif de refus d'une interaction, ou nil si elle est acceptée.
-- Ordre : propriétaire, parcelle de chantier, ancien joueur, distance, anti-spam.
function ConstructionRules.checkInteraction(guard: InteractionGuard): string?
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

-- Motif de refus d'un achat de construction, ou nil si l'achat est accepté.
-- Un achat n'est accepté que si la construction est demandée ou offerte par le contrat actif :
-- une construction optionnelle n'est jamais proposée pendant le chantier et ne peut donc pas
-- vider l'argent nécessaire aux contrats obligatoires.
function ConstructionRules.checkConstruction(
	catalog: Catalog,
	id: string,
	owned: Owned,
	money: number,
	contract: Contract?
): string?
	local def = catalog.ById[id]
	if def == nil then
		return "unknown"
	end
	if owned[id] == true then
		return "owned"
	end
	if not ConstructionRules.isOfferedByContract(contract, id) then
		return "not_offered"
	end
	if not catalog.prerequisitesMet(id, owned) then
		return "prerequisites"
	end
	local price = ConstructionRules.getPrice(catalog, id, ConstructionRules.isFree(contract, id))
	if price == nil or not isFiniteNumber(price) or price < 0 then
		return "price"
	end
	if not isFiniteNumber(money) or money < price then
		return "money"
	end
	return nil
end

-- Motif de refus d'un recrutement d'employé offert, ou nil s'il est accepté.
-- Seul le Chef niveau 1 est offert, uniquement pendant le contrat actif qui le débloque
-- (open_service) et une seule fois : impossible d'obtenir un employé gratuit à un autre moment.
function ConstructionRules.checkFreeEmployee(contract: Contract?, employeeId: string, employees: Employees): string?
	if employeeId ~= ConstructionRules.FREE_EMPLOYEE_ID then
		return "unknown"
	end
	if contract == nil or contract.unlocksEmployee ~= ConstructionRules.FREE_EMPLOYEE_ID then
		return "not_offered"
	end
	local level = employees.chef
	if isFiniteNumber(level) and level >= ConstructionRules.FREE_EMPLOYEE_LEVEL then
		return "already_hired"
	end
	return nil
end

-- Constructions possédées mais absentes de la parcelle, dans l'ordre de construction
-- (reconstruction idempotente à la reconnexion : un élément déjà présent n'est jamais recréé).
function ConstructionRules.getMissingConstructions(owned: Owned, present: Present): { string }
	local missing: { string } = {}
	for _, id in ConstructionRules.PROGRESSION_IDS do
		if owned[id] == true and present[id] ~= true then
			table.insert(missing, id)
		end
	end
	return missing
end

return ConstructionRules

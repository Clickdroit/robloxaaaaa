--!strict
--[[
	StartupRules (module serveur, pur Luau : aucune API Roblox)
	Règles des contrats de lancement (refonte tycoon) :
	- conditions `requires` d'un contrat (construction possédée, employé, recette) ;
	- repères physiques des contrats « spots » (gravats, piquets), dans n'importe quel ordre ;
	- validation des contrats dans l'ordre de la liste, sans trou ni double récompense ;
	- élément offert gratuitement pendant le contrat actif (fondation du contrat first_stone,
	  Chef niveau 1 du contrat open_service).

	Le module n'a aucun require : la liste ordonnée des contrats (Config.Startup.LIST) est
	passée en argument, ce qui le rend testable hors Studio avec Lune. Les fonctions qui
	valident un contrat modifient `state` et renvoient la récompense due : c'est l'appelant
	(StartupService) qui verse l'argent, une seule fois, sans céder le pas entre les deux.
]]

export type Requirement = {
	kind: "construction" | "recipe" | "employee",
	id: string,
	level: number?, -- niveau minimal pour un employé
}

export type Contract = {
	id: string,
	title: string,
	description: string,
	kind: "spots" | "build" | "hire",
	spotsKind: string?, -- "rubble" ou "stake" (kind = "spots")
	spotsCount: number?, -- nombre de repères à toucher (kind = "spots")
	requires: { Requirement },
	reward: number,
	unlocksConstruction: string?,
	unlocksEmployee: string?,
}

export type StartupState = {
	completed: { [string]: boolean },
	legacy: boolean,
	spots: { [string]: { [number]: boolean } },
	slots: boolean?, -- true = sauvegarde du démarrage par emplacements (refonte holographique)
}

export type Owned = { [string]: boolean }
export type Employees = { [string]: number }
export type Recipes = { [string]: boolean }

-- Avancement d'un joueur dans les contrats (calculé, jamais sauvegardé tel quel).
export type Progress = {
	active: Contract?, -- contrat en cours (nil si terminé ou ancien joueur)
	step: number, -- nombre de contrats validés au début de la liste (0 à total)
	total: number,
	done: number, -- repères touchés du contrat actif (contrats "spots"), sinon 0
	required: number, -- repères à toucher du contrat actif (contrats "spots"), sinon 0
	completed: boolean,
}

local StartupRules = {}

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function isSpotIndex(value: any, spotsCount: number): boolean
	return isFiniteNumber(value) and value == math.floor(value) and value >= 1 and value <= spotsCount
end

-- Contrat en cours : premier contrat non validé, dans l'ordre de la liste.
-- Un ancien joueur migré (legacy) n'a plus de contrat en cours.
function StartupRules.getActive(contracts: { Contract }, state: StartupState): Contract?
	if state.legacy == true then
		return nil
	end
	for _, contract in contracts do
		if state.completed[contract.id] ~= true then
			return contract
		end
	end
	return nil
end

-- Vrai si ce repère du contrat a déjà été touché.
function StartupRules.isTouched(state: StartupState, contractId: string, spotIndex: number): boolean
	local touched = state.spots[contractId]
	return touched ~= nil and touched[spotIndex] == true
end

-- Nombre de repères déjà touchés pour un contrat.
function StartupRules.countTouched(state: StartupState, contractId: string): number
	local touched = state.spots[contractId]
	if touched == nil then
		return 0
	end
	local count = 0
	for _, value in touched do
		if value == true then
			count += 1
		end
	end
	return count
end

-- Vrai si toutes les conditions `requires` du contrat sont remplies.
-- recipes n'est utile que pour une condition de type "recipe" (nil = aucune recette débloquée).
function StartupRules.requirementsMet(
	contract: Contract,
	owned: Owned,
	employees: Employees,
	recipes: Recipes?
): boolean
	for _, requirement in contract.requires do
		local kind = requirement.kind
		if kind == "construction" then
			if owned[requirement.id] ~= true then
				return false
			end
		elseif kind == "employee" then
			local level = employees[requirement.id]
			local needed = requirement.level or 1
			if not isFiniteNumber(level) or level < needed then
				return false
			end
		elseif kind == "recipe" then
			if recipes == nil or recipes[requirement.id] ~= true then
				return false
			end
		else
			return false
		end
	end
	return true
end

-- Construction offerte gratuitement PENDANT le contrat actif (nil si aucune ou déjà possédée).
-- Aujourd'hui : la fondation, uniquement tant que first_stone est le contrat actif.
function StartupRules.getFreeConstruction(contract: Contract?, owned: Owned): string?
	if contract == nil then
		return nil
	end
	local id = contract.unlocksConstruction
	if id ~= nil and owned[id] ~= true then
		return id
	end
	return nil
end

-- Employé offert gratuitement PENDANT le contrat actif (nil si aucun ou déjà recruté).
-- Aujourd'hui : le Chef niveau 1, uniquement tant que open_service est le contrat actif.
-- employees nil (appelant sans niveaux) : aucun employé offert.
function StartupRules.getFreeEmployee(contract: Contract?, employees: Employees?): string?
	if contract == nil or employees == nil then
		return nil
	end
	local id = contract.unlocksEmployee
	if id == nil or id ~= "chef" then
		return nil
	end
	local level = employees[id]
	if not isFiniteNumber(level) or level < 1 then
		return id
	end
	return nil
end

-- Le joueur touche un repère (gravats ou piquet) du contrat `contractId`.
-- Renvoie (résultat, récompense due) avec résultat = "ignored", "progressed" ou "completed".
-- Seul le contrat actif accepte des repères, chaque index une seule fois, dans n'importe
-- quel ordre. Le dernier repère valide le contrat (completed = true) et vide ses repères.
function StartupRules.touchSpot(
	state: StartupState,
	contracts: { Contract },
	contractId: string,
	spotIndex: number
): (string, number)
	if state.legacy == true then
		return "ignored", 0
	end
	local active = StartupRules.getActive(contracts, state)
	if active == nil or active.id ~= contractId or active.kind ~= "spots" then
		return "ignored", 0
	end
	local spotsCount = active.spotsCount
	if spotsCount == nil or not isSpotIndex(spotIndex, spotsCount) then
		return "ignored", 0
	end
	local touched = state.spots[contractId]
	if touched == nil then
		touched = {}
		state.spots[contractId] = touched
	end
	if touched[spotIndex] == true then
		return "ignored", 0
	end
	touched[spotIndex] = true
	if StartupRules.countTouched(state, contractId) >= spotsCount then
		state.completed[contractId] = true
		state.spots[contractId] = nil
		return "completed", active.reward
	end
	return "progressed", 0
end

-- Valide tous les contrats de tête qui peuvent l'être, dans l'ordre :
-- - un contrat "spots" dont tous les repères sont touchés (réparation d'un état interrompu) ;
-- - un contrat "build" ou "hire" dont les conditions `requires` sont remplies.
-- Un ancien joueur (legacy) est marqué entièrement validé sans aucune récompense.
-- Renvoie (contrats validés, total des récompenses dues). Chaque appel ne récompense
-- un contrat qu'une seule fois : un second appel sans nouvel état renvoie ({} , 0).
function StartupRules.reconcile(
	state: StartupState,
	contracts: { Contract },
	owned: Owned,
	employees: Employees,
	recipes: Recipes?
): ({ Contract }, number)
	local advanced: { Contract } = {}
	local totalReward = 0
	if state.legacy == true then
		for _, contract in contracts do
			state.completed[contract.id] = true
			state.spots[contract.id] = nil
		end
		return advanced, 0
	end

	while true do
		local active = StartupRules.getActive(contracts, state)
		if active == nil then
			break
		end
		local canComplete = false
		if active.kind == "spots" then
			local spotsCount = active.spotsCount or 0
			canComplete = spotsCount > 0 and StartupRules.countTouched(state, active.id) >= spotsCount
		elseif active.kind == "build" or active.kind == "hire" then
			canComplete = StartupRules.requirementsMet(active, owned, employees, recipes)
		end
		if not canComplete then
			break
		end
		state.completed[active.id] = true
		state.spots[active.id] = nil
		table.insert(advanced, active)
		totalReward += active.reward
	end
	return advanced, totalReward
end

-- Avancement complet d'un joueur dans les contrats (pour l'affichage et les attributs).
function StartupRules.getProgress(contracts: { Contract }, state: StartupState): Progress
	local step = 0
	if state.legacy == true then
		step = #contracts
	else
		for _, contract in contracts do
			if state.completed[contract.id] ~= true then
				break
			end
			step += 1
		end
	end
	local active = StartupRules.getActive(contracts, state)
	local required = 0
	local done = 0
	if active ~= nil and active.kind == "spots" then
		required = active.spotsCount or 0
		done = math.min(StartupRules.countTouched(state, active.id), required)
	end
	return {
		active = active,
		step = step,
		total = #contracts,
		done = done,
		required = required,
		completed = active == nil,
	}
end

-- Ligne courte du contrat en cours pour le HUD et le guide (guideLabel).
function StartupRules.formatGuide(progress: Progress, owned: Owned, employees: Employees?): string
	local active = progress.active
	if active == nil then
		return "Chantier terminé !"
	end
	if active.kind == "spots" then
		return string.format("Chantier : %s (%d/%d)", active.title, progress.done, progress.required)
	end
	if StartupRules.getFreeConstruction(active, owned) == "foundation" then
		return string.format("Chantier : %s — fondation offerte", active.title)
	end
	if StartupRules.getFreeEmployee(active, employees) == "chef" then
		return string.format("Chantier : %s — Chef offert", active.title)
	end
	return string.format("Chantier : %s — %s", active.title, active.description)
end

-- Copie propre d'un état de contrats (identifiants connus seulement) :
-- - un ancien joueur (legacy) a tous ses contrats validés et aucun repère en cours ;
-- - les repères ne sont gardés que pour un contrat "spots" non validé, index valides à true.
function StartupRules.copyState(source: StartupState, contracts: { Contract }): StartupState
	local completed: { [string]: boolean } = {}
	for _, contract in contracts do
		completed[contract.id] = source.completed[contract.id] == true
	end
	local legacy = source.legacy == true
	local spots: { [string]: { [number]: boolean } } = {}
	if legacy then
		for _, contract in contracts do
			completed[contract.id] = true
		end
		return { completed = completed, legacy = true, spots = spots, slots = false }
	end
	if type(source.spots) == "table" then
		for _, contract in contracts do
			local spotsCount = contract.spotsCount
			if contract.kind == "spots" and spotsCount ~= nil and completed[contract.id] ~= true then
				local raw = source.spots[contract.id]
				if type(raw) == "table" then
					local touched: { [number]: boolean } = {}
					for index, value in raw do
						if isSpotIndex(index, spotsCount) and value == true then
							touched[index] = true
						end
					end
					if next(touched) ~= nil then
						spots[contract.id] = touched
					end
				end
			end
		end
	end
	-- Une fiche non legacy est toujours une sauvegarde du démarrage par emplacements : le
	-- marqueur évite qu'un joueur ayant déjà acheté des emplacements soit pris pour un ancien
	-- joueur lors du chargement suivant (SaveSchema.isOldV7Save).
	return { completed = completed, legacy = legacy, spots = spots, slots = not legacy }
end

-- Vrai si le contrat actif n'a aucune interaction disponible (repère, construction offerte
-- ou à acheter, employé offert). Faux pour les six contrats actuels : chaque étape a un bouton.
function StartupRules.isWaiting(progress: Progress, owned: Owned, employees: Employees?): boolean
	local active = progress.active
	if active == nil or active.kind == "spots" then
		return false
	end
	if StartupRules.getFreeConstruction(active, owned) ~= nil then
		return false
	end
	for _, requirement in active.requires do
		if requirement.kind == "construction" then
			if owned[requirement.id] ~= true then
				return false -- bouton d'achat présent sur la parcelle
			end
		elseif requirement.kind == "employee" then
			local level = if employees then employees[requirement.id] else 0
			local needed = requirement.level or 1
			if (not isFiniteNumber(level) or level < needed) and active.unlocksEmployee == requirement.id then
				return false -- poste de recrutement offert
			end
		end
	end
	return true
end

return StartupRules

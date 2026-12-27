--!strict
--[[
	ConstructionService (module serveur)
	Boutons physiques de construction du chantier (refonte tycoon) : murs, four, comptoir,
	présentoir et poste de recrutement du Chef. Chaque bouton est une ProximityPrompt posée
	par StartupSite et branchée par StartupService ; le client n'envoie aucune donnée.

	Chaque interaction est validée côté serveur, dans cet ordre :
	- gardes : propriétaire de la parcelle, parcelle « startup », joueur non legacy, distance
	  serveur (CONSTRUCTION_INTERACT_DISTANCE) et anti-spam (CONSTRUCTION_ACTION_COOLDOWN) ;
	- règles pures ConstructionRules : construction du catalogue, non déjà possédée, demandée
	  ou offerte par le contrat actif, prérequis remplis, prix serveur (0 € si offerte) et
	  argent suffisant ; pour le Chef : niveau 1 offert uniquement pendant open_service ;
	- construction réelle (ConstructionBuilder) ou PNJ du Chef (EmployeeService) d'abord :
	  en cas d'échec, ni argent ni possession ne changent.

	L'état (construction, argent, employé, contrats) est modifié dans un même bloc synchrone,
	sans céder le pas : impossible de débiter deux fois ou de verser deux récompenses. HUD et
	panneau du chantier sont rafraîchis, le joueur est prévenu, puis l'achat est sauvegardé
	immédiatement. À la reconnexion, les éléments possédés absents de la parcelle sont
	reconstruits sans jamais recréer un élément déjà présent (ensureOwned).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

local Config = require(Shared:WaitForChild("Config"))
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local EconomyService = require(script.Parent:WaitForChild("EconomyService"))
local SaveService = require(script.Parent:WaitForChild("SaveService"))
local ConstructionBuilder = require(script.Parent:WaitForChild("ConstructionBuilder"))
local EmployeeService = require(script.Parent:WaitForChild("EmployeeService"))
local StartupRules = require(script.Parent:WaitForChild("StartupRules"))
local ConstructionRules = require(script.Parent:WaitForChild("ConstructionRules"))

-- Bannière/son éphémères (payload < 450 octets) : l'état réel (argent, construction, contrat)
-- vient du serveur.
local RetentionNotice = Remotes:WaitForChild("RetentionNotice") :: UnreliableRemoteEvent

local ConstructionService = {}

-- Nom du modèle construit pour chaque construction du chantier (dossier à la racine de la parcelle).
-- StartupSite recrée son dossier « StartupSite » à chaque rendu : les constructions restent à part.
local MODEL_NAMES: { [string]: string } = {
	foundation = "Foundation",
	walls = "Walls",
	oven = "Oven",
	counter = "Counter",
	display = "Display",
}

-- Rappels fournis par TycoonServer pour éviter les dépendances circulaires :
-- refreshSite = StartupService.refreshSite (panneau du chantier et boutons).
export type Hooks = {
	refreshSite: (data: GameState.PlotData) -> (),
}

local hooks: Hooks = {
	refreshSite = function(_data: GameState.PlotData) end,
}
local started = false

-- Enregistre les rappels du bootstrap (appelé une fois par TycoonServer).
function ConstructionService.init(newHooks: Hooks)
	if started then
		return
	end
	started = true
	hooks = newHooks
end

-- Niveaux des employés sous forme de table simple (clé -> niveau) pour StartupRules.
local function employeeLevels(player: Player): StartupRules.Employees
	local employees = GameState.getEmployees(player)
	return { chef = employees.chef, serveur = employees.serveur }
end

local function notifyPurchase(player: Player, def: ConstructionRules.ConstructionDef, price: number)
	local message = if price > 0
		then string.format("Construit · −%d €", price)
		else "Construit · offert par le contrat"
	RetentionNotice:FireClient(player, "build", def.name, message)
end

local function notifyHire(player: Player, name: string)
	RetentionNotice:FireClient(player, "build", name .. " recruté", "Niveau 1 · offert par le contrat")
end

local function notifyContract(player: Player, contract: StartupRules.Contract, reward: number)
	local message = if reward > 0 then string.format("+%d €", reward) else "Contrat validé"
	RetentionNotice:FireClient(player, "contract", "Contrat terminé : " .. contract.title, message)
end

-- Valide les contrats de tête satisfaits et verse leur récompense une seule fois.
-- Appelé dans le même bloc synchrone que l'achat ou le recrutement (aucun doublon possible).
local function applyContracts(player: Player, state: StartupRules.StartupState, owned: StartupRules.Owned): { any }
	local advanced, reward =
		StartupRules.reconcile(state, Config.Startup.LIST, owned, employeeLevels(player), GameState.getRecipes(player))
	if reward > 0 then
		GameState.addMoney(player, reward)
	end
	return advanced
end

-- Sauvegarde immédiate d'un achat (jamais pour un joueur non sauvegardable).
local function saveNow(player: Player, context: string)
	if GameState.saveEnabledByPlayer[player] ~= true then
		return
	end
	if not SaveService.savePlayerNow(player) then
		warn(string.format("%s de %s non sauvegardé tout de suite", context, player.Name))
	end
end

-- Gardes serveur communes : propriétaire, parcelle de chantier, joueur non legacy, distance
-- raisonnable du bouton (position serveur du personnage) et anti-spam.
local function interactionAllowed(data: GameState.PlotData, anchor: BasePart, who: Player, now: number): boolean
	local state = GameState.getStartup(who)
	return ConstructionRules.checkInteraction({
		ownerMatches = GameState.plotsByPlayer[who] == data,
		plotKind = data.plotKind,
		nearEnough = GameState.isPlayerNear(who, anchor.Position, ServerConfig.CONSTRUCTION_INTERACT_DISTANCE),
		cooldownReady = now - data.lastConstructionAction >= ServerConfig.CONSTRUCTION_ACTION_COOLDOWN,
		legacy = state.legacy == true,
	}) == nil
end

-- Construit l'élément s'il est absent de la parcelle (idempotent : un élément déjà présent
-- n'est jamais recréé, donc aucun doublon après une reconnexion ou un double appel).
-- Ne modifie ni l'argent ni la possession : l'appelant décide.
function ConstructionService.ensureBuilt(data: GameState.PlotData, id: string): boolean
	local name = MODEL_NAMES[id]
	if name == nil then
		warn(string.format("Construction %s sans nom de modèle", id))
		return false
	end
	if data.model:FindFirstChild(name) ~= nil then
		return true
	end
	local context: ConstructionBuilder.BuildContext = {
		plot = data.model,
		center = data.center,
		plotName = data.model.Name,
		ownerName = data.owner.DisplayName,
	}
	local ok, built, reason = pcall(ConstructionBuilder.build, id, context)
	if not ok then
		warn(string.format("Construction %s impossible pour %s : %s", id, data.owner.Name, tostring(built)))
		return false
	end
	if built == nil or built.instance == nil then
		warn(string.format("Constructeur de %s indisponible pour %s : %s", id, data.owner.Name, tostring(reason)))
		return false
	end
	if built.instance.Parent ~= data.model then
		built.instance.Parent = data.model
	end
	return true
end

-- Reconstruit tous les éléments possédés mais absents de la parcelle (reconnexion, réparation),
-- dans l'ordre de construction, sans jamais recréer un élément déjà présent. Les constructions
-- déjà possédées ne sont jamais écrasées ni supprimées.
function ConstructionService.ensureOwned(data: GameState.PlotData)
	local owned = GameState.getConstructions(data.owner)
	local present: { [string]: boolean } = {}
	for _, id in ConstructionRules.PROGRESSION_IDS do
		if data.model:FindFirstChild(MODEL_NAMES[id]) ~= nil then
			present[id] = true
		end
	end
	for _, id in ConstructionRules.getMissingConstructions(owned, present) do
		ConstructionService.ensureBuilt(data, id)
	end
end

-- Bouton « Construire » d'une construction (fondation offerte, murs, four, comptoir, présentoir).
-- L'identifiant vient de la fermeture serveur de StartupSite, jamais du client.
function ConstructionService.onConstructionTriggered(
	data: GameState.PlotData,
	constructionId: string,
	anchor: BasePart,
	who: Player
)
	-- 1. Gardes d'interaction : propriétaire, parcelle startup, non legacy, distance, anti-spam.
	local now = os.clock()
	if not interactionAllowed(data, anchor, who, now) then
		return
	end

	-- 2. Règles pures : catalogue, achat unique, contrat actif, prérequis, prix serveur, argent.
	local money = GameState.moneyByPlayer[who]
	if money == nil then
		return
	end
	local state = GameState.getStartup(who)
	local owned = GameState.getConstructions(who)
	local active = StartupRules.getActive(Config.Startup.LIST, state)
	if ConstructionRules.checkConstruction(Config.Constructions, constructionId, owned, money.Value, active) ~= nil then
		return
	end
	local price = ConstructionRules.getPrice(
		Config.Constructions,
		constructionId,
		ConstructionRules.isFree(active, constructionId)
	) or 0

	-- 3. Construction réelle d'abord : en cas d'échec, ni argent ni possession ne changent.
	if not ConstructionService.ensureBuilt(data, constructionId) then
		return
	end
	data.lastConstructionAction = now

	-- 4. Débit, possession, contrats et récompense dans le même bloc synchrone (aucun doublon).
	if price > 0 then
		money.Value = math.max(0, money.Value - price)
	end
	owned[constructionId] = true
	local advanced = applyContracts(who, state, owned)

	-- 5. HUD, panneau du chantier, notifications puis sauvegarde immédiate de l'achat.
	EconomyService.refreshPlayer(who)
	hooks.refreshSite(data)
	local def = Config.Constructions.ById[constructionId]
	if def ~= nil then
		notifyPurchase(who, def, price)
	end
	for _, contract in advanced do
		notifyContract(who, contract, contract.reward)
	end
	saveNow(who, "Achat " .. constructionId)
end

-- Poste « Recruter » du Chef : niveau 1 offert pendant open_service uniquement, une seule fois.
-- L'identifiant vient de la fermeture serveur de StartupSite, jamais du client.
function ConstructionService.onEmployeeTriggered(
	data: GameState.PlotData,
	employeeId: string,
	anchor: BasePart,
	who: Player
)
	-- 1. Gardes d'interaction : propriétaire, parcelle startup, non legacy, distance, anti-spam.
	local now = os.clock()
	if not interactionAllowed(data, anchor, who, now) then
		return
	end

	-- 2. Règles pures : seul le Chef niveau 1, uniquement pendant le contrat actif open_service.
	if GameState.moneyByPlayer[who] == nil then
		return
	end
	local state = GameState.getStartup(who)
	local employees = GameState.getEmployees(who)
	local active = StartupRules.getActive(Config.Startup.LIST, state)
	local levels: StartupRules.Employees = { chef = employees.chef, serveur = employees.serveur }
	if ConstructionRules.checkFreeEmployee(active, employeeId, levels) ~= nil then
		return
	end

	-- 3. Employé PNJ d'abord : s'il ne peut pas être posé, rien n'est validé.
	EmployeeService.setEmployeeLevel(data.employeeSession, employeeId, ConstructionRules.FREE_EMPLOYEE_LEVEL)
	if employeeId == "chef" and data.employeeSession.chef == nil then
		warn(string.format("Chef impossible à recruter pour %s", who.Name))
		return
	end
	data.lastConstructionAction = now

	-- 4. Niveau enregistré puis contrats validés (open_service : +20 €), sans céder le pas.
	GameState.setEmployeeLevel(employees, employeeId, ConstructionRules.FREE_EMPLOYEE_LEVEL)
	local owned = GameState.getConstructions(who)
	local advanced = applyContracts(who, state, owned)

	-- 5. HUD, panneau du chantier, notifications puis sauvegarde immédiate.
	EconomyService.refreshPlayer(who)
	hooks.refreshSite(data)
	local def = Config.getEmployee(employeeId)
	notifyHire(who, if def then def.name else "Chef")
	for _, contract in advanced do
		notifyContract(who, contract, contract.reward)
	end
	saveNow(who, "Recrutement du Chef")
end

return ConstructionService

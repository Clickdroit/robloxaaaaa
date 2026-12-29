--!strict
--[[
	GameState (module serveur)
	Magasin unique de l'état du tycoon côté serveur :
	- données de chaque joueur (argent, améliorations, employés, recettes, prestige, droit de sauvegarde) ;
	- parcelles actives, emplacements pris et file d'attente ;
	- types partagés par les services (PlotData, Prestige, ...) et accesseurs purs.

	Ce module ne branche aucun remote et ne crée aucune connexion : il ne fait que lire ou
	modifier les tables. Les autres services (EconomyService, PlotService, OvenService, ...)
	sont seuls à décider des règles du jeu.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local PlotBuilder = require(script.Parent:WaitForChild("PlotBuilder"))
local PlayerStore = require(script.Parent:WaitForChild("PlayerStore"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local EmployeeService = require(script.Parent:WaitForChild("EmployeeService"))
local StartupRules = require(script.Parent:WaitForChild("StartupRules"))

------------------------------------------------------------------------------
-- Types partagés
------------------------------------------------------------------------------

export type Upgrades = {
	oven: number,
	counter: number,
	display: number,
	ovenSpeed: number,
	terrace: number,
	tips: number,
}

export type Employees = {
	chef: number, -- 0 = pas recruté, 1..max = niveau
	serveur: number,
}

-- Prestige / Rebirth : conservé à chaque nouvelle franchise.
export type Prestige = {
	rebirths: number, -- nombre de Rebirths (0 à Config.Prestige.MAX_REBIRTHS)
	stars: number, -- Jetons Étoile disponibles
	perks: { [string]: number }, -- niveau de chaque perk permanent
}

-- Constructions possédées par le joueur (identifiant du catalogue -> true/false).
export type Constructions = { [string]: boolean }

-- Zones ouvertes de la parcelle (identifiant de zone -> true/false).
export type Zones = { [string]: boolean }

-- Contrats de lancement : contrats validés et marqueur ancien joueur.
export type StartupState = Config.StartupState

-- Pizza cuite posée sur le présentoir, en attente d'être récupérée par le propriétaire.
export type ReadyPizza = {
	ticketId: number, -- numéro du client à servir
	order: Config.Order, -- commande correspondante
	readyAt: number, -- os.clock() de sortie du four (bonus « Pizza chaude »)
}

-- Cuisson en cours dans le four d'une parcelle.
export type CookingJob = {
	ticketId: number,
	order: Config.Order,
	remainingTenths: number, -- temps restant (dixièmes de seconde)
}

-- Paiement retenu côté serveur entre le service et la fin du repas.
export type PendingPayment = {
	player: Player,
	amount: number, -- prix + pourboire
	price: number, -- prix de la commande (pour les effets côté client)
	tip: number, -- pourboire (pour les effets côté client)
	vip: boolean, -- client VIP (effets dorés côté client)
	badge: string, -- libellé du bonus (« Service éclair », « Pizza chaude », « Critique »…)
	fast: boolean, -- service éclair réussi (quête « fast »)
	duringEvent: boolean, -- client servi pendant un événement (quête « rush »)
}

-- Table salie par un client (assiettes à débarrasser) : baisse la propreté tant qu'elle reste là.
export type DirtyTable = {
	model: Model,
	connection: RBXScriptConnection,
	cleanAt: number,
}

-- Type de parcelle : "legacy" = ancien restaurant complet (anciens joueurs, parcelle v1) ;
-- "startup" = terrain vide du chantier de lancement (nouveaux joueurs, refonte).
export type PlotKind = "legacy" | "startup"

-- Repères du chantier d'une parcelle "startup" (connexions et panneau du contrat en cours).
export type StartupSiteRig = {
	boardLabel: TextLabel?,
	connections: { RBXScriptConnection },
}

export type PlotData = {
	owner: Player,
	slot: number, -- numéro d'emplacement de la parcelle (1 à MAX_PLOTS)
	center: Vector3, -- centre de la parcelle (pour le décor et les attributs)
	model: Model, -- la parcelle elle-même
	plotKind: PlotKind, -- "legacy" (restaurant complet) ou "startup" (chantier)
	restaurantOpen: boolean, -- restaurant en service (true sur legacy, à l'ouverture d'un chantier terminé)
	signLabel: TextLabel?, -- enseigne au-dessus du four (parcelle legacy uniquement)
	cookPrompt: ProximityPrompt?, -- invitation « Cuisiner » du four (parcelle legacy uniquement)
	takePrompt: ProximityPrompt?, -- invitation « Récupérer » du présentoir (parcelle legacy uniquement)
	cookAnchor: BasePart?, -- partie du four où se tient le joueur pour cuisiner (parcelle legacy)
	takeAnchor: BasePart?, -- partie du présentoir où se tient le joueur pour récupérer (parcelle legacy)
	statusLabel: TextLabel?, -- bandeau d'état au-dessus de la bouche du four (parcelle legacy)
	pizzas: { Model }, -- les pizzas du présentoir (vide sur un chantier)
	startupSite: StartupSiteRig?, -- panneau et connexions des contrats (parcelle startup uniquement)
	lastStartupAction: number, -- dernière interaction de chantier acceptée (anti-spam)
	lastConstructionAction: number, -- dernière interaction de bouton de construction acceptée (anti-spam)
	readyPizzas: { ReadyPizza }, -- pizzas cuites prêtes à récupérer (dans l'ordre)
	takenTickets: { [number]: boolean }, -- clients dont la pizza est déjà prise en charge (joueur ou Serveur)
	waiterTickets: { [number]: boolean }, -- clients dont la pizza est portée par le Serveur PNJ
	cooking: CookingJob?, -- cuisson en cours (nil si le four est libre)
	payments: { [number]: PendingPayment }, -- paiements en attente (par numéro de client)
	session: CustomerService.Session, -- clients PNJ de la parcelle
	employeeSession: EmployeeService.Session, -- employés PNJ de la parcelle (Chef, Serveur)
	lastCookAction: number, -- dernière demande de cuisson (anti-spam)
	lastTakeAction: number, -- dernière récupération (anti-spam)
	lastServeAction: number, -- dernier service (anti-spam)
	lastCleanAction: number, -- dernier débarrassage de table (anti-spam)
	dirtyTables: { [string]: DirtyTable }, -- tables avec des assiettes sales (nom de la table -> décor)
	recentOutcomes: { number }, -- derniers services (1 = patience pleine, 0 = client parti sans payer)
	shiftStartedAt: number, -- os.clock() de l'ouverture de la pizzeria (rush d'ouverture)
	ambianceScore: number, -- score d'ambiance courant (0..1)
	ambianceStars: number, -- note d'ambiance courante (1..5)
	ambianceSignature: string, -- pour ne pousser les attributs que quand l'ambiance change
}

------------------------------------------------------------------------------
-- État du serveur
------------------------------------------------------------------------------

local GameState = {}

-- Pour chaque joueur qui a une parcelle : ses données.
GameState.plotsByPlayer = {} :: { [Player]: PlotData }

-- Pour chaque joueur : sa valeur "Argent" (créée à son arrivée).
GameState.moneyByPlayer = {} :: { [Player]: IntValue }

-- Pour chaque joueur : tous ses niveaux d'amélioration (même s'il attend une parcelle).
GameState.upgradesByPlayer = {} :: { [Player]: Upgrades }

-- Pour chaque joueur : les niveaux de ses employés (même s'il attend une parcelle).
GameState.employeesByPlayer = {} :: { [Player]: Employees }

-- Pour chaque joueur : les recettes débloquées (identifiant -> true/false).
GameState.recipesByPlayer = {} :: { [Player]: { [string]: boolean } }

-- Pour chaque joueur : son prestige (Rebirths, Jetons Étoile, perks permanents).
GameState.prestigeByPlayer = {} :: { [Player]: Prestige }

-- Pour chaque joueur : les constructions possédées (identifiant du catalogue -> true/false).
GameState.constructionsByPlayer = {} :: { [Player]: Constructions }

-- Pour chaque joueur : les zones ouvertes de sa parcelle.
GameState.zonesByPlayer = {} :: { [Player]: Zones }

-- Pour chaque joueur : l'état des contrats de lancement.
GameState.startupByPlayer = {} :: { [Player]: StartupState }

-- Pour chaque joueur : true si sa fiche a bien été chargée (on peut alors sauvegarder).
GameState.saveEnabledByPlayer = {} :: { [Player]: boolean }

-- Emplacements déjà pris (true = pris).
GameState.usedSlots = {} :: { [number]: boolean }

-- Joueurs sans parcelle, dans l'ordre d'arrivée (file d'attente).
GameState.waitingPlayers = {} :: { Player }

------------------------------------------------------------------------------
-- Accesseurs et petites fonctions utiles
------------------------------------------------------------------------------

-- Renvoie les niveaux d'amélioration du joueur (niveau 1 partout par défaut).
function GameState.getUpgrades(player: Player): Upgrades
	local upgrades = GameState.upgradesByPlayer[player]
	if not upgrades then
		upgrades = { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 }
		GameState.upgradesByPlayer[player] = upgrades
	end
	return upgrades
end

-- Renvoie les niveaux d'employés du joueur (0 partout par défaut : aucun employé).
function GameState.getEmployees(player: Player): Employees
	local employees = GameState.employeesByPlayer[player]
	if not employees then
		employees = { chef = 0, serveur = 0 }
		GameState.employeesByPlayer[player] = employees
	end
	return employees
end

-- Renvoie le prestige du joueur (aucun Rebirth, aucun Jeton Étoile, aucun perk par défaut).
function GameState.getPrestige(player: Player): Prestige
	local prestige = GameState.prestigeByPlayer[player]
	if not prestige then
		prestige = { rebirths = 0, stars = 0, perks = {} }
		GameState.prestigeByPlayer[player] = prestige
	end
	return prestige
end

-- Copie propre du prestige pour la sauvegarde (identifiants de perks connus seulement).
function GameState.copyPrestige(prestige: Prestige): PlayerStore.PrestigeData
	local perks: { [string]: number } = {}
	for _, perkId in Config.PRESTIGE_PERK_IDS do
		local level = Config.getPrestigePerkLevel(prestige.perks, perkId)
		if level > 0 then
			perks[perkId] = level
		end
	end
	return { rebirths = prestige.rebirths, stars = prestige.stars, perks = perks }
end

-- Niveaux passés à PlotBuilder : améliorations visibles + infos de prestige (enseigne).
function GameState.makePlotUpgrades(player: Player): PlotBuilder.Upgrades
	local upgrades = GameState.getUpgrades(player)
	local prestige = GameState.getPrestige(player)
	return {
		oven = upgrades.oven,
		counter = upgrades.counter,
		display = upgrades.display,
		terrace = upgrades.terrace,
		rebirths = prestige.rebirths,
		signSkin = Config.getPrestigeSignSkin(prestige.perks),
	}
end

-- Recettes débloquées par défaut : celles dont le prix de déblocage est 0 (Margherita).
function GameState.makeDefaultRecipes(): { [string]: boolean }
	local recipes: { [string]: boolean } = {}
	for _, recipeId in Config.RECIPE_IDS do
		local recipe = Config.Recipes[recipeId]
		recipes[recipeId] = recipe.unlockCost <= 0
	end
	return recipes
end

-- Copie propre d'une table de recettes débloquées (identifiants connus seulement).
function GameState.copyRecipes(source: { [string]: boolean }): { [string]: boolean }
	local copy: { [string]: boolean } = {}
	for _, recipeId in Config.RECIPE_IDS do
		copy[recipeId] = source[recipeId] == true
	end
	return copy
end

-- Renvoie les recettes débloquées du joueur (Margherita seule par défaut).
function GameState.getRecipes(player: Player): { [string]: boolean }
	local recipes = GameState.recipesByPlayer[player]
	if not recipes then
		recipes = GameState.makeDefaultRecipes()
		GameState.recipesByPlayer[player] = recipes
	end
	return recipes
end

-- Constructions possédées par défaut : aucune (terrain vide de la refonte).
function GameState.makeDefaultConstructions(): Constructions
	return Config.Constructions.createOwned()
end

-- Zones par défaut : zone de base seulement.
function GameState.makeDefaultZones(): Zones
	return Config.Constructions.createZones()
end

-- Contrats de lancement par défaut : aucun contrat validé, nouveau joueur.
function GameState.makeDefaultStartup(): StartupState
	return Config.Startup.createState()
end

-- Renvoie les constructions possédées du joueur (aucune par défaut).
function GameState.getConstructions(player: Player): Constructions
	local constructions = GameState.constructionsByPlayer[player]
	if not constructions then
		constructions = GameState.makeDefaultConstructions()
		GameState.constructionsByPlayer[player] = constructions
	end
	return constructions
end

-- Renvoie les zones ouvertes du joueur (zone de base par défaut).
function GameState.getZones(player: Player): Zones
	local zones = GameState.zonesByPlayer[player]
	if not zones then
		zones = GameState.makeDefaultZones()
		GameState.zonesByPlayer[player] = zones
	end
	return zones
end

-- Renvoie l'état des contrats de lancement du joueur (aucun validé par défaut).
function GameState.getStartup(player: Player): StartupState
	local startup = GameState.startupByPlayer[player]
	if not startup then
		startup = GameState.makeDefaultStartup()
		GameState.startupByPlayer[player] = startup
	end
	return startup
end

-- Copie propre des constructions (identifiants connus du catalogue seulement).
function GameState.copyConstructions(source: { [string]: boolean }): { [string]: boolean }
	local copy: { [string]: boolean } = {}
	for _, def in Config.Constructions.LIST do
		copy[def.id] = source[def.id] == true
	end
	return copy
end

-- Copie propre des zones (identifiants connus ; la zone de base reste toujours ouverte).
function GameState.copyZones(source: { [string]: boolean }): { [string]: boolean }
	local copy: { [string]: boolean } = {}
	for _, zoneId in Config.Constructions.ZONES do
		copy[zoneId] = zoneId == Config.Constructions.BASE_ZONE or source[zoneId] == true
	end
	return copy
end

-- Copie propre des contrats de lancement (identifiants connus, repères valides du contrat en cours).
function GameState.copyStartup(source: StartupState): StartupState
	return StartupRules.copyState(source, Config.Startup.LIST)
end

-- Niveau maximal pour un identifiant d'amélioration connu (nil sinon).
function GameState.getMaxLevel(id: string): number?
	if id == "oven" then
		return Config.MAX_OVEN_LEVEL
	elseif id == "counter" then
		return Config.COUNTER_MAX_LEVEL
	elseif id == "display" then
		return Config.DISPLAY_MAX_LEVEL
	elseif id == "ovenSpeed" then
		return Config.Upgrades.ovenSpeed.maxLevel
	elseif id == "terrace" then
		return Config.Upgrades.terrace.maxLevel
	elseif id == "tips" then
		return Config.Upgrades.tips.maxLevel
	end
	return nil
end

-- Prix pour un identifiant et un niveau donnés (math.huge si l'identifiant est inconnu).
function GameState.getUpgradePrice(id: string, level: number): number
	if id == "oven" then
		return Config.getOvenPrice(level)
	elseif id == "counter" then
		return Config.getCounterPrice(level)
	elseif id == "display" then
		return Config.getDisplayPrice(level)
	elseif id == "ovenSpeed" then
		return Config.getUpgradeCost("ovenSpeed", level)
	elseif id == "terrace" then
		return Config.getUpgradeCost("terrace", level)
	elseif id == "tips" then
		return Config.getUpgradeCost("tips", level)
	end
	return math.huge
end

-- Lit un niveau d'amélioration par son identifiant.
function GameState.getUpgradeLevel(upgrades: Upgrades, id: string): number
	if id == "oven" then
		return upgrades.oven
	elseif id == "counter" then
		return upgrades.counter
	elseif id == "display" then
		return upgrades.display
	elseif id == "ovenSpeed" then
		return upgrades.ovenSpeed
	elseif id == "terrace" then
		return upgrades.terrace
	elseif id == "tips" then
		return upgrades.tips
	end
	return 1
end

-- Écrit un niveau d'amélioration par son identifiant.
function GameState.setUpgradeLevel(upgrades: Upgrades, id: string, level: number)
	if id == "oven" then
		upgrades.oven = level
	elseif id == "counter" then
		upgrades.counter = level
	elseif id == "display" then
		upgrades.display = level
	elseif id == "ovenSpeed" then
		upgrades.ovenSpeed = level
	elseif id == "terrace" then
		upgrades.terrace = level
	elseif id == "tips" then
		upgrades.tips = level
	end
end

-- Lit le niveau d'un employé ("chef" ou "serveur") dans la table du joueur.
function GameState.getEmployeeLevel(employees: Employees, kind: string): number
	if kind == "chef" then
		return employees.chef
	elseif kind == "serveur" then
		return employees.serveur
	end
	return 0
end

-- Écrit le niveau d'un employé dans la table du joueur.
function GameState.setEmployeeLevel(employees: Employees, kind: string, level: number)
	if kind == "chef" then
		employees.chef = level
	elseif kind == "serveur" then
		employees.serveur = level
	end
end

-- Ajoute de l'argent (entier >= 0) sans jamais dépasser le plafond.
function GameState.addMoney(player: Player, amount: number)
	local money = GameState.moneyByPlayer[player]
	if not money then
		return
	end
	money.Value = math.min(money.Value + amount, Config.MAX_MONEY)
end

-- Position du personnage d'un joueur (nil s'il n'a pas de personnage vivant).
function GameState.getCharacterPosition(player: Player): Vector3?
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

-- Vrai si le joueur est vivant et à portée d'un point (distance vérifiée côté serveur).
function GameState.isPlayerNear(player: Player, point: Vector3, maxDistance: number): boolean
	local position = GameState.getCharacterPosition(player)
	if not position then
		return false
	end
	return (position - point).Magnitude <= maxDistance
end

return GameState

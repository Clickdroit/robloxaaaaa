--!strict
--[[
	TycoonServer
	Script serveur du tycoon "Pizzeria".

	Règle d'or : c'est le serveur qui décide de tout.
	- Il charge l'argent, les améliorations, les employés et les recettes de chaque joueur (PlayerStore).
	- Il donne une parcelle à chaque joueur (ou le met en attente).
	- Les clients PNJ (module CustomerService) commandent parmi les recettes débloquées ;
	  le propriétaire lance la cuisson au four (ProximityPrompt), récupère la pizza cuite
	  (Tool en main), puis la sert au client (ProximityPrompt sur le comptoir ou la table).
	  Le client mange, paie le prix + un pourboire selon sa patience restante, puis repart.
	- Les employés PNJ (module EmployeeService) font la même chose tout seuls : le Chef cuit
	  les commandes en attente, le Serveur porte les pizzas prêtes aux clients.
	- Les événements dynamiques (module EventService) doublent les pourboires pendant le Rush du
	  Midi et envoient parfois un Critique Culinaire qui paie ×3 s'il est servi assez vite.
	- La rétention (module RetentionService) gère les récompenses quotidiennes et les quêtes du
	  jour ; les avis des visiteurs (module ReviewService) donnent un bonus de pourboires ;
	  le classement du serveur (module LeaderboardService) suit le chiffre d'affaires et la note.
	- Il vérifie la propriété de la parcelle, la distance, l'état de cuisson et la pizza tenue.
	- Il vérifie l'argent et applique les achats : améliorations, recettes, employés.
- L'ambiance (propreté des tables, déco, vitesse de service) donne une note d'ambiance qui
  pèse sur la note globale, les pourboires et la fréquence des clients (et des VIP).
- Le prestige (module Prestige via ce script) permet d'ouvrir une nouvelle franchise :
  cash, améliorations, recettes, employés et décor repartent de zéro ; Rebirths, Jetons
  Étoile, perks, cosmétiques, gamepasses, quêtes, série quotidienne et statistiques restent.
- Il sauvegarde argent, améliorations, employés, recettes et prestige (départ, arrêt, toutes les 90 s).
Le client ne fait qu'afficher ce que le serveur décide.
Le décor (parcelle, four, enseigne, présentoir, terrasse) est construit par PlotBuilder.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = Shared:WaitForChild("Remotes")
local RequestUpgrade = Remotes:WaitForChild("RequestUpgrade") :: RemoteEvent
-- Message serveur -> client (propriétaire uniquement) pour les effets de paiement.
local SaleCompleted = Remotes:WaitForChild("SaleCompleted") :: RemoteEvent
-- Déblocage d'une recette ou achat / amélioration d'un employé (client -> serveur).
local RequestUnlock = Remotes:WaitForChild("RequestUnlock") :: RemoteEvent
-- Demande de l'état de rétention, d'avis et de classement à l'arrivée du client (client -> serveur).
local RequestRetentionState = Remotes:WaitForChild("RequestRetentionState") :: RemoteEvent
-- Prestige / Rebirth : demande d'ouverture d'une nouvelle franchise et achat d'un perk.
local RequestPrestige = Remotes:WaitForChild("RequestPrestige") :: RemoteEvent
local RequestPrestigePerk = Remotes:WaitForChild("RequestPrestigePerk") :: RemoteEvent
-- État complet du prestige et célébration (serveur -> client).
local PrestigeUpdate = Remotes:WaitForChild("PrestigeUpdate") :: RemoteEvent
local PrestigeCelebration = Remotes:WaitForChild("PrestigeCelebration") :: RemoteEvent
-- Messages courts au client (réutilisé pour « Table débarrassée ! »).
local RetentionNotice = Remotes:WaitForChild("RetentionNotice") :: RemoteEvent

-- Les modules serveur (dans le même dossier ServerScriptService).
local PlotBuilder = require(script.Parent:WaitForChild("PlotBuilder"))
local PlayerStore = require(script.Parent:WaitForChild("PlayerStore"))
local MonetizationService = require(script.Parent:WaitForChild("MonetizationService"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local EmployeeService = require(script.Parent:WaitForChild("EmployeeService"))
local EventService = require(script.Parent:WaitForChild("EventService"))
local RetentionService = require(script.Parent:WaitForChild("RetentionService"))
local ReviewService = require(script.Parent:WaitForChild("ReviewService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))

-- Dossier où l'on range les parcelles (il existe déjà dans Workspace).
local plotsFolder = workspace:WaitForChild("Plots")

-- Délai minimum entre deux demandes d'amélioration d'un même joueur (anti-spam).
local UPGRADE_COOLDOWN = 0.2

-- Intervalle de la sauvegarde automatique (en secondes).
local AUTOSAVE_INTERVAL = 90

-- Couleurs de la pizza tenue en main (Tool).
local COLOR_TOOL_PIZZA = Color3.fromRGB(240, 150, 50)
local COLOR_TOOL_TOPPING = Color3.fromRGB(190, 40, 30)

------------------------------------------------------------------------------
-- Le sol doit être assez large pour toutes les parcelles
------------------------------------------------------------------------------

-- Si tu augmentes MAX_PLOTS dans Config, le sol est élargi automatiquement.
local ground = workspace:WaitForChild("World"):WaitForChild("Ground")
if ground:IsA("BasePart") then
	local neededWidth: number = Config.MAX_PLOTS * Config.PLOT_SPACING + 30
	if ground.Size.X < neededWidth then
		ground.Size = Vector3.new(neededWidth, ground.Size.Y, ground.Size.Z)
	end
end

------------------------------------------------------------------------------
-- Données du serveur
------------------------------------------------------------------------------

type Upgrades = {
	oven: number,
	counter: number,
	display: number,
	ovenSpeed: number,
	terrace: number,
	tips: number,
}

type Employees = {
	chef: number, -- 0 = pas recruté, 1..max = niveau
	serveur: number,
}

-- Prestige / Rebirth : conservé à chaque nouvelle franchise.
type Prestige = {
	rebirths: number, -- nombre de Rebirths (0 à Config.Prestige.MAX_REBIRTHS)
	stars: number, -- Jetons Étoile disponibles
	perks: { [string]: number }, -- niveau de chaque perk permanent
}

type Snapshot = PlayerStore.SaveData

-- Pizza cuite posée sur le présentoir, en attente d'être récupérée par le propriétaire.
type ReadyPizza = {
	ticketId: number, -- numéro du client à servir
	order: Config.Order, -- commande correspondante
}

-- Cuisson en cours dans le four d'une parcelle.
type CookingJob = {
	ticketId: number,
	order: Config.Order,
	remainingTenths: number, -- temps restant (dixièmes de seconde)
}

-- Paiement retenu côté serveur entre le service et la fin du repas.
type PendingPayment = {
	player: Player,
	amount: number, -- prix + pourboire
	price: number, -- prix de la commande (pour les effets côté client)
	tip: number, -- pourboire (pour les effets côté client)
	vip: boolean, -- client VIP (effets dorés côté client)
}

-- Table salie par un client (assiettes à débarrasser) : baisse la propreté tant qu'elle reste là.
type DirtyTable = {
	model: Model,
	connection: RBXScriptConnection,
	cleanAt: number,
}

type PlotData = {
	owner: Player,
	slot: number, -- numéro d'emplacement de la parcelle (1 à MAX_PLOTS)
	center: Vector3, -- centre de la parcelle (pour le décor et les attributs)
	model: Model, -- la parcelle elle-même
	signLabel: TextLabel, -- le texte de l'enseigne au-dessus du four
	cookPrompt: ProximityPrompt, -- invitation « Cuisiner » posée sur le four
	takePrompt: ProximityPrompt, -- invitation « Récupérer » posée sur le présentoir
	cookAnchor: BasePart, -- partie du four où se tient le joueur pour cuisiner
	takeAnchor: BasePart, -- partie du présentoir où se tient le joueur pour récupérer
	statusLabel: TextLabel, -- bandeau d'état au-dessus de la bouche du four
	cookPromptConnection: RBXScriptConnection,
	takePromptConnection: RBXScriptConnection,
	pizzas: { Model }, -- les pizzas du présentoir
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

-- Pour chaque joueur qui a une parcelle : ses données.
local plotsByPlayer: { [Player]: PlotData } = {}

-- Pour chaque joueur : sa valeur "Argent" (créée à son arrivée).
local moneyByPlayer: { [Player]: IntValue } = {}

-- Pour chaque joueur : tous ses niveaux d'amélioration (même s'il attend une parcelle).
local upgradesByPlayer: { [Player]: Upgrades } = {}

-- Pour chaque joueur : les niveaux de ses employés (même s'il attend une parcelle).
local employeesByPlayer: { [Player]: Employees } = {}

-- Pour chaque joueur : les recettes débloquées (identifiant -> true/false).
local recipesByPlayer: { [Player]: { [string]: boolean } } = {}

-- Pour chaque joueur : son prestige (Rebirths, Jetons Étoile, perks permanents).
local prestigeByPlayer: { [Player]: Prestige } = {}

-- Pour chaque joueur : true si sa fiche a bien été chargée (on peut alors sauvegarder).
local saveEnabledByPlayer: { [Player]: boolean } = {}

-- Emplacements déjà pris (true = pris).
local usedSlots: { [number]: boolean } = {}

-- Joueurs sans parcelle, dans l'ordre d'arrivée (file d'attente).
local waitingPlayers: { Player } = {}

-- Dernière demande d'amélioration de chaque joueur (pour limiter le spam).
local lastUpgradeRequest: { [Player]: number } = {}

-- Dernière demande de recette ou d'employé de chaque joueur (anti-spam).
local lastShopRequest: { [Player]: number } = {}

-- Dernière demande d'état (rétention, avis, classement) de chaque joueur (anti-spam).
local lastStateRequest: { [Player]: number } = {}
local STATE_REQUEST_COOLDOWN = 1

-- Anti-spam et verrou des demandes de Prestige / perks.
local lastPrestigeRequest: { [Player]: number } = {}
local lastPerkRequest: { [Player]: number } = {}
local prestigeBusy: { [Player]: boolean } = {}

-- Nombre de sauvegardes en cours quand un joueur part.
-- BindToClose attend que ce compteur revienne à 0 avant de laisser fermer le serveur.
local pendingSaves: number = 0

------------------------------------------------------------------------------
-- Petites fonctions utiles
------------------------------------------------------------------------------

-- Centre de la parcelle pour un emplacement donné.
-- Les parcelles sont alignées sur une ligne, centrées autour de x = 0.
local function getSlotCenter(slot: number): Vector3
	local x = (slot - (Config.MAX_PLOTS + 1) / 2) * Config.PLOT_SPACING
	return Vector3.new(x, 0, 0)
end

-- Trouve un emplacement libre. Renvoie nil si toutes les parcelles sont prises.
local function findFreeSlot(): number?
	for slot = 1, Config.MAX_PLOTS do
		if not usedSlots[slot] then
			return slot
		end
	end
	return nil
end

-- Renvoie les niveaux d'amélioration du joueur (niveau 1 partout par défaut).
local function getUpgrades(player: Player): Upgrades
	local upgrades = upgradesByPlayer[player]
	if not upgrades then
		upgrades = { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 }
		upgradesByPlayer[player] = upgrades
	end
	return upgrades
end

-- Renvoie les niveaux d'employés du joueur (0 partout par défaut : aucun employé).
local function getEmployees(player: Player): Employees
	local employees = employeesByPlayer[player]
	if not employees then
		employees = { chef = 0, serveur = 0 }
		employeesByPlayer[player] = employees
	end
	return employees
end

-- Renvoie le prestige du joueur (aucun Rebirth, aucun Jeton Étoile, aucun perk par défaut).
local function getPrestige(player: Player): Prestige
	local prestige = prestigeByPlayer[player]
	if not prestige then
		prestige = { rebirths = 0, stars = 0, perks = {} }
		prestigeByPlayer[player] = prestige
	end
	return prestige
end

-- Copie propre du prestige pour la sauvegarde (identifiants de perks connus seulement).
local function copyPrestige(prestige: Prestige): PlayerStore.PrestigeData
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
local function makePlotUpgrades(player: Player): PlotBuilder.Upgrades
	local upgrades = getUpgrades(player)
	local prestige = getPrestige(player)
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
local function makeDefaultRecipes(): { [string]: boolean }
	local recipes: { [string]: boolean } = {}
	for _, recipeId in Config.RECIPE_IDS do
		local recipe = Config.Recipes[recipeId]
		recipes[recipeId] = recipe.unlockCost <= 0
	end
	return recipes
end

-- Copie propre d'une table de recettes débloquées (identifiants connus seulement).
local function copyRecipes(source: { [string]: boolean }): { [string]: boolean }
	local copy: { [string]: boolean } = {}
	for _, recipeId in Config.RECIPE_IDS do
		copy[recipeId] = source[recipeId] == true
	end
	return copy
end

-- Renvoie les recettes débloquées du joueur (Margherita seule par défaut).
local function getRecipes(player: Player): { [string]: boolean }
	local recipes = recipesByPlayer[player]
	if not recipes then
		recipes = makeDefaultRecipes()
		recipesByPlayer[player] = recipes
	end
	return recipes
end

-- Niveau maximal pour un identifiant d'amélioration connu (nil sinon).
local function getMaxLevel(id: string): number?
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
local function getUpgradePrice(id: string, level: number): number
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
local function getUpgradeLevel(upgrades: Upgrades, id: string): number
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
local function setUpgradeLevel(upgrades: Upgrades, id: string, level: number)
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
local function getEmployeeLevel(employees: Employees, kind: string): number
	if kind == "chef" then
		return employees.chef
	elseif kind == "serveur" then
		return employees.serveur
	end
	return 0
end

-- Écrit le niveau d'un employé dans la table du joueur.
local function setEmployeeLevel(employees: Employees, kind: string, level: number)
	if kind == "chef" then
		employees.chef = level
	elseif kind == "serveur" then
		employees.serveur = level
	end
end

-- Ajoute de l'argent (entier >= 0) sans jamais dépasser le plafond.
local function addMoney(player: Player, amount: number)
	local money = moneyByPlayer[player]
	if not money then
		return
	end
	money.Value = math.min(money.Value + amount, Config.MAX_MONEY)
end

-- Copie l'état sauvegardable d'un joueur dans des tables neuves.
-- Renvoie nil si le joueur n'est pas (ou plus) chargé.
local function buildSnapshot(player: Player): Snapshot?
	local money = moneyByPlayer[player]
	if not money then
		return nil
	end
	local upgrades = getUpgrades(player)
	local employees = getEmployees(player)
	local recipes = getRecipes(player)
	return {
		money = money.Value,
		upgrades = {
			oven = upgrades.oven,
			counter = upgrades.counter,
			display = upgrades.display,
			ovenSpeed = upgrades.ovenSpeed,
			terrace = upgrades.terrace,
			tips = upgrades.tips,
		},
		employees = { chef = employees.chef, serveur = employees.serveur },
		recipes = copyRecipes(recipes),
		daily = RetentionService.getDailyData(player),
		quests = RetentionService.getQuestData(player),
		stats = LeaderboardService.getStatsData(player),
		reviews = ReviewService.getReviewData(player),
		prestige = copyPrestige(getPrestige(player)),
	}
end

MonetizationService.init({
	grantCash = function(player: Player, amount: number): boolean
		if not moneyByPlayer[player] then
			return false
		end
		addMoney(player, amount)
		return true
	end,
	savePlayer = function(player: Player): boolean
		local snapshot = buildSnapshot(player)
		return snapshot ~= nil and PlayerStore.save(player, snapshot, false)
	end,
})

-- Position du personnage d'un joueur (nil s'il n'a pas de personnage vivant).
local function getCharacterPosition(player: Player): Vector3?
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
local function isPlayerNear(player: Player, point: Vector3, maxDistance: number): boolean
	local position = getCharacterPosition(player)
	if not position then
		return false
	end
	return (position - point).Magnitude <= maxDistance
end

------------------------------------------------------------------------------
-- Four : commandes, cuisson, présentoir et invitations
------------------------------------------------------------------------------

-- Vrai si ce numéro de client est déjà en cuisson dans le four.
local function isTicketCooking(data: PlotData, ticketId: number): boolean
	local job = data.cooking
	return job ~= nil and job.ticketId == ticketId
end

-- Vrai si la pizza de ce numéro de client est déjà prête sur le présentoir.
local function isTicketReady(data: PlotData, ticketId: number): boolean
	for _, ready in data.readyPizzas do
		if ready.ticketId == ticketId then
			return true
		end
	end
	return false
end

-- Cherche une pizza (Tool) tenue en main ou rangée dans le sac du joueur.
-- Si ticketId est fourni, seule la pizza de ce numéro de client est retenue.
local function findPizzaTool(player: Player, ticketId: number?): Tool?
	local function matches(child: Instance): boolean
		if not child:IsA("Tool") then
			return false
		end
		local ticket = child:GetAttribute("PizzaTicket")
		if ticket == nil then
			return false
		end
		return ticketId == nil or ticket == ticketId
	end

	local character = player.Character
	if character then
		for _, child in character:GetChildren() do
			if matches(child) then
				return child :: Tool
			end
		end
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		for _, child in backpack:GetChildren() do
			if matches(child) then
				return child :: Tool
			end
		end
	end
	return nil
end

-- Cherche le plus ancien client encore à servir qui n'est ni en cuisson, ni prêt, ni déjà en main.
local function findPendingCustomer(data: PlotData): CustomerService.Customer?
	local best: CustomerService.Customer? = nil
	for _, customer in CustomerService.getCustomers(data.session) do
		if customer.alive and (customer.state == "walking" or customer.state == "waiting") then
			-- Pizza prise en main puis perdue (mort du personnage) : le client redevient prioritaire.
			-- (Une pizza portée par le Serveur PNJ reste prise en charge : on ne la recuit pas.)
			if
				data.takenTickets[customer.ticketId]
				and data.waiterTickets[customer.ticketId] ~= true
				and findPizzaTool(data.owner, customer.ticketId) == nil
			then
				data.takenTickets[customer.ticketId] = nil
			end
			local busy = isTicketCooking(data, customer.ticketId)
				or isTicketReady(data, customer.ticketId)
				or data.takenTickets[customer.ticketId] == true
			if not busy then
				if best == nil or customer.ticketId < best.ticketId then
					best = customer
				end
			end
		end
	end
	return best
end

-- Texte du bandeau d'état posé au-dessus de la bouche du four.
local function makeStatusText(data: PlotData, capacity: number, pending: CustomerService.Customer?): string
	local job = data.cooking
	if job then
		return string.format("Cuisson : %s · %s", job.order.name, Config.formatInterval(job.remainingTenths))
	end
	local readyCount = #data.readyPizzas
	if readyCount > 0 then
		local names: { string } = {}
		for _, ready in data.readyPizzas do
			table.insert(names, ready.order.name)
		end
		return string.format("À récupérer (%d/%d) : %s", readyCount, capacity, table.concat(names, ", "))
	end
	if pending then
		return string.format("Commande : %s · à cuire au four", pending.order.name)
	end
	return "Aucune commande en attente"
end

-- Met à jour le présentoir, les invitations du four et son bandeau d'état.
local function refreshOven(data: PlotData)
	local player = data.owner
	local upgrades = getUpgrades(player)
	local capacity = Config.getMaxReady(upgrades.display)
	local readyCount = #data.readyPizzas
	local pending = findPendingCustomer(data)
	local pendingCount = 0
	local vipCount = 0
	for _, customer in CustomerService.getCustomers(data.session) do
		if customer.alive and (customer.state == "walking" or customer.state == "waiting") then
			pendingCount += 1
			if customer.vip then
				vipCount += 1
			end
		end
	end

	-- 1. Présentoir : seules les pizzas prêtes sont visibles, aux couleurs de leur commande.
	player:SetAttribute("ReadyPizzas", readyCount)
	player:SetAttribute("PendingOrders", pendingCount)
	player:SetAttribute("VipOrders", vipCount)
	-- Commande en cours de cuisson ("" si le four est libre) : utile au guide visuel du client.
	player:SetAttribute("Cooking", if data.cooking then data.cooking.order.name else "")
	for index, pizza in data.pizzas do
		local ready = data.readyPizzas[index]
		PlotBuilder.setPizzaVisible(pizza, ready ~= nil)
		if ready then
			PlotBuilder.setPizzaOrder(pizza, ready.order.id)
		end
	end

	-- 2. Invitation « Cuisiner » sur le four.
	local canCook = data.cooking == nil and readyCount < capacity and pending ~= nil
	data.cookPrompt.Enabled = canCook
	data.cookPrompt.ActionText = "Cuisiner"
	if pending and data.cooking == nil then
		data.cookPrompt.ObjectText = pending.order.name
	elseif data.cooking then
		data.cookPrompt.ObjectText = data.cooking.order.name
	else
		data.cookPrompt.ObjectText = "Pizza"
	end

	-- 3. Invitation « Récupérer » sur le présentoir.
	local nextReady = data.readyPizzas[1]
	data.takePrompt.Enabled = nextReady ~= nil
	data.takePrompt.ActionText = "Récupérer"
	if nextReady then
		data.takePrompt.ObjectText = nextReady.order.name
	else
		data.takePrompt.ObjectText = "Pizza"
	end

	-- 4. Bandeau d'état au-dessus du four.
	data.statusLabel.Text = makeStatusText(data, capacity, pending)
end

------------------------------------------------------------------------------
-- Ambiance : propreté des tables, déco et vitesse de service
------------------------------------------------------------------------------

-- Vrai pendant le rush d'ouverture (les premières minutes d'une pizzeria neuve).
local function isOpeningRush(data: PlotData): boolean
	return os.clock() - data.shiftStartedAt < Config.EarlyGame.openingRushSeconds
end

-- Score de service (0..1) : moyenne des derniers clients servis / partis sans payer.
local function computeServiceScore(data: PlotData): number
	local outcomes = data.recentOutcomes
	if #outcomes == 0 then
		return Config.Ambiance.neutralService
	end
	local total = 0
	for _, value in outcomes do
		total += value
	end
	return total / #outcomes
end

-- Propreté (0..1) : part des tables sans assiettes sales.
local function computeCleanliness(data: PlotData): number
	local totalTables = math.max(1, Config.getTerraceTables(getUpgrades(data.owner).terrace))
	local dirtyCount = 0
	for _ in data.dirtyTables do
		dirtyCount += 1
	end
	return math.clamp(1 - dirtyCount / totalTables, 0, 1)
end

-- Recalcule l'ambiance de la parcelle et pousse les attributs, la note du classement,
-- la fréquence des clients et la chance de VIP. force = true pousse toujours les attributs.
local function applyAmbiance(data: PlotData, force: boolean?)
	local player = data.owner
	if plotsByPlayer[player] ~= data then
		return
	end
	local upgrades = getUpgrades(player)
	local prestige = getPrestige(player)
	local recipes = getRecipes(player)
	local extraRecipes = 0
	for _, recipeId in Config.RECIPE_IDS do
		if recipes[recipeId] == true and Config.Recipes[recipeId].unlockCost > 0 then
			extraRecipes += 1
		end
	end
	local decorScore = Config.getDecorScore(upgrades, extraRecipes, prestige.rebirths)
	local serviceScore = computeServiceScore(data)
	local cleanliness = computeCleanliness(data)
	local score = Config.getAmbianceScore(serviceScore, cleanliness, decorScore)
	local stars = Config.getAmbianceStars(score)
	data.ambianceScore = score
	data.ambianceStars = stars

	-- Fréquence des clients et chance de VIP (mises à jour à chaque calcul).
	CustomerService.setSpawnInterval(data.session, Config.getCustomerSpawnInterval(score, isOpeningRush(data)))
	CustomerService.setVipChance(data.session, Config.getVipChance(score, EventService.getVipChanceMultiplier()))

	local signature = string.format("%.3f|%.3f|%.3f", score, stars, cleanliness)
	if force == true or signature ~= data.ambianceSignature then
		data.ambianceSignature = signature
		player:SetAttribute("Cleanliness", math.floor(cleanliness * 100 + 0.5))
		LeaderboardService.setAmbiance(player, score)
	end
end

-- Ajoute le résultat d'un client (service ou abandon) à l'historique puis recalcule l'ambiance.
local function recordOutcome(data: PlotData, outcome: number)
	table.insert(data.recentOutcomes, math.clamp(outcome, 0, 1))
	while #data.recentOutcomes > Config.Ambiance.historySize do
		table.remove(data.recentOutcomes, 1)
	end
	applyAmbiance(data)
end

-- Enlève les assiettes sales d'une table (débarrassage à la main ou automatique).
local function clearDirtyTable(data: PlotData, tableName: string, refresh: boolean)
	local dirty = data.dirtyTables[tableName]
	if not dirty then
		return
	end
	dirty = dirty :: DirtyTable
	data.dirtyTables[tableName] = nil
	if dirty.connection then
		dirty.connection:Disconnect()
	end
	if dirty.model and dirty.model.Parent then
		dirty.model:Destroy()
	end
	if refresh then
		applyAmbiance(data)
	end
end

-- Le propriétaire débarrasse une table à la main (ProximityPrompt « Débarrasser »).
local function onCleanPrompt(data: PlotData, tableName: string, who: Player)
	if plotsByPlayer[who] ~= data then
		return
	end
	local dirty = data.dirtyTables[tableName]
	if not dirty or not dirty.model.Parent then
		return
	end
	local position = if dirty.model.PrimaryPart
		then dirty.model.PrimaryPart.Position
		else dirty.model:GetPivot().Position
	if not isPlayerNear(who, position, Config.Ambiance.cleanPromptDistance + 4) then
		return
	end
	local now = os.clock()
	if now - data.lastCleanAction < Config.UPGRADE_COOLDOWN then
		return
	end
	data.lastCleanAction = now
	clearDirtyTable(data, tableName, true)
	RetentionNotice:FireClient(who, "clean", "Table débarrassée !", "Propreté au top : ta note d'ambiance grimpe.")
end

-- Crée de petites assiettes sales sur la table d'un client parti (avec invitation « Débarrasser »).
local function markTableDirty(data: PlotData, tableName: string)
	if data.dirtyTables[tableName] then
		return
	end
	local tableModel = data.model:FindFirstChild(tableName)
	if not tableModel or not tableModel:IsA("Model") then
		return
	end
	local plate = tableModel:FindFirstChild("Plate")
	if not (plate and plate:IsA("BasePart")) then
		return
	end

	local dishes = Instance.new("Model")
	dishes.Name = "DirtyDishes"
	local baseCF = CFrame.new(plate.Position + Vector3.new(0, plate.Size.Y / 2 + 0.08, 0))

	local stack = Instance.new("Part")
	stack.Name = "PlateStack"
	stack.Anchored = true
	stack.CanCollide = false
	stack.CanTouch = false
	stack.CanQuery = false
	stack.CastShadow = false
	stack.Massless = true
	stack.Size = Vector3.new(0.09, 0.66, 0.66)
	stack.Shape = Enum.PartType.Cylinder
	stack.CFrame = baseCF * CFrame.Angles(0, 0, math.rad(90)) * CFrame.new(0.05, 0, 0)
	stack.Color = Color3.fromRGB(226, 214, 190)
	stack.Material = Enum.Material.SmoothPlastic
	stack.Parent = dishes

	local glass = Instance.new("Part")
	glass.Name = "Glass"
	glass.Anchored = true
	glass.CanCollide = false
	glass.CanTouch = false
	glass.CanQuery = false
	glass.CastShadow = false
	glass.Massless = true
	glass.Size = Vector3.new(0.36, 0.24, 0.24)
	glass.Shape = Enum.PartType.Cylinder
	glass.CFrame = baseCF * CFrame.new(0.42, 0.22, 0.18) * CFrame.Angles(0, 0, math.rad(90))
	glass.Color = Color3.fromRGB(184, 220, 232)
	glass.Material = Enum.Material.Glass
	glass.Transparency = 0.35
	glass.Parent = dishes

	local crumbs = Instance.new("Part")
	crumbs.Name = "Crumbs"
	crumbs.Anchored = true
	crumbs.CanCollide = false
	crumbs.CanTouch = false
	crumbs.CanQuery = false
	crumbs.CastShadow = false
	crumbs.Massless = true
	crumbs.Size = Vector3.new(0.22, 0.16, 0.2)
	crumbs.Shape = Enum.PartType.Ball
	crumbs.CFrame = baseCF * CFrame.new(-0.36, 0.12, -0.24)
	crumbs.Color = Color3.fromRGB(214, 150, 70)
	crumbs.Material = Enum.Material.SmoothPlastic
	crumbs.Parent = dishes

	dishes.PrimaryPart = stack
	dishes.Parent = tableModel

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "CleanPrompt"
	prompt.ActionText = "Débarrasser"
	prompt.ObjectText = "Table"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.Ambiance.cleanPromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = stack

	local connection = prompt.Triggered:Connect(function(who: Player)
		onCleanPrompt(data, tableName, who)
	end)

	data.dirtyTables[tableName] = {
		model = dishes,
		connection = connection,
		cleanAt = os.clock() + Config.Ambiance.dirtyDurationSeconds,
	}
	applyAmbiance(data)
end

-- Lance la cuisson d'une commande au four (utilisé par le joueur et par le Chef).
-- Vérifie que le four est libre, que le présentoir a de la place et que le client
-- n'est pas déjà en cuisson, prêt ou en train d'être servi. Renvoie true si la cuisson démarre.
local function startCookingJob(data: PlotData, ticketId: number, order: Config.Order): boolean
	if data.cooking ~= nil then
		return false
	end
	local upgrades = getUpgrades(data.owner)
	local capacity = Config.getMaxReady(upgrades.display)
	if #data.readyPizzas >= capacity then
		return false
	end
	if isTicketCooking(data, ticketId) or isTicketReady(data, ticketId) or data.takenTickets[ticketId] == true then
		return false
	end
	data.cooking = {
		ticketId = ticketId,
		order = order,
		remainingTenths = math.max(
			1,
			math.floor(
				Config.getCookTenths(order, upgrades.counter, upgrades.ovenSpeed)
						* MonetizationService.getCookTimeMultiplier(data.owner)
						* RetentionService.getCookTimeMultiplier(data.owner)
						* Config.getPrestigeCookTimeMultiplier(getPrestige(data.owner).perks)
					+ 0.5
			)
		),
	}
	refreshOven(data)
	return true
end

-- Cherche le client vivant portant ce numéro de ticket (nil s'il est déjà parti).
local function findCustomerByTicket(data: PlotData, ticketId: number): CustomerService.Customer?
	for _, customer in CustomerService.getCustomers(data.session) do
		if customer.alive and customer.ticketId == ticketId then
			return customer
		end
	end
	return nil
end

-- Cherche une pizza prête dont le client attend encore (pour le Serveur PNJ).
-- Renvoie le ticket, la commande et la position d'approche du client.
local function findDeliverable(data: PlotData): EmployeeService.DeliverableOrder?
	for _, ready in data.readyPizzas do
		if data.takenTickets[ready.ticketId] ~= true then
			for _, customer in CustomerService.getCustomers(data.session) do
				if
					customer.alive
					and customer.state == "waiting"
					and customer.ticketId == ready.ticketId
					and customer.order.id == ready.order.id
				then
					local pos = customer.root.Position
					return {
						ticketId = ready.ticketId,
						order = ready.order,
						target = Vector3.new(pos.X, 0, pos.Z + 1.7),
					}
				end
			end
		end
	end
	return nil
end

-- Retire du présentoir la pizza d'un client pour que le Serveur PNJ la porte.
-- Renvoie false si la pizza n'y est plus (le joueur l'a prise entre-temps).
local function takeReadyForEmployee(data: PlotData, ticketId: number): boolean
	if data.takenTickets[ticketId] == true then
		return false
	end
	for index, ready in data.readyPizzas do
		if ready.ticketId == ticketId then
			table.remove(data.readyPizzas, index)
			data.takenTickets[ticketId] = true
			data.waiterTickets[ticketId] = true
			refreshOven(data)
			return true
		end
	end
	return false
end

-- Sert un client qui attend (joueur ou Serveur PNJ) : calcule le paiement côté serveur,
-- lance le repas et retient le paiement jusqu'à la fin du repas.
-- Renvoie false si le client n'est plus en attente.
local function completeServe(data: PlotData, customer: CustomerService.Customer): boolean
	if not customer.alive or customer.state ~= "waiting" then
		return false
	end
	local who = data.owner

	-- Prix et pourboire : four, « Pourboires », Rush du Midi / Soirée VIP, bonus quotidien,
	-- réputation (avis + ambiance), perk de Prestige, puis Critique Culinaire (×3).
	local upgrades = getUpgrades(who)
	local prestige = getPrestige(who)
	local serviceOutcome = Config.getServiceOutcomeScore(customer.remainingPatience, customer.patienceSeconds)
	local price = Config.getOrderPrice(customer.order, upgrades.oven)
	local baseTip = Config.getTip(customer.remainingPatience, customer.patienceSeconds)
	local tipMultiplier = Config.getTipMultiplier(upgrades.tips)
		* EventService.getTipMultiplier()
		* RetentionService.getTipMultiplier(who)
		* LeaderboardService.getReputationMultiplier(who)
		* Config.getPrestigeTipMultiplier(prestige.perks)
	local tip = math.floor(baseTip * tipMultiplier + 0.5)
	if
		customer.critic
		and customer.patienceSeconds > 0
		and customer.remainingPatience / customer.patienceSeconds > Config.Events.criticPatienceThreshold
	then
		price *= Config.Events.criticPayMultiplier
		tip *= Config.Events.criticPayMultiplier
	end

	if not CustomerService.serve(data.session, customer) then
		return false
	end
	data.takenTickets[customer.ticketId] = nil
	data.waiterTickets[customer.ticketId] = nil
	-- Revenus : multiplicateur permanent de Prestige (Rebirths) × gamepasses / Rush Hour.
	local payoutMultiplier = Config.getPrestigeRevenueMultiplier(prestige.rebirths)
		* MonetizationService.getCashMultiplier(who)
	data.payments[customer.ticketId] = {
		player = who,
		amount = math.floor((price + tip) * payoutMultiplier + 0.5),
		price = math.floor(price * payoutMultiplier + 0.5),
		tip = math.floor(tip * payoutMultiplier + 0.5),
		vip = customer.vip or customer.critic,
	}
	-- Ambiance : la vitesse de service de ce client compte pour la note et les pourboires futurs.
	recordOutcome(data, serviceOutcome)
	refreshOven(data)
	return true
end

-- Sert le client correspondant au ticket pour le Serveur PNJ (la pizza a déjà été prise).
local function deliverForEmployee(data: PlotData, ticketId: number): boolean
	if data.takenTickets[ticketId] ~= true then
		return false
	end
	local customer = findCustomerByTicket(data, ticketId)
	if not customer then
		data.takenTickets[ticketId] = nil
		data.waiterTickets[ticketId] = nil
		return false
	end
	return completeServe(data, customer)
end

-- Écrit tous les attributs du joueur et met à jour le décor de sa parcelle.
-- Ne fait rien si le joueur n'est pas (ou plus) chargé.
local function refreshPlayer(player: Player)
	if not moneyByPlayer[player] then
		return
	end

	-- Recettes débloquées : attributs toujours posés (même sans parcelle) pour la boutique.
	local recipes = getRecipes(player)
	for _, recipeId in Config.RECIPE_IDS do
		player:SetAttribute("Recipe_" .. recipeId, recipes[recipeId] == true)
	end

	-- Prestige : attributs toujours posés (lus par le HUD, le panneau Prestige et les cosmétiques).
	local prestige = getPrestige(player)
	player:SetAttribute("Rebirths", prestige.rebirths)
	player:SetAttribute("PrestigeStars", prestige.stars)
	player:SetAttribute("PrestigeMultiplier", math.floor(Config.getPrestigeRevenueMultiplier(prestige.rebirths) * 100 + 0.5))
	for _, perkId in Config.PRESTIGE_PERK_IDS do
		player:SetAttribute("Perk_" .. perkId, Config.getPrestigePerkLevel(prestige.perks, perkId))
	end

	local data = plotsByPlayer[player]
	if not data then
		-- En attente de parcelle : aucun four prêt.
		player:SetAttribute("OvenLevel", 0)
		player:SetAttribute("CounterLevel", 0)
		player:SetAttribute("DisplayLevel", 0)
		player:SetAttribute("OvenSpeedLevel", 0)
		player:SetAttribute("TerraceLevel", 0)
		player:SetAttribute("TipsLevel", 0)
		player:SetAttribute("Employee_chef", 0)
		player:SetAttribute("Employee_serveur", 0)
		player:SetAttribute("ReadyPizzas", 0)
		player:SetAttribute("PendingOrders", 0)
		player:SetAttribute("VipOrders", 0)
		player:SetAttribute("Cooking", "")
		return
	end

	local upgrades = getUpgrades(player)
	player:SetAttribute("OvenLevel", upgrades.oven)
	player:SetAttribute("CounterLevel", upgrades.counter)
	player:SetAttribute("DisplayLevel", upgrades.display)
	player:SetAttribute("OvenSpeedLevel", upgrades.ovenSpeed)
	player:SetAttribute("TerraceLevel", upgrades.terrace)
	player:SetAttribute("TipsLevel", upgrades.tips)
	local employees = getEmployees(player)
	player:SetAttribute("Employee_chef", employees.chef)
	player:SetAttribute("Employee_serveur", employees.serveur)
	-- Enseigne : skin de Prestige (dorée / néon) et numéro de franchise.
	local ovenModel = data.model:FindFirstChild("Oven")
	if ovenModel then
		ovenModel:SetAttribute("SignSkin", Config.getPrestigeSignSkin(prestige.perks))
		ovenModel:SetAttribute("Rebirths", prestige.rebirths)
	end
	PlotBuilder.updateOvenLook(data.model, data.center, upgrades.oven)
	data.signLabel.Text = PlotBuilder.makeSignText(player.DisplayName, makePlotUpgrades(player))
	refreshOven(data)
end

-- Ajoute les tables de terrasse manquantes pour le niveau d'amélioration donné
-- et met à jour les places des clients (le Serveur PNJ et les nouveaux clients en profitent).
local function applyTerraceLevel(data: PlotData, terraceLevel: number)
	local target = Config.getTerraceTables(terraceLevel)
	local built = 0
	for _, child in data.model:GetChildren() do
		if child:IsA("Model") and string.sub(child.Name, 1, 11) == "DiningTable" then
			local index = tonumber(string.sub(child.Name, 12))
			if index and index > built then
				built = index
			end
		end
	end
	local added = false
	for index = built + 1, target do
		if PlotBuilder.addDiningTable(data.model, data.center, index) then
			added = true
		end
	end
	if added then
		CustomerService.refreshSpots(data.session)
	end
end

------------------------------------------------------------------------------
-- Pizza en main (Tool) : création, recherche et retrait
------------------------------------------------------------------------------

-- Crée le Tool « Pizza <commande> » que le propriétaire tient en main.
local function createPizzaTool(order: Config.Order, ticketId: number, ownerUserId: number): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Pizza " .. order.name
	tool.ToolTip = order.name .. " — à servir au client"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	tool:SetAttribute("PizzaTicket", ticketId)
	tool:SetAttribute("PizzaOrder", order.id)
	tool:SetAttribute("PizzaOwner", ownerUserId)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.28, 1.7, 1.7)
	handle.Shape = Enum.PartType.Cylinder
	handle.Color = COLOR_TOOL_PIZZA
	handle.Material = Enum.Material.SmoothPlastic
	handle.TopSurface = Enum.SurfaceType.Smooth
	handle.BottomSurface = Enum.SurfaceType.Smooth
	handle.CanCollide = false
	handle.CanTouch = false
	handle.Massless = true
	handle.Parent = tool

	-- Trois pepperonis soudés sur le dessus de la pizza.
	local toppings = {
		Vector3.new(0.17, 0.35, 0.2),
		Vector3.new(0.17, -0.3, 0.25),
		Vector3.new(0.17, 0.0, -0.4),
	}
	for index, offset in toppings do
		local topping = Instance.new("Part")
		topping.Name = "Topping" .. index
		topping.Size = Vector3.new(0.14, 0.4, 0.4)
		topping.Shape = Enum.PartType.Ball
		topping.Color = COLOR_TOOL_TOPPING
		topping.Material = Enum.Material.SmoothPlastic
		topping.TopSurface = Enum.SurfaceType.Smooth
		topping.BottomSurface = Enum.SurfaceType.Smooth
		topping.Anchored = false
		topping.CanCollide = false
		topping.CanTouch = false
		topping.CanQuery = false
		topping.Massless = true
		topping.CFrame = handle.CFrame * CFrame.new(offset)
		topping.Parent = tool
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = topping
		weld.Parent = topping
	end

	-- On tient la pizza à plat, légèrement devant la main.
	tool.Grip = CFrame.new(0, -0.45, -0.55) * CFrame.Angles(0, 0, math.rad(90))
	return tool
end

-- Retire de force la pizza d'un client qui vient de partir (main et sac).
local function removePizzaTool(player: Player, ticketId: number)
	while true do
		local tool = findPizzaTool(player, ticketId)
		if not tool then
			break
		end
		tool:Destroy()
	end
end

-- Donne la pizza cuite au joueur et l'équipe directement dans sa main.
-- Renvoie false si le joueur n'a ni personnage ni sac (la pizza reste alors sur le présentoir).
local function givePizzaTool(player: Player, ready: ReadyPizza): boolean
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not character and not backpack then
		return false
	end

	local tool = createPizzaTool(ready.order, ready.ticketId, player.UserId)
	if backpack then
		tool.Parent = backpack
	end
	if character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid and backpack then
			humanoid:EquipTool(tool)
		elseif tool.Parent == nil then
			tool.Parent = character
		end
	end
	return true
end

------------------------------------------------------------------------------
-- Interactions du four et des clients (toujours validées côté serveur)
------------------------------------------------------------------------------

-- Invitation « Cuisiner » : lance la cuisson de la commande suivante.
local function onCookPrompt(data: PlotData, who: Player)
	-- 1. Seul le propriétaire de cette parcelle peut utiliser son four.
	if plotsByPlayer[who] ~= data then
		return
	end

	-- 2. Le joueur doit être vivant et près du four (position venue du serveur).
	if not isPlayerNear(who, data.cookAnchor.Position, Config.OVEN_INTERACT_DISTANCE) then
		return
	end

	-- 3. Anti-spam.
	local now = os.clock()
	if now - data.lastCookAction < Config.OVEN_ACTION_COOLDOWN then
		return
	end

	-- 4. Il faut un client en attente dont la commande n'est ni en cuisson ni prête.
	local customer = findPendingCustomer(data)
	if not customer then
		return
	end

	-- 5. Cuisson acceptée : le temps vient de Config (comptoir, Four rapide).
	if not startCookingJob(data, customer.ticketId, customer.order) then
		return
	end
	data.lastCookAction = now
end

-- Invitation « Récupérer » : donne la première pizza prête au propriétaire.
local function onTakePrompt(data: PlotData, who: Player)
	if plotsByPlayer[who] ~= data then
		return
	end
	if not isPlayerNear(who, data.takeAnchor.Position, Config.OVEN_INTERACT_DISTANCE) then
		return
	end
	local now = os.clock()
	if now - data.lastTakeAction < Config.OVEN_ACTION_COOLDOWN then
		return
	end

	local ready = data.readyPizzas[1]
	if not ready then
		return
	end

	-- Une seule pizza à la fois dans les mains (il faut servir celle-ci avant d'en reprendre une).
	if findPizzaTool(who) ~= nil then
		return
	end
	if not givePizzaTool(who, ready) then
		return
	end
	table.remove(data.readyPizzas, 1)
	data.takenTickets[ready.ticketId] = true
	data.lastTakeAction = now
	refreshOven(data)
end

-- Invitation « Servir » d'un client : vérifie tout, puis lance le repas.
local function onServeRequested(data: PlotData, customer: CustomerService.Customer, who: Player)
	-- 1. Propriétaire de la parcelle, client bien en attente à sa place.
	if plotsByPlayer[who] ~= data then
		return
	end
	if not customer.alive or customer.state ~= "waiting" then
		return
	end

	-- 2. Distance entre le joueur et le client (position du client côté serveur).
	if not isPlayerNear(who, customer.root.Position, Config.SERVE_DISTANCE) then
		return
	end

	-- 3. Anti-spam.
	local now = os.clock()
	if now - data.lastServeAction < Config.SERVE_ACTION_COOLDOWN then
		return
	end

	-- 4. La pizza doit être tenue en main et correspondre exactement à la commande du client.
	local character = who.Character
	local tool = if character then character:FindFirstChildOfClass("Tool") else nil
	if not tool then
		return
	end
	if tool:GetAttribute("PizzaTicket") ~= customer.ticketId then
		return
	end
	if tool:GetAttribute("PizzaOrder") ~= customer.order.id then
		return
	end
	if tool:GetAttribute("PizzaOwner") ~= who.UserId then
		return
	end
	data.lastServeAction = now

	-- 5. Paiement calculé et retenu côté serveur ; il sera versé à la fin du repas.
	if not completeServe(data, customer) then
		return
	end
	tool:Destroy()
end

-- Fin du repas : le client paie le prix + le pourboire (décidé par le serveur).
local function onEatingFinished(data: PlotData, customer: CustomerService.Customer)
	local payment = data.payments[customer.ticketId]
	if not payment then
		return
	end
	data.payments[customer.ticketId] = nil
	if plotsByPlayer[payment.player] ~= data then
		return
	end
	addMoney(payment.player, payment.amount)
	-- Quêtes du jour (servir une pizza, encaisser) et chiffre d'affaires du classement.
	RetentionService.addProgress(payment.player, "serve", 1)
	RetentionService.addProgress(payment.player, "earn", payment.amount)
	LeaderboardService.addRevenue(payment.player, payment.amount)
	-- Prévient le client du propriétaire pour les effets de gain (texte 3D + particules).
	SaleCompleted:FireClient(
		payment.player,
		payment.amount,
		payment.price,
		payment.tip,
		payment.vip,
		customer.root.Position
	)
end

-- Le client libère sa place : "served" (repas terminé) ou "timeout" (patience écoulée).
local function onCustomerRemoved(data: PlotData, customer: CustomerService.Customer, reason: string)
	local ticketId = customer.ticketId
	data.takenTickets[ticketId] = nil
	data.waiterTickets[ticketId] = nil
	if reason == "timeout" then
		-- Client parti sans payer : on annule sa cuisson, sa pizza prête et la pizza tenue en main.
		if data.cooking and data.cooking.ticketId == ticketId then
			data.cooking = nil
		end
		for index = #data.readyPizzas, 1, -1 do
			if data.readyPizzas[index].ticketId == ticketId then
				table.remove(data.readyPizzas, index)
			end
		end
		removePizzaTool(data.owner, ticketId)
		data.payments[ticketId] = nil
		-- Client parti sans payer : la vitesse de service et la propreté de la note baissent.
		recordOutcome(data, 0)
	elseif reason == "served" then
		-- Un client qui a mangé à une table laisse ses assiettes : à débarrasser pour la propreté.
		if customer.spot.kind == "table" then
			local tableName = customer.spot.marker:GetAttribute("TableName")
			if type(tableName) == "string" then
				markTableDirty(data, tableName)
			end
		end
	end
	if plotsByPlayer[data.owner] == data then
		refreshOven(data)
	end
end

------------------------------------------------------------------------------
-- Parcelles : en donner une, en libérer une
------------------------------------------------------------------------------

-- Déconnecte les invitations, retire les employés / clients / tables sales et détruit la parcelle.
-- Sert au départ d'un joueur et à la reconstruction complète lors d'un Prestige.
local function destroyPlotRuntime(data: PlotData)
	data.cookPromptConnection:Disconnect()
	data.takePromptConnection:Disconnect()
	local dirtyNames: { string } = {}
	for tableName in data.dirtyTables do
		table.insert(dirtyNames, tableName)
	end
	for _, tableName in dirtyNames do
		clearDirtyTable(data, tableName, false)
	end
	EmployeeService.destroySession(data.employeeSession)
	CustomerService.destroySession(data.session)
	if data.model and data.model.Parent then
		data.model:Destroy()
	end
end

-- Envoie le personnage du joueur devant le four de sa parcelle (s'il en a une).
local function moveCharacterToPlot(player: Player, character: Model)
	CustomerService.setPlayerCollisionGroup(character)
	local data = plotsByPlayer[player]
	if data then
		character:PivotTo(CFrame.new(PlotBuilder.getSpawnPosition(data.center)))
	end
end

-- Donne une parcelle à un joueur et l'envoie dessus.
local function givePlot(player: Player, slot: number)
	usedSlots[slot] = true

	-- 1. On construit la parcelle et le four au niveau du joueur (et de son Prestige).
	local center = getSlotCenter(slot)
	local plot, visuals = PlotBuilder.buildPlot(player.DisplayName, "Plot_" .. player.UserId, center, makePlotUpgrades(player))
	plot.Parent = plotsFolder

	-- 2. On enregistre les données du joueur (la "vérité" du serveur).
	--    (On déclare "data" avant pour que les rappels puissent le comparer.)
	local data: PlotData
	local session = CustomerService.createSession(plot, center, {
		onCustomerSpawned = function()
			refreshOven(data)
		end,
		onServeRequested = function(customer, who)
			onServeRequested(data, customer, who)
		end,
		onEatingFinished = function(customer)
			onEatingFinished(data, customer)
		end,
		onCustomerRemoved = function(customer, reason)
			onCustomerRemoved(data, customer, reason)
		end,
	})

	-- Les clients commandent parmi les recettes débloquées par le propriétaire.
	CustomerService.setOrders(session, Config.getUnlockedOrders(getRecipes(player)))

	-- Session des employés PNJ : le Chef et le Serveur ne font qu'obéir aux rappels ci-dessous.
	local employeeSession = EmployeeService.createSession(plot, center, {
		findCookableOrder = function(): EmployeeService.CookableOrder?
			local customer = findPendingCustomer(data)
			if not customer then
				return nil
			end
			return { ticketId = customer.ticketId, order = customer.order }
		end,
		startCooking = function(ticketId: number, order: Config.Order): boolean
			return startCookingJob(data, ticketId, order)
		end,
		findDeliverable = function(): EmployeeService.DeliverableOrder?
			return findDeliverable(data)
		end,
		takeReady = function(ticketId: number): boolean
			return takeReadyForEmployee(data, ticketId)
		end,
		deliver = function(ticketId: number): boolean
			return deliverForEmployee(data, ticketId)
		end,
	})

	data = {
		owner = player,
		slot = slot,
		center = center,
		model = plot,
		signLabel = visuals.signLabel,
		cookPrompt = visuals.cookPrompt,
		takePrompt = visuals.takePrompt,
		cookAnchor = visuals.cookAnchor,
		takeAnchor = visuals.takeAnchor,
		statusLabel = visuals.statusLabel,
		cookPromptConnection = visuals.cookPrompt.Triggered:Connect(function(who: Player)
			onCookPrompt(data, who)
		end),
		takePromptConnection = visuals.takePrompt.Triggered:Connect(function(who: Player)
			onTakePrompt(data, who)
		end),
		pizzas = visuals.pizzas,
		readyPizzas = {},
		takenTickets = {},
		waiterTickets = {},
		cooking = nil,
		payments = {},
		session = session,
		employeeSession = employeeSession,
		lastCookAction = 0,
		lastTakeAction = 0,
		lastServeAction = 0,
		lastCleanAction = 0,
		dirtyTables = {},
		recentOutcomes = {},
		shiftStartedAt = os.clock(),
		ambianceScore = 0.5,
		ambianceStars = Config.getAmbianceStars(0.5),
		ambianceSignature = "",
	}
	plotsByPlayer[player] = data

	-- Employés achetés (sauvegardés) : on pose leurs PNJ sur la parcelle.
	local employees = getEmployees(player)
	EmployeeService.setEmployeeLevel(employeeSession, "chef", employees.chef)
	EmployeeService.setEmployeeLevel(employeeSession, "serveur", employees.serveur)
	EmployeeService.setSpeedMultiplier(
		employeeSession,
		Config.getPrestigeEmployeeSpeedMultiplier(getPrestige(player).perks)
	)

	-- 3. Le joueur apparaît sur sa parcelle (il y revient à chaque réapparition via onPlayerAdded).
	if player.Character then
		moveCharacterToPlot(player, player.Character)
	end

	-- 4. On met à jour les attributs et le décor : le four est prêt.
	refreshPlayer(player)
	applyAmbiance(data, true)
end

------------------------------------------------------------------------------
-- Arrivée et départ des joueurs
------------------------------------------------------------------------------

-- Appelé quand un joueur arrive dans la partie.
local function onPlayerAdded(player: Player)
	-- Sécurité : on ne prépare le joueur qu'une seule fois.
	if moneyByPlayer[player] then
		return
	end

	-- 0. Le personnage du joueur ne collisionne pas avec les clients PNJ (il peut les traverser)
	--    et revient sur sa parcelle à chaque réapparition.
	if player.Character then
		CustomerService.setPlayerCollisionGroup(player.Character)
	end
	player.CharacterAdded:Connect(function(character: Model)
		moveCharacterToPlot(player, character)
	end)

	-- 1. leaderstats : l'argent affiché dans la liste des joueurs.
	--    Le nom "leaderstats" est obligatoire pour que Roblox l'affiche.
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"

	local money = Instance.new("IntValue")
	money.Name = "Argent"
	money.Value = Config.STARTING_MONEY
	money.Parent = leaderstats
	leaderstats.Parent = player
	moneyByPlayer[player] = money

	-- 2. Charger la fiche du joueur (argent, améliorations, employés, recettes).
	--    Pendant ce temps, le HUD affiche "Préparation de ta parcelle…".
	local loadedOk, saved = PlayerStore.load(player)

	-- Le joueur est-il parti pendant le chargement ?
	if not moneyByPlayer[player] then
		if loadedOk then
			PlayerStore.release(player) -- on retire le verrou posé par le chargement
		end
		return
	end

	if loadedOk and saved then
		-- Fiche chargée : on reprend l'argent, les améliorations, les employés et les recettes.
		money.Value = saved.money
		upgradesByPlayer[player] = {
			oven = saved.upgrades.oven,
			counter = saved.upgrades.counter,
			display = saved.upgrades.display,
			ovenSpeed = saved.upgrades.ovenSpeed,
			terrace = saved.upgrades.terrace,
			tips = saved.upgrades.tips,
		}
		employeesByPlayer[player] = { chef = saved.employees.chef, serveur = saved.employees.serveur }
		recipesByPlayer[player] = copyRecipes(saved.recipes)
		prestigeByPlayer[player] = {
			rebirths = saved.prestige.rebirths,
			stars = saved.prestige.stars,
			perks = table.clone(saved.prestige.perks),
		}
		saveEnabledByPlayer[player] = true
		player:SetAttribute("SaveFailed", false)
		-- Rétention, avis et statistiques (récompense quotidienne, quêtes, réputation, classement).
		RetentionService.loadPlayer(player, saved.daily, saved.quests)
		ReviewService.loadPlayer(player, saved.reviews)
		LeaderboardService.loadPlayer(player, saved.stats)
	else
		-- Chargement impossible : le joueur peut jouer, mais sa partie ne sera pas sauvegardée.
		upgradesByPlayer[player] = { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 }
		employeesByPlayer[player] = { chef = 0, serveur = 0 }
		recipesByPlayer[player] = makeDefaultRecipes()
		prestigeByPlayer[player] = { rebirths = 0, stars = 0, perks = {} }
		saveEnabledByPlayer[player] = false
		-- Le HUD lit cet attribut pour prévenir le joueur.
		player:SetAttribute("SaveFailed", true)
		RetentionService.loadPlayer(player, nil, nil)
		ReviewService.loadPlayer(player, nil)
		LeaderboardService.loadPlayer(player, nil)
	end

	MonetizationService.loadPlayer(player)
	if not moneyByPlayer[player] then
		MonetizationService.unloadPlayer(player)
		RetentionService.unloadPlayer(player)
		ReviewService.unloadPlayer(player)
		LeaderboardService.unloadPlayer(player)
		return
	end

	-- 3. Une parcelle libre ? Sinon, le joueur attend son tour.
	local slot = findFreeSlot()
	if slot then
		givePlot(player, slot)
	else
		table.insert(waitingPlayers, player)
		refreshPlayer(player) -- OvenLevel = 0 : en attente d'une parcelle
		warn("Toutes les parcelles sont prises : " .. player.Name .. " attend son tour")
	end
end

-- Appelé quand un joueur quitte la partie.
local function onPlayerRemoving(player: Player)
	-- 1. Prendre l'instantané et le droit de sauvegarde AVANT toute attente et avant de vider les cartes.
	local snapshot = buildSnapshot(player)
	local canSave = saveEnabledByPlayer[player] == true

	-- 2. Nettoyer les données du joueur.
	MonetizationService.unloadPlayer(player)
	RetentionService.unloadPlayer(player)
	ReviewService.unloadPlayer(player)
	LeaderboardService.unloadPlayer(player)
	lastUpgradeRequest[player] = nil
	lastShopRequest[player] = nil
	lastStateRequest[player] = nil
	lastPrestigeRequest[player] = nil
	lastPerkRequest[player] = nil
	prestigeBusy[player] = nil
	moneyByPlayer[player] = nil
	upgradesByPlayer[player] = nil
	employeesByPlayer[player] = nil
	recipesByPlayer[player] = nil
	prestigeByPlayer[player] = nil
	saveEnabledByPlayer[player] = nil

	-- S'il attendait une parcelle, on le retire de la file d'attente.
	local waitingIndex = table.find(waitingPlayers, player)
	if waitingIndex then
		table.remove(waitingPlayers, waitingIndex)
	end

	local data = plotsByPlayer[player]
	if data then
		plotsByPlayer[player] = nil

		-- On déconnecte les invitations, on retire les employés, les clients et les tables sales,
		-- puis on détruit la parcelle.
		destroyPlotRuntime(data)

		-- On libère l'emplacement et on enlève la parcelle de la partie.
		usedSlots[data.slot] = nil

		-- Une place vient de se libérer : on la donne au premier joueur qui attend.
		local nextPlayer = table.remove(waitingPlayers, 1)
		if nextPlayer then
			givePlot(nextPlayer, data.slot)
		end
	end

	-- 3. Sauvegarder les données et libérer le verrou de session.
	if canSave and snapshot then
		-- On compte cette sauvegarde pour que BindToClose l'attende.
		pendingSaves += 1
		PlayerStore.save(player, snapshot, true)
		pendingSaves -= 1
	end
end

------------------------------------------------------------------------------
-- Prestige / Rebirth : « Ouvrir une nouvelle franchise »
------------------------------------------------------------------------------

-- Sauvegarde immédiate (rétention, prestige, perks).
local function savePlayerNow(player: Player): boolean
	local snapshot = buildSnapshot(player)
	return snapshot ~= nil and PlayerStore.save(player, snapshot, false)
end

-- Prérequis de prestige, dans l'ordre d'affichage du panneau client.
local PRESTIGE_REQUIREMENT_LIST: { { id: string, label: string, target: number } } = {
	{ id = "oven", label = "Four", target = Config.Prestige.REQUIREMENTS.oven },
	{ id = "counter", label = "Comptoir", target = Config.Prestige.REQUIREMENTS.counter },
	{ id = "display", label = "Présentoir", target = Config.Prestige.REQUIREMENTS.display },
	{ id = "ovenSpeed", label = "Vitesse de cuisson", target = Config.Prestige.REQUIREMENTS.ovenSpeed },
	{ id = "terrace", label = "Terrasse", target = Config.Prestige.REQUIREMENTS.terrace },
	{ id = "tips", label = "Pourboires", target = Config.Prestige.REQUIREMENTS.tips },
}

-- Toutes les améliorations clés sont-elles au niveau requis ?
local function upgradesReadyForPrestige(player: Player): boolean
	local upgrades = getUpgrades(player)
	for _, req in PRESTIGE_REQUIREMENT_LIST do
		if getUpgradeLevel(upgrades, req.id) < req.target then
			return false
		end
	end
	return true
end

-- Envoie au client l'état essentiel du prestige. Le client recalcule l'affichage des
-- prérequis à partir de ses attributs (toujours à jour) ; le serveur reste seul juge.
local function sendPrestigeState(player: Player)
	local money = moneyByPlayer[player]
	if not money then
		return
	end
	local prestige = getPrestige(player)
	local rebirths = prestige.rebirths
	local maxed = rebirths >= Config.Prestige.MAX_REBIRTHS
	local cost = Config.getPrestigeCost(rebirths)
	PrestigeUpdate:FireClient(player, {
		ok = true,
		rebirths = rebirths,
		stars = prestige.stars,
		maxRebirths = Config.Prestige.MAX_REBIRTHS,
		cost = cost,
		canPrestige = not maxed and upgradesReadyForPrestige(player) and money.Value >= cost,
		maxed = maxed,
	})
end

-- Refuse une demande de prestige et prévient le client (le panneau se débloque).
local function refusePrestige(player: Player, reason: string): boolean
	PrestigeUpdate:FireClient(player, { ok = false, reason = reason })
	return false
end

-- Ouvre une nouvelle franchise : validation complète côté serveur, remise à zéro de la
-- pizzeria, conservation du prestige, reconstruction par PlotBuilder et sauvegarde immédiate.
-- En cas d'échec de la reconstruction, l'état d'avant est restauré (aucun Rebirth perdu).
local function performPrestige(player: Player, data: PlotData): boolean
	if prestigeBusy[player] then
		return false
	end
	local money = moneyByPlayer[player]
	if not money then
		return false
	end
	local prestige = getPrestige(player)
	local rebirths = prestige.rebirths
	if rebirths >= Config.Prestige.MAX_REBIRTHS then
		return refusePrestige(player, "Prestige maximum atteint : ta franchise est au sommet !")
	end
	if not upgradesReadyForPrestige(player) then
		return refusePrestige(player, "Toutes les améliorations clés doivent être au niveau maximum.")
	end
	local cost = Config.getPrestigeCost(rebirths)
	if money.Value < cost then
		return refusePrestige(
			player,
			string.format("Il manque %s € pour ouvrir une nouvelle franchise.", Config.formatMoney(cost - money.Value))
		)
	end
	if not isPlayerNear(player, data.center, Config.Prestige.REQUEST_DISTANCE) then
		return refusePrestige(player, "Reste près de ta pizzeria pour ouvrir une nouvelle franchise.")
	end
	local now = os.clock()
	local last = lastPrestigeRequest[player]
	if last and now - last < Config.Prestige.COOLDOWN_SECONDS then
		return refusePrestige(player, "Patiente un instant avant de réessayer.")
	end
	prestigeBusy[player] = true
	lastPrestigeRequest[player] = now

	-- 0. On garde l'état d'avant pour pouvoir tout remettre en place si la reconstruction échoue.
	local oldMoney = money.Value
	local oldUpgrades = getUpgrades(player)
	local oldEmployees = getEmployees(player)
	local oldRecipes = getRecipes(player)
	local oldStars = prestige.stars
	local starsEarned = Config.getPrestigeStarsReward(rebirths)

	-- 1. Récompenses permanentes : Rebirth +1 et Jetons Étoile.
	prestige.rebirths = rebirths + 1
	prestige.stars = math.min(Config.Prestige.MAX_STARS, oldStars + starsEarned)

	-- 2. Réinitialisation de la pizzeria actuelle : cash, améliorations, recettes, employés.
	money.Value = math.min(Config.MAX_MONEY, Config.getPrestigeStartCash(prestige.perks))
	upgradesByPlayer[player] = { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 }
	employeesByPlayer[player] = { chef = 0, serveur = 0 }
	recipesByPlayer[player] = makeDefaultRecipes()

	-- 3. On retire les pizzas tenues en main, on détruit l'ancienne parcelle et on reconstruit tout.
	local slot = data.slot
	local ok, err = pcall(function()
		while true do
			local tool = findPizzaTool(player)
			if not tool then
				break
			end
			tool:Destroy()
		end
		plotsByPlayer[player] = nil
		destroyPlotRuntime(data)
		givePlot(player, slot)
	end)

	if not ok then
		warn(string.format("Erreur pendant le prestige de %s : %s", player.Name, tostring(err)))
		-- Retour à l'état d'avant : aucun Rebirth, Jeton ou achat n'est perdu.
		prestige.rebirths = rebirths
		prestige.stars = oldStars
		money.Value = oldMoney
		upgradesByPlayer[player] = oldUpgrades
		employeesByPlayer[player] = oldEmployees
		recipesByPlayer[player] = oldRecipes
		if plotsByPlayer[player] == nil then
			local retryOk = pcall(givePlot, player, slot)
			if not retryOk then
				usedSlots[slot] = nil
			end
		end
		prestigeBusy[player] = nil
		sendPrestigeState(player)
		return refusePrestige(player, "L'ouverture de la franchise a échoué. Ta pizzeria est conservée, réessaie dans un instant.")
	end

	prestigeBusy[player] = nil
	local newData = plotsByPlayer[player]

	-- 4. Célébration côté client + état du panneau Prestige.
	sendPrestigeState(player)
	PrestigeCelebration:FireClient(player, {
		rebirths = prestige.rebirths,
		stars = prestige.stars,
		starsEarned = starsEarned,
		multiplier = Config.getPrestigeRevenueMultiplier(prestige.rebirths),
		startCash = money.Value,
		plotCenter = if newData then newData.center else data.center,
	})

	-- 5. Sauvegarde immédiate dans le DataStore.
	if saveEnabledByPlayer[player] == true then
		if not savePlayerNow(player) then
			warn(string.format("Prestige de %s non sauvegardé tout de suite", player.Name))
		end
	end
	return true
end

-- Achète un perk permanent avec les Jetons Étoile (validation serveur complète).
local function buyPrestigePerk(player: Player, perkId: string): boolean
	local prestige = getPrestige(player)
	local def = Config.getPrestigePerk(perkId)
	if not def then
		return false
	end
	local level = Config.getPrestigePerkLevel(prestige.perks, perkId)
	if level >= def.maxLevel then
		return false
	end
	local cost = Config.getPrestigePerkCost(perkId, level)
	if cost == math.huge or prestige.stars < cost then
		return false
	end
	prestige.stars -= cost
	prestige.perks[perkId] = level + 1

	-- Effets immédiats : vitesse des employés, skin d'enseigne, ambiance (déco).
	local data = plotsByPlayer[player]
	if data then
		EmployeeService.setSpeedMultiplier(
			data.employeeSession,
			Config.getPrestigeEmployeeSpeedMultiplier(prestige.perks)
		)
	end
	refreshPlayer(player)
	if data then
		applyAmbiance(data, true)
	end
	sendPrestigeState(player)
	if saveEnabledByPlayer[player] == true then
		savePlayerNow(player)
	end
	return true
end

------------------------------------------------------------------------------
-- Achat d'une amélioration (demandé par le client, décidé par le serveur)
------------------------------------------------------------------------------

RequestUpgrade.OnServerEvent:Connect(function(player: Player, id: any)
	-- 1. Ce joueur a-t-il une parcelle ?
	local data = plotsByPlayer[player]
	if not data then
		return
	end

	-- 2. Argument : une chaîne, et un identifiant connu.
	if typeof(id) ~= "string" then
		return
	end
	local maxLevel = getMaxLevel(id)
	if not maxLevel then
		return
	end

	-- 3. Anti-spam : une seule demande toutes les 0,2 seconde.
	local now = os.clock()
	local last = lastUpgradeRequest[player]
	if last and now - last < UPGRADE_COOLDOWN then
		return
	end
	lastUpgradeRequest[player] = now

	-- 4. Le joueur doit rester près de sa parcelle pour acheter.
	if not isPlayerNear(player, data.center, Config.MAX_UPGRADE_DISTANCE) then
		return
	end

	-- 5. Le serveur vérifie le niveau maximal et calcule le prix lui-même.
	local upgrades = getUpgrades(player)
	local level = getUpgradeLevel(upgrades, id)
	if level >= maxLevel then
		return
	end
	local price: number = getUpgradePrice(id, level)
	local money = moneyByPlayer[player]
	if not money then
		return
	end

	-- 5. Le joueur a-t-il assez d'argent ?
	if money.Value < price then
		return
	end

	-- 6. Achat accepté : on retire l'argent et on améliore l'axe choisi.
	money.Value -= price
	setUpgradeLevel(upgrades, id, level + 1)
	-- Terrasse : on construit la nouvelle table et on ajoute sa place pour les clients.
	if id == "terrace" then
		local data = plotsByPlayer[player]
		if data then
			applyTerraceLevel(data, upgrades.terrace)
		end
	end
	refreshPlayer(player)
	-- La déco change avec les améliorations : on recalcule l'ambiance et les prérequis de prestige.
	applyAmbiance(data)
	sendPrestigeState(player)
	-- Quête du jour « Acheter des améliorations ».
	RetentionService.addProgress(player, "upgrade", 1)
end)

------------------------------------------------------------------------------
-- Déblocage d'une recette ou achat / amélioration d'un employé
------------------------------------------------------------------------------

RequestUnlock.OnServerEvent:Connect(function(player: Player, kind: any, id: any)
	-- 1. Parcelle possédée et arguments valides (deux chaînes).
	local data = plotsByPlayer[player]
	if not data then
		return
	end
	if type(kind) ~= "string" or type(id) ~= "string" then
		return
	end
	local money = moneyByPlayer[player]
	if not money then
		return
	end

	-- 2. Anti-spam : une seule demande toutes les 0,2 seconde (même délai que les améliorations).
	local now = os.clock()
	local last = lastShopRequest[player]
	if last and now - last < UPGRADE_COOLDOWN then
		return
	end
	lastShopRequest[player] = now

	-- 2b. Le joueur doit rester près de sa parcelle pour acheter.
	if not isPlayerNear(player, data.center, Config.MAX_UPGRADE_DISTANCE) then
		return
	end

	if kind == "recipe" then
		-- 3a. Recette : identifiant connu, pas déjà débloquée, prix serveur, argent suffisant.
		local recipe = Config.getRecipe(id)
		if not recipe or recipe.unlockCost <= 0 then
			return
		end
		local recipes = getRecipes(player)
		if recipes[id] == true then
			return
		end
		if money.Value < recipe.unlockCost then
			return
		end
		money.Value -= recipe.unlockCost
		recipes[id] = true
		-- Les prochains clients pourront commander ce plat.
		CustomerService.setOrders(data.session, Config.getUnlockedOrders(recipes))
		refreshPlayer(player)
		-- Nouvelle recette = nouvelle déco : on recalcule l'ambiance.
		applyAmbiance(data)
		return
	end

	if kind == "employee" then
		-- 3b. Employé : identifiant connu, niveau < max, prix serveur, argent suffisant.
		local def = Config.getEmployee(id)
		if not def then
			return
		end
		local employees = getEmployees(player)
		local level = getEmployeeLevel(employees, id)
		if level >= def.maxLevel then
			return
		end
		local price = Config.getEmployeeUpgradeCost(id, level)
		if money.Value < price then
			return
		end
		money.Value -= price
		setEmployeeLevel(employees, id, level + 1)
		EmployeeService.setEmployeeLevel(data.employeeSession, id, level + 1)
		refreshPlayer(player)
		return
	end
end)

------------------------------------------------------------------------------
-- Prestige : réception des demandes du client (le serveur décide de tout)
------------------------------------------------------------------------------

RequestPrestige.OnServerEvent:Connect(function(player: Player)
	if prestigeBusy[player] then
		return
	end
	local data = plotsByPlayer[player]
	if not data then
		return refusePrestige(player, "Attends d'avoir ta pizzeria pour ouvrir une franchise.")
	end
	performPrestige(player, data)
end)

RequestPrestigePerk.OnServerEvent:Connect(function(player: Player, perkId: any)
	if typeof(perkId) ~= "string" then
		return
	end
	if not moneyByPlayer[player] then
		return
	end
	local now = os.clock()
	local last = lastPerkRequest[player]
	if last and now - last < Config.Prestige.PERK_COOLDOWN_SECONDS then
		return
	end
	lastPerkRequest[player] = now
	local bought = false
	local ok, err = pcall(function()
		bought = buyPrestigePerk(player, perkId)
	end)
	if not ok then
		warn(string.format("Achat de perk impossible pour %s : %s", player.Name, tostring(err)))
	end
	if not ok or not bought then
		PrestigeUpdate:FireClient(player, {
			ok = false,
			reason = "Achat de perk impossible : vérifie tes Jetons Étoile et le niveau du perk.",
		})
	end
end)

------------------------------------------------------------------------------
-- Cuisson : chaque four prépare la commande demandée par le ProximityPrompt
------------------------------------------------------------------------------

-- Un tic = Config.PRODUCTION_TICK (0,1 s) = un dixième de seconde de cuisson.
task.spawn(function()
	while true do
		task.wait(Config.PRODUCTION_TICK)

		for _, data in plotsByPlayer do
			local job = data.cooking
			if job then
				job.remainingTenths -= 1
				if job.remainingTenths <= 0 then
					-- Pizza cuite : elle rejoint le présentoir, prête à être récupérée.
					job.remainingTenths = 0
					data.cooking = nil
					table.insert(data.readyPizzas, { ticketId = job.ticketId, order = job.order })
					if plotsByPlayer[data.owner] == data then
						refreshOven(data)
					end
				else
					-- Le bandeau du four affiche le temps restant.
					local text =
						string.format("Cuisson : %s · %s", job.order.name, Config.formatInterval(job.remainingTenths))
					if data.statusLabel.Text ~= text then
						data.statusLabel.Text = text
					end
				end
			end
		end
	end
end)

------------------------------------------------------------------------------
-- Entretien des parcelles : tables sales et ambiance
------------------------------------------------------------------------------

-- Chaque seconde : on débarrasse les tables laissées trop longtemps et on rafraîchit
-- l'ambiance (fin du rush d'ouverture, changement d'événement, décor).
task.spawn(function()
	while true do
		task.wait(1)
		local now = os.clock()
		for _, data in plotsByPlayer do
			if plotsByPlayer[data.owner] == data then
				local expired: { string } = {}
				for tableName, dirty in data.dirtyTables do
					if now >= dirty.cleanAt then
						table.insert(expired, tableName)
					end
				end
				for _, tableName in expired do
					clearDirtyTable(data, tableName, true)
				end
				applyAmbiance(data)
			end
		end
	end
end)

------------------------------------------------------------------------------
-- Sauvegarde automatique et arrêt du serveur
------------------------------------------------------------------------------

-- Toutes les 90 secondes, on sauvegarde les joueurs présents (pour perdre peu en cas de plantage).
task.spawn(function()
	while true do
		task.wait(AUTOSAVE_INTERVAL)

		-- 1. Construire d'abord la liste des instantanés à sauvegarder.
		type SaveItem = { player: Player, data: Snapshot }
		local toSave: { SaveItem } = {}
		for player in moneyByPlayer do
			if saveEnabledByPlayer[player] == true then
				local snapshot = buildSnapshot(player)
				if snapshot then
					table.insert(toSave, { player = player, data = snapshot })
				end
			end
		end

		-- 2. Sauvegarder chaque instantané (sans parcourir une table qui peut changer pendant l'attente).
		for _, item in toSave do
			PlayerStore.save(item.player, item.data, false)
		end
	end
end)

-- Quand le serveur s'arrête, on sauvegarde tous les joueurs encore présents.
game:BindToClose(function()
	-- 1. Prendre tout de suite l'instantané de chaque joueur à sauvegarder.
	type SaveItem = { player: Player, data: Snapshot }
	local toSave: { SaveItem } = {}
	for player in moneyByPlayer do
		if saveEnabledByPlayer[player] == true then
			local snapshot = buildSnapshot(player)
			if snapshot then
				table.insert(toSave, { player = player, data = snapshot })
				saveEnabledByPlayer[player] = nil -- déjà pris en charge : PlayerRemoving n'a pas à recommencer
			end
		end
	end

	-- 2. Sauvegarder en parallèle, puis attendre la fin (30 secondes maximum au total).
	local remaining = #toSave
	for _, item in toSave do
		task.spawn(function()
			local ok, err = pcall(function()
				PlayerStore.save(item.player, item.data, true)
			end)
			if not ok then
				warn(string.format("Sauvegarde impossible pour %s : %s", item.player.Name, tostring(err)))
			end
			remaining -= 1
		end)
	end

	-- 3. Attendre aussi les sauvegardes lancées par onPlayerRemoving
	--    (par exemple quand le dernier joueur vient de partir).
	while remaining > 0 or pendingSaves > 0 do
		task.wait()
	end
end)

------------------------------------------------------------------------------
-- Événements dynamiques : Rush du Midi et Critique Culinaire
------------------------------------------------------------------------------

EventService.init({
	getActivePlayers = function(): { Player }
		local list: { Player } = {}
		for player in plotsByPlayer do
			table.insert(list, player)
		end
		return list
	end,
	spawnCritic = function(player: Player): boolean
		local data = plotsByPlayer[player]
		if not data then
			return false
		end
		return CustomerService.spawnCritic(data.session) ~= nil
	end,
})

------------------------------------------------------------------------------
-- Rétention, avis et classement du serveur
------------------------------------------------------------------------------

-- (savePlayerNow est définie plus haut, avec le module Prestige.)
RetentionService.init({
	addMoney = function(player: Player, amount: number)
		addMoney(player, amount)
	end,
	savePlayer = savePlayerNow,
})

ReviewService.init({
	getPosition = getCharacterPosition,
	findPlotOwnerAt = function(position: Vector3): Player?
		local halfSize = Config.PLOT_SIZE / 2
		for owner, data in plotsByPlayer do
			local center = data.center
			if math.abs(position.X - center.X) <= halfSize and math.abs(position.Z - center.Z) <= halfSize then
				return owner
			end
		end
		return nil
	end,
	addRating = function(owner: Player, stars: number): boolean
		return LeaderboardService.addRating(owner, stars)
	end,
	addQuestProgress = function(visitor: Player, kind: string, amount: number)
		RetentionService.addProgress(visitor, kind, amount)
	end,
	getReputation = function(owner: Player)
		return LeaderboardService.getReputationInfo(owner)
	end,
	savePlayer = function(visitor: Player)
		savePlayerNow(visitor)
	end,
})

LeaderboardService.init({
	getEntries = function(): { LeaderboardService.Entry }
		local list: { LeaderboardService.Entry } = {}
		for owner in plotsByPlayer do
			local stats = LeaderboardService.getStatsData(owner)
			table.insert(list, {
				name = owner.DisplayName,
				revenue = stats.revenue,
				ratingSum = stats.ratingSum,
				ratingCount = stats.ratingCount,
				rebirths = getPrestige(owner).rebirths,
				ambianceScore = LeaderboardService.getAmbianceScore(owner),
			})
		end
		return list
	end,
})

-- Le client demande l'état complet à son arrivée (rétention, avis, classement).
RequestRetentionState.OnServerEvent:Connect(function(player: Player)
	if not moneyByPlayer[player] then
		return
	end
	local now = os.clock()
	local last = lastStateRequest[player]
	if last and now - last < STATE_REQUEST_COOLDOWN then
		return
	end
	lastStateRequest[player] = now
	RetentionService.sendState(player)
	ReviewService.sendState(player)
	LeaderboardService.sendToClient(player)
	sendPrestigeState(player)
end)

------------------------------------------------------------------------------
-- Démarrage : on branche les événements des joueurs
------------------------------------------------------------------------------

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

-- Des joueurs peuvent déjà être présents quand le script démarre.
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

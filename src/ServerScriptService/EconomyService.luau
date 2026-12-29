--!strict
--[[
	EconomyService (module serveur)
	Argent et achats du joueur :
	- chargement / déchargement de la fiche (leaderstats, PlayerStore, rétention, avis, classement, monétisation) ;
	- attributs du joueur et décor de la parcelle (refreshPlayer) ;
	- achats d'améliorations (RequestUpgrade) et de recettes / employés (RequestUnlock), décidés par le serveur ;
	- branchement de MonetizationService (packs de cash, sauvegarde immédiate).

	Tous les handlers passent par NetworkRouter : validation stricte des arguments, anti-spam et
	verrou « economy » partagé avec PrestigeService (aucun achat ne s'entrelace avec un Prestige).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

-- Tous les require() sont regroupés ici, avant les RemoteEvents.
local Config = require(Shared:WaitForChild("Config"))
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local PlotBuilder = require(script.Parent:WaitForChild("PlotBuilder"))
local PlayerStore = require(script.Parent:WaitForChild("PlayerStore"))
local MonetizationService = require(script.Parent:WaitForChild("MonetizationService"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local EmployeeService = require(script.Parent:WaitForChild("EmployeeService"))
local RetentionService = require(script.Parent:WaitForChild("RetentionService"))
local ReviewService = require(script.Parent:WaitForChild("ReviewService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local NetworkRouter = require(script.Parent:WaitForChild("NetworkRouter"))
local OvenService = require(script.Parent:WaitForChild("OvenService"))
local SaveService = require(script.Parent:WaitForChild("SaveService"))
local ConstructionSlotRules = require(script.Parent:WaitForChild("ConstructionSlotRules"))

local RequestUpgrade = Remotes:WaitForChild("RequestUpgrade") :: RemoteEvent
local RequestUnlock = Remotes:WaitForChild("RequestUnlock") :: RemoteEvent

-- Rappels fournis par le bootstrap pour éviter les dépendances circulaires.
export type Hooks = {
	sendPrestigeState: (player: Player) -> (),
	applyTerraceLevel: (data: GameState.PlotData, terraceLevel: number) -> (),
	applyAmbiance: (data: GameState.PlotData, force: boolean?) -> (),
}

local EconomyService = {}

local hooks: Hooks = {
	sendPrestigeState = function(_player: Player) end,
	applyTerraceLevel = function(_data: GameState.PlotData, _terraceLevel: number) end,
	applyAmbiance = function(_data: GameState.PlotData, _force: boolean?) end,
}
local started = false

-- Prix utilisable : un nombre fini et positif (garde-fou contre une Config aberrante).
local function isUsablePrice(price: number): boolean
	return price == price and price >= 0 and price ~= math.huge
end

------------------------------------------------------------------------------
-- Fiche du joueur : chargement, déchargement, attributs
------------------------------------------------------------------------------

-- Message affiché au joueur quand sa fiche est encore tenue par une autre session.
local function formatLockMessage(secondsRemaining: number?): string
	local seconds = secondsRemaining or 0
	if seconds < 60 then
		return "Ta sauvegarde est encore utilisée par une autre partie. Réessaie dans moins d'une minute."
	end
	local minutes = math.ceil(seconds / 60)
	local unit = if minutes <= 1 then "minute" else "minutes"
	return string.format(
		"Ta sauvegarde est encore utilisée par une autre partie. Réessaie dans environ %d %s.",
		minutes,
		unit
	)
end

-- Crée leaderstats + Argent, charge la fiche et les services liés (rétention, avis, classement, monétisation).
-- Peut céder le pas (DataStore) : renvoie false si le joueur est parti pendant le chargement.
-- Si la fiche est encore verrouillée par une autre session après l'attente, le joueur est expulsé
-- avec un message clair, sans charger de fiche ni autoriser la moindre sauvegarde par défaut.
function EconomyService.loadProfile(player: Player): boolean
	-- 1. leaderstats : l'argent affiché dans la liste des joueurs.
	--    Le nom "leaderstats" est obligatoire pour que Roblox l'affiche.
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"

	local money = Instance.new("IntValue")
	money.Name = "Argent"
	money.Value = Config.STARTING_MONEY
	money.Parent = leaderstats
	leaderstats.Parent = player
	GameState.moneyByPlayer[player] = money

	-- 2. Charger la fiche du joueur (argent, améliorations, employés, recettes).
	--    Pendant ce temps, le HUD affiche "Préparation de ta parcelle…".
	--    Le chargement peut attendre (30 s au plus) si la fiche est encore verrouillée.
	--    Le rappel indique au chargement que le joueur est parti s'il n'a plus d'état en jeu.
	local loadedOk, saved, reason, secondsRemaining = PlayerStore.load(player, function()
		return GameState.moneyByPlayer[player] == nil
	end)

	-- Le joueur est-il parti pendant le chargement (ou l'attente) ?
	if not GameState.moneyByPlayer[player] then
		if loadedOk then
			PlayerStore.release(player) -- on retire le verrou posé par le chargement
		end
		return false
	end

	-- Fiche encore verrouillée par une autre session après l'attente : on refuse la connexion.
	-- Aucune fiche chargée et saveEnabledByPlayer reste faux : au départ du joueur (expulsion),
	-- PlayerService ne sauvegarde rien et PlayerStore n'a créé aucune session. Les vraies données
	-- ne peuvent donc jamais être écrasées par des valeurs par défaut.
	if not loadedOk and reason == "lock" then
		GameState.saveEnabledByPlayer[player] = false
		player:Kick(formatLockMessage(secondsRemaining))
		return false
	end

	-- Sauvegarde de secours impossible ou fiche d'une version plus récente : on refuse la
	-- connexion sans charger de fiche par défaut (aucune donnée n'est modifiée).
	if not loadedOk and (reason == "backup" or reason == "schema") then
		GameState.saveEnabledByPlayer[player] = false
		local message: string
		if reason == "backup" then
			message = "Ta sauvegarde n'a pas pu être sécurisée avant la mise à jour. "
				.. "Aucune donnée n'a été modifiée. Réessaie dans un instant."
		else
			message =
				"Ta sauvegarde a été créée par une version plus récente du jeu. Reconnecte-toi après la mise à jour."
		end
		player:Kick(message)
		return false
	end

	if loadedOk and saved then
		-- Fiche chargée : on reprend l'argent, les améliorations, les employés et les recettes.
		money.Value = saved.money
		GameState.upgradesByPlayer[player] = {
			oven = saved.upgrades.oven,
			counter = saved.upgrades.counter,
			display = saved.upgrades.display,
			ovenSpeed = saved.upgrades.ovenSpeed,
			terrace = saved.upgrades.terrace,
			tips = saved.upgrades.tips,
		}
		GameState.employeesByPlayer[player] = { chef = saved.employees.chef, serveur = saved.employees.serveur }
		GameState.recipesByPlayer[player] = GameState.copyRecipes(saved.recipes)
		GameState.prestigeByPlayer[player] = {
			rebirths = saved.prestige.rebirths,
			stars = saved.prestige.stars,
			perks = table.clone(saved.prestige.perks),
		}
		GameState.saveEnabledByPlayer[player] = true
		GameState.constructionsByPlayer[player] = GameState.copyConstructions(saved.constructions)
		GameState.zonesByPlayer[player] = GameState.copyZones(saved.zones)
		GameState.startupByPlayer[player] = GameState.copyStartup(saved.startup)
		player:SetAttribute("SaveFailed", false)
		-- Rétention, avis et statistiques (récompense quotidienne, quêtes, réputation, classement).
		RetentionService.loadPlayer(player, saved.daily, saved.quests)
		ReviewService.loadPlayer(player, saved.reviews)
		LeaderboardService.loadPlayer(player, saved.stats)
	else
		-- Chargement impossible : le joueur peut jouer, mais sa partie ne sera pas sauvegardée.
		GameState.upgradesByPlayer[player] =
			{ oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 }
		GameState.employeesByPlayer[player] = { chef = 0, serveur = 0 }
		GameState.recipesByPlayer[player] = GameState.makeDefaultRecipes()
		GameState.prestigeByPlayer[player] = { rebirths = 0, stars = 0, perks = {} }
		GameState.constructionsByPlayer[player] = GameState.makeDefaultConstructions()
		GameState.zonesByPlayer[player] = GameState.makeDefaultZones()
		-- Repli sans sauvegarde (panne DataStore) : on garde le restaurant complet de l'ancien
		-- jeu plutôt que d'enfermer le joueur dans un chantier dont la progression serait perdue.
		GameState.startupByPlayer[player] = {
			completed = Config.Startup.createCompleted(),
			legacy = true,
			spots = {},
		}
		GameState.saveEnabledByPlayer[player] = false
		-- Le HUD lit cet attribut pour prévenir le joueur.
		player:SetAttribute("SaveFailed", true)
		RetentionService.loadPlayer(player, nil, nil)
		ReviewService.loadPlayer(player, nil)
		LeaderboardService.loadPlayer(player, nil)
	end

	MonetizationService.loadPlayer(player)
	if not GameState.moneyByPlayer[player] then
		MonetizationService.unloadPlayer(player)
		RetentionService.unloadPlayer(player)
		ReviewService.unloadPlayer(player)
		LeaderboardService.unloadPlayer(player)
		return false
	end

	return true
end

-- Décharge les services liés et efface l'état du joueur (après l'instantané de départ).
function EconomyService.unloadProfile(player: Player)
	MonetizationService.unloadPlayer(player)
	RetentionService.unloadPlayer(player)
	ReviewService.unloadPlayer(player)
	LeaderboardService.unloadPlayer(player)
	GameState.moneyByPlayer[player] = nil
	GameState.upgradesByPlayer[player] = nil
	GameState.employeesByPlayer[player] = nil
	GameState.recipesByPlayer[player] = nil
	GameState.prestigeByPlayer[player] = nil
	GameState.constructionsByPlayer[player] = nil
	GameState.zonesByPlayer[player] = nil
	GameState.startupByPlayer[player] = nil
	GameState.saveEnabledByPlayer[player] = nil
end

-- Attributs du guide de démarrage, lus par le HUD et le guide visuel.
-- Actif uniquement sur une parcelle "startup" dont le service n'est pas encore ouvert : le
-- joueur découvre ses emplacements et construit le four, le comptoir et le présentoir
-- gratuits. Un ancien joueur (legacy), un joueur en file d'attente ou un restaurant ouvert
-- gardent les messages habituels.
local function setStartupAttributes(player: Player)
	local state = GameState.getStartup(player)
	local data = GameState.plotsByPlayer[player]
	player:SetAttribute("StartupStep", 0)
	player:SetAttribute("StartupTotal", 0)
	if state.legacy == true or data == nil or data.plotKind ~= "startup" or data.restaurantOpen == true then
		player:SetAttribute("StartupActive", false)
		player:SetAttribute("StartupContract", "")
		player:SetAttribute("StartupTitle", "")
		player:SetAttribute("StartupText", "")
		return
	end
	player:SetAttribute("StartupActive", true)
	player:SetAttribute("StartupContract", "slots")
	player:SetAttribute("StartupTitle", "Terrain vide")
	player:SetAttribute(
		"StartupText",
		"Marche sur un emplacement lumineux pour le débloquer. Le four, le comptoir et le présentoir sont gratuits."
	)
end

-- Écrit tous les attributs du joueur et met à jour le décor de sa parcelle.
-- Ne fait rien si le joueur n'est pas (ou plus) chargé.
function EconomyService.refreshPlayer(player: Player)
	if not GameState.moneyByPlayer[player] then
		return
	end

	-- Recettes débloquées : attributs toujours posés (même sans parcelle) pour la boutique.
	local recipes = GameState.getRecipes(player)
	for _, recipeId in Config.RECIPE_IDS do
		player:SetAttribute("Recipe_" .. recipeId, recipes[recipeId] == true)
	end

	-- Prestige : attributs toujours posés (lus par le HUD, le panneau Prestige et les cosmétiques).
	local prestige = GameState.getPrestige(player)
	player:SetAttribute("Rebirths", prestige.rebirths)
	player:SetAttribute("PrestigeStars", prestige.stars)
	player:SetAttribute(
		"PrestigeMultiplier",
		math.floor(Config.getPrestigeRevenueMultiplier(prestige.rebirths) * 100 + 0.5)
	)
	for _, perkId in Config.PRESTIGE_PERK_IDS do
		player:SetAttribute("Perk_" .. perkId, Config.getPrestigePerkLevel(prestige.perks, perkId))
	end
	setStartupAttributes(player)

	-- Constructions possédées (lus par le guide et la boutique) et état du restaurant.
	local ownedForAttributes = GameState.getConstructions(player)
	for _, def in Config.Constructions.LIST do
		player:SetAttribute("Built_" .. def.id, ownedForAttributes[def.id] == true)
	end
	local plotForAttributes = GameState.plotsByPlayer[player]
	player:SetAttribute("RestaurantOpen", plotForAttributes ~= nil and plotForAttributes.restaurantOpen == true)

	local data = GameState.plotsByPlayer[player]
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

	if data.restaurantOpen ~= true then
		-- Terrain vide : le service n'est pas encore ouvert (four + comptoir + présentoir
		-- requis). Les niveaux restent à 0 (boutique d'améliorations fermée, guide de
		-- démarrage actif) et aucun état de four n'est poussé.
		player:SetAttribute("OvenLevel", 0)
		player:SetAttribute("CounterLevel", 0)
		player:SetAttribute("DisplayLevel", 0)
		player:SetAttribute("OvenSpeedLevel", 0)
		player:SetAttribute("TerraceLevel", 0)
		player:SetAttribute("TipsLevel", 0)
		local employees = GameState.getEmployees(player)
		player:SetAttribute("Employee_chef", employees.chef)
		player:SetAttribute("Employee_serveur", employees.serveur)
		player:SetAttribute("ReadyPizzas", 0)
		player:SetAttribute("PendingOrders", 0)
		player:SetAttribute("VipOrders", 0)
		player:SetAttribute("Cooking", "")
		return
	end

	local upgrades = GameState.getUpgrades(player)
	player:SetAttribute("OvenLevel", upgrades.oven)
	player:SetAttribute("CounterLevel", upgrades.counter)
	player:SetAttribute("DisplayLevel", upgrades.display)
	player:SetAttribute("OvenSpeedLevel", upgrades.ovenSpeed)
	-- Terrasse : sur un terrain vide, l'amélioration n'est proposée qu'une fois la terrasse
	-- construite (sinon le HUD afficherait un achat systématiquement refusé par le serveur).
	local terraceLevel = upgrades.terrace
	if data.plotKind == "startup" and ownedForAttributes.terrace ~= true then
		terraceLevel = 0
	end
	player:SetAttribute("TerraceLevel", terraceLevel)
	player:SetAttribute("TipsLevel", upgrades.tips)
	local employees = GameState.getEmployees(player)
	player:SetAttribute("Employee_chef", employees.chef)
	player:SetAttribute("Employee_serveur", employees.serveur)
	-- Enseigne : skin de Prestige (dorée / néon) et numéro de franchise.
	if data.plotKind == "legacy" then
		-- Enseigne et paliers visuels du four de l'ancien jeu (parcelle legacy uniquement :
		-- le four du chantier est un modèle du catalogue, sans paliers legacy).
		local ovenModel = data.model:FindFirstChild("Oven")
		if ovenModel then
			ovenModel:SetAttribute("SignSkin", Config.getPrestigeSignSkin(prestige.perks))
			ovenModel:SetAttribute("Rebirths", prestige.rebirths)
		end
		PlotBuilder.updateOvenLook(data.model, data.center, upgrades.oven)
		if data.signLabel then
			data.signLabel.Text = PlotBuilder.makeSignText(player.DisplayName, GameState.makePlotUpgrades(player))
		end
	end
	OvenService.refreshOven(data)
end

------------------------------------------------------------------------------
-- Achat d'une amélioration (demandé par le client, décidé par le serveur)
------------------------------------------------------------------------------

local function handleUpgradeRequest(player: Player, id: string)
	-- 1. Ce joueur a-t-il une parcelle ? Sur un terrain vide (startup), chaque amélioration
	--    exige l'équipement construit correspondant (règles pures ConstructionSlotRules) ;
	--    un ancien joueur (legacy) garde toutes ses améliorations.

	local data = GameState.plotsByPlayer[player]
	if not data then
		return
	end
	if data.plotKind == "startup" then
		if ConstructionSlotRules.checkUpgrade(id, GameState.getConstructions(player)) ~= nil then
			return
		end
	end

	-- 2. Identifiant connu (déjà validé par NetworkRouter) et niveau maximal.
	local maxLevel = GameState.getMaxLevel(id)
	if not maxLevel then
		return
	end

	-- 3. Le joueur doit rester près de sa parcelle pour acheter.
	if not GameState.isPlayerNear(player, data.center, ServerConfig.MAX_UPGRADE_DISTANCE) then
		return
	end

	-- 4. Le serveur vérifie le niveau maximal et calcule le prix lui-même.
	local upgrades = GameState.getUpgrades(player)
	local level = GameState.getUpgradeLevel(upgrades, id)
	if level >= maxLevel then
		return
	end
	local price = GameState.getUpgradePrice(id, level)
	if not isUsablePrice(price) then
		return
	end
	local money = GameState.moneyByPlayer[player]
	if not money then
		return
	end

	-- 5. Le joueur a-t-il assez d'argent ?
	if money.Value < price then
		return
	end

	-- 6. Achat accepté (sous verrou « economy ») : on retire l'argent et on améliore l'axe choisi.
	money.Value -= price
	GameState.setUpgradeLevel(upgrades, id, level + 1)
	-- Terrasse : sur une parcelle legacy, on construit la nouvelle table et on ajoute sa place
	-- pour les clients (le chantier a ses propres tables fixes, sans tables legacy à ajouter).
	if id == "terrace" and data.plotKind == "legacy" then
		hooks.applyTerraceLevel(data, upgrades.terrace)
	end
	EconomyService.refreshPlayer(player)
	-- La déco change avec les améliorations : on recalcule l'ambiance et les prérequis de prestige.
	hooks.applyAmbiance(data)
	hooks.sendPrestigeState(player)
	-- Quête du jour « Acheter des améliorations ».
	RetentionService.addProgress(player, "upgrade", 1)
end

------------------------------------------------------------------------------
-- Déblocage d'une recette ou achat / amélioration d'un employé
------------------------------------------------------------------------------

local function handleUnlockRequest(player: Player, kind: string, id: string)
	-- 1. Parcelle possédée et argent disponible. Sur un terrain vide (startup), recettes et
	--    employés dépendent des équipements réellement construits : le Chef cuit au four, le
	--    service (recettes, Serveur, Pourboires) exige four + comptoir + présentoir.
	local data = GameState.plotsByPlayer[player]
	if not data then
		return
	end
	local money = GameState.moneyByPlayer[player]
	if not money then
		return
	end

	-- 2. Le joueur doit rester près de sa parcelle pour acheter.
	if not GameState.isPlayerNear(player, data.center, ServerConfig.MAX_UPGRADE_DISTANCE) then
		return
	end

	if data.plotKind == "startup" then
		local owned = GameState.getConstructions(player)
		local gate = if kind == "recipe"
			then ConstructionSlotRules.checkRecipe(id, owned)
			elseif kind == "employee" then ConstructionSlotRules.checkEmployee(id, owned)
			else "unknown"
		if gate ~= nil then
			return
		end
	end

	if kind == "recipe" then
		-- 3a. Recette : identifiant connu, pas déjà débloquée, prix serveur, argent suffisant.
		local recipe = Config.getRecipe(id)
		if not recipe or recipe.unlockCost <= 0 then
			return
		end
		local recipes = GameState.getRecipes(player)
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
		EconomyService.refreshPlayer(player)
		-- Nouvelle recette = nouvelle déco : on recalcule l'ambiance.
		hooks.applyAmbiance(data)
		return
	end

	if kind == "employee" then
		-- 3b. Employé : identifiant connu, niveau < max, prix serveur, argent suffisant.
		local def = Config.getEmployee(id)
		if not def then
			return
		end
		local employees = GameState.getEmployees(player)
		local level = GameState.getEmployeeLevel(employees, id)
		if level >= def.maxLevel then
			return
		end
		local price = Config.getEmployeeUpgradeCost(id, level)
		if not isUsablePrice(price) or money.Value < price then
			return
		end
		money.Value -= price
		GameState.setEmployeeLevel(employees, id, level + 1)
		EmployeeService.setEmployeeLevel(data.employeeSession, id, level + 1)
		EconomyService.refreshPlayer(player)
		return
	end
end

------------------------------------------------------------------------------
-- Initialisation : monétisation + RemoteEvents (via NetworkRouter)
------------------------------------------------------------------------------

function EconomyService.init(newHooks: Hooks)
	if started then
		return
	end
	started = true
	hooks = newHooks

	MonetizationService.init({
		grantCash = function(player: Player, amount: number): boolean
			if not GameState.moneyByPlayer[player] then
				return false
			end
			if type(amount) ~= "number" or amount ~= amount or amount <= 0 or amount == math.huge then
				return false
			end
			GameState.addMoney(player, amount)
			return true
		end,
		savePlayer = function(player: Player): boolean
			local snapshot = SaveService.buildSnapshot(player)
			return snapshot ~= nil and PlayerStore.save(player, snapshot, false, true)
		end,
	})

	-- Améliorations : une seule chaîne courte et sûre, identifiant connu de Config.
	NetworkRouter.register({
		name = "RequestUpgrade",
		remote = RequestUpgrade,
		cooldown = ServerConfig.UPGRADE_COOLDOWN,
		lock = "economy",
		validate = function(_player: Player, args: NetworkRouter.Args): { any }?
			local id = NetworkRouter.singleStringArg(args)
			if id == nil or GameState.getMaxLevel(id) == nil then
				return nil
			end
			return { id }
		end,
		handler = function(player: Player, id: any)
			handleUpgradeRequest(player, id :: string)
		end,
	})

	-- Recettes / employés : exactement deux chaînes (« recipe » ou « employee », puis un identifiant connu).
	NetworkRouter.register({
		name = "RequestUnlock",
		remote = RequestUnlock,
		cooldown = ServerConfig.UPGRADE_COOLDOWN,
		lock = "economy",
		validate = function(_player: Player, args: NetworkRouter.Args): { any }?
			local kind, id = NetworkRouter.stringPair(args)
			if kind == nil or id == nil then
				return nil
			end
			if kind == "recipe" then
				local recipe = Config.getRecipe(id)
				if recipe == nil or recipe.unlockCost <= 0 then
					return nil
				end
			elseif kind == "employee" then
				if Config.getEmployee(id) == nil then
					return nil
				end
			else
				return nil
			end
			return { kind, id }
		end,
		handler = function(player: Player, kind: any, id: any)
			handleUnlockRequest(player, kind :: string, id :: string)
		end,
	})
end

return EconomyService

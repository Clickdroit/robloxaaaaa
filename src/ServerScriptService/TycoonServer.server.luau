--!strict
--[[
	TycoonServer (bootstrap serveur)
	Point d'entrée léger du tycoon « Pizzeria » : il ne contient plus de règle du jeu.

	1. Initialise les services du tycoon, dans l'ordre des dépendances :
	   - GameState : état partagé (joueurs, parcelles, file d'attente) ;
	   - Lifecycle : registre des RBXScriptConnection par joueur / parcelle ;
	   - NetworkRouter : RemoteEvents (validation stricte, anti-spam, verrous par joueur) ;
	   - AmbianceService : ambiance, propreté des tables, entretien ;
	   - OvenService : four, présentoir, service des clients, paiements ;
	   - SaveService : instantanés, sauvegardes critiques et départ (auto-save et BindToClose via PlayerStore) ;
	   - EconomyService : fiche du joueur, argent, achats (RequestUpgrade, RequestUnlock) ;
	   - PlotService : parcelles, file d'attente, terrasses ;
	   - PrestigeService : Prestige / Rebirth et perks (RequestPrestige, RequestPrestigePerk) ;
	   - PlayerService : arrivée et départ des joueurs.
	2. Relie les services existants (MonetizationService, EventService, RetentionService,
	   ReviewService, LeaderboardService) par leurs rappels (hooks).
	3. Branche les événements globaux des joueurs.

	Règle d'or : c'est le serveur qui décide de tout. Le client ne fait qu'afficher ce que le
	serveur décide. Le décor (parcelle, four, enseigne, présentoir, terrasse) est construit par PlotBuilder.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

-- Tous les require() sont regroupés ici, avant les RemoteEvents.
local Config = require(Shared:WaitForChild("Config"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local EventService = require(script.Parent:WaitForChild("EventService"))
local RetentionService = require(script.Parent:WaitForChild("RetentionService"))
local ReviewService = require(script.Parent:WaitForChild("ReviewService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local NetworkRouter = require(script.Parent:WaitForChild("NetworkRouter"))
local AmbianceService = require(script.Parent:WaitForChild("AmbianceService"))
local OvenService = require(script.Parent:WaitForChild("OvenService"))
local SaveService = require(script.Parent:WaitForChild("SaveService"))
local EconomyService = require(script.Parent:WaitForChild("EconomyService"))
local PlotService = require(script.Parent:WaitForChild("PlotService"))
local PrestigeService = require(script.Parent:WaitForChild("PrestigeService"))
local ConstructionService = require(script.Parent:WaitForChild("ConstructionService"))
local ConstructionSlotService = require(script.Parent:WaitForChild("ConstructionSlotService"))
local RestaurantService = require(script.Parent:WaitForChild("RestaurantService"))
local PlayerService = require(script.Parent:WaitForChild("PlayerService"))
local CityServices = script.Parent:WaitForChild("City")
local BuildingInteriorService = require(CityServices:WaitForChild("BuildingInteriorService"))
local DayNightService = require(CityServices:WaitForChild("DayNightService"))
local TrafficService = require(CityServices:WaitForChild("TrafficService"))
local PedestrianService = require(CityServices:WaitForChild("PedestrianService"))

-- Demande de l'état de rétention, d'avis et de classement à l'arrivée du client (client -> serveur).
local RequestRetentionState = Remotes:WaitForChild("RequestRetentionState") :: RemoteEvent

-- Délai minimum entre deux demandes d'état (rétention, avis, classement) (anti-spam).
local STATE_REQUEST_COOLDOWN = 1

------------------------------------------------------------------------------
-- 1. Services du tycoon
------------------------------------------------------------------------------

-- Le sol doit être assez large pour toutes les parcelles (élargi avant toute construction).
PlotService.init()

-- Ville vivante (PR #34) : cycle jour/nuit d'abord (époque partagée et éclairage),
-- puis intérieurs accessibles (branchés sur le cycle), circulation et piétons.
-- Ces services sont indépendants des parcelles, des pizzerias et des sauvegardes.
DayNightService.init()
BuildingInteriorService.init()
TrafficService.init()
PedestrianService.init()

-- Monétisation (MonetizationService.init) + RequestUpgrade / RequestUnlock.
-- Les rappels évitent les dépendances circulaires entre EconomyService, PlotService et PrestigeService.
EconomyService.init({
	sendPrestigeState = PrestigeService.sendPrestigeState,
	applyTerraceLevel = PlotService.applyTerraceLevel,
	applyAmbiance = AmbianceService.applyAmbiance,
})

-- RequestPrestige / RequestPrestigePerk.
PrestigeService.init()

-- Déblocage des emplacements : rafraîchit les emplacements restants et l'ouverture du
-- restaurant après chaque déblocage (rappel fourni pour éviter une dépendance circulaire).
ConstructionService.init({
	onUnlocked = function(data: GameState.PlotData, _id: string)
		ConstructionSlotService.refreshPads(data)
		RestaurantService.sync(data)
	end,
})
-- Modèles d'aperçu (HologramTemplates) et RemoteEvent RequestSlotUnlock.
ConstructionSlotService.init()

------------------------------------------------------------------------------
-- 2. Services existants : mêmes rappels qu'avant le découpage
------------------------------------------------------------------------------

-- Événements dynamiques : Rush du Midi, Heure VIP et Critique Gastronomique.
EventService.init({
	getActivePlayers = function(): { Player }
		local list: { Player } = {}
		for player in GameState.plotsByPlayer do
			table.insert(list, player)
		end
		return list
	end,
	spawnCritic = function(player: Player): boolean
		local data = GameState.plotsByPlayer[player]
		if not data then
			return false
		end
		return CustomerService.spawnCritic(data.session) ~= nil
	end,
})

-- Rétention, avis et classement du serveur.
RetentionService.init({
	addMoney = function(player: Player, amount: number)
		GameState.addMoney(player, amount)
	end,
	savePlayer = SaveService.savePlayerNow,
})

ReviewService.init({
	getPosition = GameState.getCharacterPosition,
	findPlotOwnerAt = function(position: Vector3): Player?
		local halfSize = Config.PLOT_SIZE / 2
		for owner, data in GameState.plotsByPlayer do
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
		SaveService.savePlayerNow(visitor)
	end,
})

LeaderboardService.init({
	getEntries = function(): { LeaderboardService.Entry }
		local list: { LeaderboardService.Entry } = {}
		for owner in GameState.plotsByPlayer do
			local stats = LeaderboardService.getStatsData(owner)
			table.insert(list, {
				name = owner.DisplayName,
				revenue = stats.revenue,
				ratingSum = stats.ratingSum,
				ratingCount = stats.ratingCount,
				rebirths = GameState.getPrestige(owner).rebirths,
				ambianceScore = LeaderboardService.getAmbianceScore(owner),
			})
		end
		return list
	end,
})

-- Le client demande l'état complet à son arrivée (rétention, avis, classement, prestige).
NetworkRouter.register({
	name = "RequestRetentionState",
	remote = RequestRetentionState,
	cooldown = STATE_REQUEST_COOLDOWN,
	lock = "state",
	validate = NetworkRouter.expectNoArgs,
	handler = function(player: Player)
		if not GameState.moneyByPlayer[player] then
			return
		end
		RetentionService.sendState(player)
		ReviewService.sendState(player)
		LeaderboardService.sendToClient(player)
		PrestigeService.sendPrestigeState(player)
		if not GameState.plotsByPlayer[player] then
			PlotService.sendSelectionState(player)
		end
	end,
})

------------------------------------------------------------------------------
-- 3. Boucles de jeu, sauvegarde et cycle de vie des joueurs
------------------------------------------------------------------------------

OvenService.startCookingLoop()
AmbianceService.startMaintenance()
SaveService.start()

Players.PlayerAdded:Connect(PlayerService.onPlayerAdded)
Players.PlayerRemoving:Connect(PlayerService.onPlayerRemoving)

-- Des joueurs peuvent déjà être présents quand le script démarre.
for _, player in Players:GetPlayers() do
	task.spawn(PlayerService.onPlayerAdded, player)
end

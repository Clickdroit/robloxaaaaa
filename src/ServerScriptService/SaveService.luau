--!strict
--[[
	SaveService (module serveur)
	- construit l'instantané sauvegardable d'un joueur (buildSnapshot) ;
	- sauvegarde immédiate et critique (Prestige, perks, achats Robux, avis, rétention) ;
	- sauvegarde finale au départ du joueur (PlayerRemoving, appelée par PlayerService) ;
	- délègue la sauvegarde automatique (toutes les 3 minutes, 180 s, non critique) et la
	  sauvegarde finale à l'arrêt du serveur (BindToClose, critique) à PlayerStore.
]]

local PlayerStore = require(script.Parent:WaitForChild("PlayerStore"))
local RetentionService = require(script.Parent:WaitForChild("RetentionService"))
local ReviewService = require(script.Parent:WaitForChild("ReviewService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))
local GameState = require(script.Parent:WaitForChild("GameState"))

local SaveService = {}

local started = false

-- Copie l'état sauvegardable d'un joueur dans des tables neuves.
-- Renvoie nil si le joueur n'est pas (ou plus) chargé.
function SaveService.buildSnapshot(player: Player): PlayerStore.SaveData?
	local money = GameState.moneyByPlayer[player]
	if not money then
		return nil
	end
	local upgrades = GameState.getUpgrades(player)
	local employees = GameState.getEmployees(player)
	local recipes = GameState.getRecipes(player)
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
		recipes = GameState.copyRecipes(recipes),
		daily = RetentionService.getDailyData(player),
		quests = RetentionService.getQuestData(player),
		stats = LeaderboardService.getStatsData(player),
		reviews = ReviewService.getReviewData(player),
		prestige = GameState.copyPrestige(GameState.getPrestige(player)),
		constructions = GameState.copyConstructions(GameState.getConstructions(player)),
		zones = GameState.copyZones(GameState.getZones(player)),
		startup = GameState.copyStartup(GameState.getStartup(player)),
	}
end

-- Sauvegarde immédiate et critique (rétention, prestige, perks, avis, achat Robux).
-- Ne libère pas le verrou de session et ignore le contrôle de budget non critique.
function SaveService.savePlayerNow(player: Player): boolean
	local snapshot = SaveService.buildSnapshot(player)
	return snapshot ~= nil and PlayerStore.save(player, snapshot, false, true)
end

-- Sauvegarde finale au départ d'un joueur (releaseLock = true, critique).
function SaveService.saveOnLeave(player: Player, snapshot: PlayerStore.SaveData)
	local ok, saved = pcall(PlayerStore.save, player, snapshot, true, true)
	if not ok then
		warn(string.format("Sauvegarde impossible pour %s : %s", player.Name, tostring(saved)))
	elseif saved ~= true then
		warn(string.format("Sauvegarde au départ non confirmée pour %s", player.Name))
	end
end

-- Démarre la sauvegarde automatique (180 s) et la sauvegarde à l'arrêt du serveur.
function SaveService.start()
	if started then
		return
	end
	started = true

	-- Les sauvegardes automatiques sont non critiques (budget vérifié) ; celles de
	-- BindToClose sont critiques et prennent un instantané immédiat de chaque joueur.
	PlayerStore.startAutoSave(SaveService.buildSnapshot)
	PlayerStore.bindToClose(SaveService.buildSnapshot)
end

return SaveService

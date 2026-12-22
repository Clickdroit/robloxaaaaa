--!strict
--[[
	SaveService (module serveur)
	- construit l'instantané sauvegardable d'un joueur (buildSnapshot) ;
	- sauvegarde immédiate (Prestige, perks, achats, avis, rétention) ;
	- sauvegarde au départ du joueur, en tenant compte des sauvegardes en cours pour BindToClose ;
	- sauvegarde automatique toutes les 90 secondes et sauvegarde finale à l'arrêt du serveur.
]]

local PlayerStore = require(script.Parent:WaitForChild("PlayerStore"))
local RetentionService = require(script.Parent:WaitForChild("RetentionService"))
local ReviewService = require(script.Parent:WaitForChild("ReviewService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))
local GameState = require(script.Parent:WaitForChild("GameState"))

-- Intervalle de la sauvegarde automatique (en secondes).
local AUTOSAVE_INTERVAL = 90

type SaveItem = { player: Player, data: PlayerStore.SaveData }

local SaveService = {}

-- Nombre de sauvegardes en cours quand un joueur part.
-- BindToClose attend que ce compteur revienne à 0 avant de laisser fermer le serveur.
local pendingSaves: number = 0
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
	}
end

-- Sauvegarde immédiate (rétention, prestige, perks, avis). Ne libère pas le verrou de session.
function SaveService.savePlayerNow(player: Player): boolean
	local snapshot = SaveService.buildSnapshot(player)
	return snapshot ~= nil and PlayerStore.save(player, snapshot, false)
end

-- Sauvegarde finale au départ d'un joueur (releaseLock = true), suivie par BindToClose.
function SaveService.saveOnLeave(player: Player, snapshot: PlayerStore.SaveData)
	pendingSaves += 1
	local ok, err = pcall(PlayerStore.save, player, snapshot, true)
	pendingSaves -= 1
	if not ok then
		warn(string.format("Sauvegarde impossible pour %s : %s", player.Name, tostring(err)))
	end
end

-- Démarre la sauvegarde automatique et branche BindToClose (une seule fois).
function SaveService.start()
	if started then
		return
	end
	started = true

	-- Toutes les 90 secondes, on sauvegarde les joueurs présents (pour perdre peu en cas de plantage).
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_INTERVAL)

			-- 1. Construire d'abord la liste des instantanés à sauvegarder.
			local toSave: { SaveItem } = {}
			for player in GameState.moneyByPlayer do
				if GameState.saveEnabledByPlayer[player] == true then
					local snapshot = SaveService.buildSnapshot(player)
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
		local toSave: { SaveItem } = {}
		for player in GameState.moneyByPlayer do
			if GameState.saveEnabledByPlayer[player] == true then
				local snapshot = SaveService.buildSnapshot(player)
				if snapshot then
					table.insert(toSave, { player = player, data = snapshot })
					GameState.saveEnabledByPlayer[player] = nil -- déjà pris en charge : PlayerRemoving n'a pas à recommencer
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

		-- 3. Attendre aussi les sauvegardes lancées par PlayerRemoving
		--    (par exemple quand le dernier joueur vient de partir).
		while remaining > 0 or pendingSaves > 0 do
			task.wait()
		end
	end)
end

return SaveService

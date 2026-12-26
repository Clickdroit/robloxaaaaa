--!strict
--[[
	PlayerService (module serveur)
	Orchestre l'arrivée et le départ des joueurs :
	- arrivée : suivi du personnage (CharacterAdded via Lifecycle), chargement de la fiche
	  (EconomyService), attribution d'une parcelle (PlotService) ou mise en file d'attente ;
	- départ : instantané, nettoyage des services, des limites de débit (NetworkRouter) et des
	  connexions (Lifecycle), libération de la parcelle au profit du joueur suivant, sauvegarde finale.
]]

local GameState = require(script.Parent:WaitForChild("GameState"))
local Lifecycle = require(script.Parent:WaitForChild("Lifecycle"))
local NetworkRouter = require(script.Parent:WaitForChild("NetworkRouter"))
local EconomyService = require(script.Parent:WaitForChild("EconomyService"))
local PlotService = require(script.Parent:WaitForChild("PlotService"))
local PrestigeService = require(script.Parent:WaitForChild("PrestigeService"))
local SaveService = require(script.Parent:WaitForChild("SaveService"))
local StartupService = require(script.Parent:WaitForChild("StartupService"))

local PlayerService = {}

-- Appelé quand un joueur arrive dans la partie.
function PlayerService.onPlayerAdded(player: Player)
	-- Sécurité : on ne prépare le joueur qu'une seule fois.
	if GameState.moneyByPlayer[player] then
		return
	end

	-- 0. Le personnage du joueur ne collisionne pas avec les clients PNJ (il peut les traverser)
	--    et revient sur sa parcelle à chaque réapparition.
	if player.Character then
		PlotService.moveCharacterToPlot(player, player.Character)
	end
	-- Connexion suivie par Lifecycle : déconnectée au départ du joueur (PlayerRemoving).
	Lifecycle.trackPlayer(
		player,
		player.CharacterAdded:Connect(function(character: Model)
			PlotService.moveCharacterToPlot(player, character)
		end)
	)

	-- 1-2. leaderstats, argent, chargement de la fiche (peut céder le pas : DataStore).
	local loaded = EconomyService.loadProfile(player)
	if not loaded then
		-- Le joueur est parti pendant le chargement : on s'assure que tout est nettoyé.
		Lifecycle.cleanupPlayer(player)
		NetworkRouter.releasePlayer(player)
		PrestigeService.releasePlayer(player)
		StartupService.releasePlayer(player)
		return
	end

	-- 2b. Contrats de lancement : valide ceux déjà satisfaits (réparation, récompense unique).
	--     Peut céder le pas (sauvegarde) : on revérifie que le joueur est toujours là.
	StartupService.onPlayerLoaded(player)
	if not GameState.moneyByPlayer[player] then
		Lifecycle.cleanupPlayer(player)
		NetworkRouter.releasePlayer(player)
		PrestigeService.releasePlayer(player)
		StartupService.releasePlayer(player)
		return
	end

	-- 3. Une parcelle libre ? Sinon, le joueur attend son tour.
	local slot = PlotService.findFreeSlot()
	if slot then
		PlotService.givePlot(player, slot)
	else
		table.insert(GameState.waitingPlayers, player)
		EconomyService.refreshPlayer(player) -- OvenLevel = 0 : en attente d'une parcelle
		warn("Toutes les parcelles sont prises : " .. player.Name .. " attend son tour")
	end
end

-- Appelé quand un joueur quitte la partie.
function PlayerService.onPlayerRemoving(player: Player)
	-- 1. Prendre l'instantané et le droit de sauvegarde AVANT toute attente et avant de vider les cartes.
	local snapshot = SaveService.buildSnapshot(player)
	local canSave = GameState.saveEnabledByPlayer[player] == true

	-- 2. Nettoyer les services, l'état du joueur, les limites de débit et ses connexions.
	EconomyService.unloadProfile(player)
	NetworkRouter.releasePlayer(player)
	PrestigeService.releasePlayer(player)
	StartupService.releasePlayer(player)
	Lifecycle.cleanupPlayer(player)

	-- S'il attendait une parcelle, on le retire de la file d'attente.
	local waitingIndex = table.find(GameState.waitingPlayers, player)
	if waitingIndex then
		table.remove(GameState.waitingPlayers, waitingIndex)
	end

	-- 3. Parcelle : nettoyage complet (connexions, employés, clients, tables sales, modèle)
	--    puis remise de l'emplacement au premier joueur qui attend.
	local data = GameState.plotsByPlayer[player]
	if data then
		GameState.plotsByPlayer[player] = nil

		-- On déconnecte les invitations, on retire les employés, les clients et les tables sales,
		-- puis on détruit la parcelle.
		PlotService.destroyPlotRuntime(data)

		-- On libère l'emplacement et on enlève la parcelle de la partie.
		GameState.usedSlots[data.slot] = nil

		-- Une place vient de se libérer : on la donne au premier joueur qui attend.
		local nextPlayer = table.remove(GameState.waitingPlayers, 1)
		if nextPlayer then
			local ok, err = pcall(PlotService.givePlot, nextPlayer, data.slot)
			if not ok then
				warn(string.format("Parcelle impossible à attribuer à %s : %s", nextPlayer.Name, tostring(err)))
				table.insert(GameState.waitingPlayers, 1, nextPlayer)
			end
		end
	end

	-- 4. Sauvegarder les données et libérer le verrou de session.
	if canSave and snapshot then
		SaveService.saveOnLeave(player, snapshot)
	end
end

return PlayerService

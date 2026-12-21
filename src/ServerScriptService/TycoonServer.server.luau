--!strict
--[[
	TycoonServer
	Script serveur du tycoon "Pizzeria".

	Règle d'or : c'est le serveur qui décide de tout.
	- Il charge l'argent et le niveau du four de chaque joueur (module PlayerStore).
	- Il donne une parcelle à chaque joueur (ou le met en attente).
	- Il ajoute l'argent toutes les X secondes.
	- Il vérifie l'argent et applique les achats.
	- Il sauvegarde l'argent et le niveau (départ, arrêt du serveur, toutes les 90 s).
	Le client ne fait qu'afficher ce que le serveur décide.
	Le décor (parcelle, four, enseigne) est construit par le module PlotBuilder.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local Remotes = Shared:WaitForChild("Remotes")
local RequestUpgrade = Remotes:WaitForChild("RequestUpgrade") :: RemoteEvent

-- Les modules serveur (dans le même dossier ServerScriptService).
local PlotBuilder = require(script.Parent:WaitForChild("PlotBuilder"))
local PlayerStore = require(script.Parent:WaitForChild("PlayerStore"))

-- Dossier où l'on range les parcelles (il existe déjà dans Workspace).
local plotsFolder = workspace:WaitForChild("Plots")

-- Délai minimum entre deux demandes d'amélioration d'un même joueur (anti-spam).
local UPGRADE_COOLDOWN = 0.2

-- Intervalle de la sauvegarde automatique (en secondes).
local AUTOSAVE_INTERVAL = 90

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

type PlotData = {
	slot: number, -- numéro d'emplacement de la parcelle (1 à MAX_PLOTS)
	center: Vector3, -- centre de la parcelle
	model: Model, -- la parcelle elle-même
	signLabel: TextLabel, -- le texte de l'enseigne au-dessus du four
}

-- Pour chaque joueur qui a une parcelle : ses données.
local plotsByPlayer: { [Player]: PlotData } = {}

-- Pour chaque joueur : sa valeur "Argent" (créée à son arrivée).
local moneyByPlayer: { [Player]: IntValue } = {}

-- Pour chaque joueur : le niveau de son four (même s'il attend une parcelle).
local levelByPlayer: { [Player]: number } = {}

-- Pour chaque joueur : true si sa fiche a bien été chargée (on peut alors sauvegarder).
local saveEnabledByPlayer: { [Player]: boolean } = {}

-- Emplacements déjà pris (true = pris).
local usedSlots: { [number]: boolean } = {}

-- Joueurs sans parcelle, dans l'ordre d'arrivée (file d'attente).
local waitingPlayers: { Player } = {}

-- Dernière demande d'amélioration de chaque joueur (pour limiter le spam).
local lastUpgradeRequest: { [Player]: number } = {}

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

------------------------------------------------------------------------------
-- Parcelles : en donner une, en libérer une
------------------------------------------------------------------------------

-- Donne une parcelle à un joueur et l'envoie dessus.
local function givePlot(player: Player, slot: number)
	usedSlots[slot] = true

	-- 1. On construit la parcelle et le four au niveau du joueur (1 par défaut).
	local level = levelByPlayer[player] or 1
	local center = getSlotCenter(slot)
	local plot, signLabel = PlotBuilder.buildPlot(player.DisplayName, "Plot_" .. player.UserId, center, level)
	PlotBuilder.updateOvenLook(plot, center, level)
	plot.Parent = plotsFolder

	-- 2. On enregistre les données du joueur (la "vérité" du serveur).
	plotsByPlayer[player] = {
		slot = slot,
		center = center,
		model = plot,
		signLabel = signLabel,
	}

	-- 3. Le joueur apparaît sur sa parcelle, et y revient quand il réapparaît.
	local function moveCharacter(character: Model)
		character:PivotTo(CFrame.new(PlotBuilder.getSpawnPosition(center)))
	end
	if player.Character then
		moveCharacter(player.Character)
	end
	player.CharacterAdded:Connect(moveCharacter)

	-- 4. On prévient le client : le four est prêt (niveau chargé ou 1).
	player:SetAttribute("OvenLevel", level)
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

	-- 2. Charger la fiche du joueur (argent et niveau du four).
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
		-- Fiche chargée : on reprend l'argent et le niveau sauvegardés.
		money.Value = saved.money
		levelByPlayer[player] = saved.level
		saveEnabledByPlayer[player] = true
	else
		-- Chargement impossible : le joueur peut jouer, mais sa partie ne sera pas sauvegardée.
		levelByPlayer[player] = 1
		saveEnabledByPlayer[player] = false
	end

	-- 3. Une parcelle libre ? Sinon, le joueur attend son tour.
	local slot = findFreeSlot()
	if slot then
		givePlot(player, slot)
	else
		table.insert(waitingPlayers, player)
		player:SetAttribute("OvenLevel", 0) -- 0 = en attente d'une parcelle
		warn("Toutes les parcelles sont prises : " .. player.Name .. " attend son tour")
	end
end

-- Appelé quand un joueur quitte la partie.
local function onPlayerRemoving(player: Player)
	-- 1. Lire l'argent et le niveau AVANT toute attente (le joueur peut être détruit après).
	local money = moneyByPlayer[player]
	local savedMoney = if money then money.Value else 0
	local savedLevel = levelByPlayer[player] or 1
	local canSave = saveEnabledByPlayer[player] == true

	-- 2. Nettoyer les données du joueur.
	lastUpgradeRequest[player] = nil
	moneyByPlayer[player] = nil
	levelByPlayer[player] = nil
	saveEnabledByPlayer[player] = nil

	-- S'il attendait une parcelle, on le retire de la file d'attente.
	local waitingIndex = table.find(waitingPlayers, player)
	if waitingIndex then
		table.remove(waitingPlayers, waitingIndex)
	end

	local data = plotsByPlayer[player]
	if data then
		plotsByPlayer[player] = nil

		-- On libère l'emplacement et on enlève la parcelle de la partie.
		usedSlots[data.slot] = nil
		data.model:Destroy()

		-- Une place vient de se libérer : on la donne au premier joueur qui attend.
		local nextPlayer = table.remove(waitingPlayers, 1)
		if nextPlayer then
			givePlot(nextPlayer, data.slot)
		end
	end

	-- 3. Sauvegarder l'argent et le niveau, et libérer le verrou de session.
	if canSave then
		PlayerStore.save(player, savedMoney, savedLevel, true)
	end
end

------------------------------------------------------------------------------
-- Achat de l'amélioration (demandé par le client, décidé par le serveur)
------------------------------------------------------------------------------

RequestUpgrade.OnServerEvent:Connect(function(player: Player)
	-- 1. Ce joueur a-t-il une parcelle ?
	local data = plotsByPlayer[player]
	if not data then
		return
	end

	-- 2. Anti-spam : une seule demande toutes les 0,2 seconde.
	local now = os.clock()
	local last = lastUpgradeRequest[player]
	if last and now - last < UPGRADE_COOLDOWN then
		return
	end
	lastUpgradeRequest[player] = now

	-- 3. Le serveur calcule le prix lui-même (il ne fait pas confiance au client).
	local level = levelByPlayer[player]
	local price: number = Config.getUpgradePrice(level)
	local money = moneyByPlayer[player]

	-- 4. Le joueur a-t-il assez d'argent ?
	if money.Value < price then
		return
	end

	-- 5. Achat accepté : on retire l'argent et on améliore le four.
	money.Value -= price
	levelByPlayer[player] = level + 1
	data.signLabel.Text = PlotBuilder.makeSignText(player.DisplayName, level + 1)
	PlotBuilder.updateOvenLook(data.model, data.center, level + 1)

	-- Le client lit cet attribut pour afficher le niveau, le gain et le prix.
	-- Un attribut est une petite valeur posée sur un objet, visible des deux côtés.
	player:SetAttribute("OvenLevel", level + 1)
end)

------------------------------------------------------------------------------
-- Boucle d'argent : chaque four rapporte de l'argent à intervalles réguliers
------------------------------------------------------------------------------

task.spawn(function()
	while true do
		task.wait(Config.INCOME_INTERVAL)

		-- Chaque joueur qui a une parcelle reçoit le gain de son four.
		for player in plotsByPlayer do
			moneyByPlayer[player].Value += Config.getIncome(levelByPlayer[player])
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

		for player, money in moneyByPlayer do
			local level = levelByPlayer[player]
			if saveEnabledByPlayer[player] == true and level then
				PlayerStore.save(player, money.Value, level, false)
			end
		end
	end
end)

-- Quand le serveur s'arrête, on sauvegarde tous les joueurs encore présents.
game:BindToClose(function()
	-- 1. Lire tout de suite l'argent et le niveau de chaque joueur.
	type SaveItem = { player: Player, money: number, level: number }
	local toSave: { SaveItem } = {}
	for player, money in moneyByPlayer do
		local level = levelByPlayer[player]
		if saveEnabledByPlayer[player] == true and level then
			table.insert(toSave, { player = player, money = money.Value, level = level })
			saveEnabledByPlayer[player] = nil -- déjà pris en charge : PlayerRemoving n'a pas à recommencer
		end
	end

	-- 2. Sauvegarder en parallèle, puis attendre la fin (30 secondes maximum au total).
	local remaining = #toSave
	for _, item in toSave do
		task.spawn(function()
			PlayerStore.save(item.player, item.money, item.level, true)
			remaining -= 1
		end)
	end
	while remaining > 0 do
		task.wait()
	end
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

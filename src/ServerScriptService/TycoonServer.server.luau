--!strict
--[[
	TycoonServer
	Script serveur du tycoon "Pizzeria".

	Règle d'or : c'est le serveur qui décide de tout.
	- Il charge l'argent et les trois niveaux d'amélioration de chaque joueur (module PlayerStore).
	- Il donne une parcelle à chaque joueur (ou le met en attente).
	- Le four cuit des pizzas ; le joueur les sert et gagne l'argent.
	- Il vérifie l'argent et applique les achats (four, comptoir, présentoir).
	- Il applique les avantages de monétisation (Gamepasses, Rush Hour) via MonetizationService.
	- Il sauvegarde l'argent et les niveaux (départ, arrêt du serveur, toutes les 2 min 30 s).
	Le client ne fait qu'afficher ce que le serveur décide.
	Le décor (parcelle, four, enseigne, présentoir) est construit par le module PlotBuilder.
	Toute action venue du client (RemoteEvent, invitation « Servir ») est limitée en fréquence
	et vérifiée : type des arguments, propriété de la parcelle et distance maximale.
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
local MonetizationService = require(script.Parent:WaitForChild("MonetizationService"))

-- Dossier où l'on range les parcelles (il existe déjà dans Workspace).
local plotsFolder = workspace:WaitForChild("Plots")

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
}

type Snapshot = {
	money: number,
	upgrades: Upgrades,
}

type PlotData = {
	slot: number, -- numéro d'emplacement de la parcelle (1 à MAX_PLOTS)
	center: Vector3, -- centre de la parcelle (pour le décor et les attributs)
	servePosition: Vector3, -- position du four (pour la vérification de distance)
	model: Model, -- la parcelle elle-même
	signLabel: TextLabel, -- le texte de l'enseigne au-dessus du four
	prompt: ProximityPrompt, -- l'invitation « Servir » posée sur le four
	promptConnection: RBXScriptConnection, -- connexion de l'invitation (à couper au départ)
	pizzas: { Model }, -- les pizzas du présentoir
	readyPizzas: number, -- nombre de pizzas prêtes (0 à la capacité du présentoir)
	progressTenths: number, -- avancement de la cuisson en cours (en dixièmes de seconde)
}

-- Pour chaque joueur qui a une parcelle : ses données.
local plotsByPlayer: { [Player]: PlotData } = {}

-- Pour chaque joueur : sa valeur "Argent" (créée à son arrivée).
local moneyByPlayer: { [Player]: IntValue } = {}

-- Pour chaque joueur : les trois niveaux d'amélioration (même s'il attend une parcelle).
local upgradesByPlayer: { [Player]: Upgrades } = {}

-- Pour chaque joueur : true si sa fiche a bien été chargée (on peut alors sauvegarder).
local saveEnabledByPlayer: { [Player]: boolean } = {}

-- Emplacements déjà pris (true = pris).
local usedSlots: { [number]: boolean } = {}

-- Joueurs sans parcelle, dans l'ordre d'arrivée (file d'attente).
local waitingPlayers: { Player } = {}

-- Dernière utilisation de chaque action (RemoteEvent, invitation) par joueur : anti-spam.
local lastActionByPlayer: { [Player]: { [string]: number } } = {}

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

-- Rate-limit par joueur : renvoie true si l'action est autorisée maintenant.
-- Chaque action (upgrade, serve...) a son propre délai minimum.
local function allowAction(player: Player, action: string, cooldown: number): boolean
	local now = os.clock()
	local byAction = lastActionByPlayer[player]
	if not byAction then
		byAction = {}
		lastActionByPlayer[player] = byAction
	end
	local last = byAction[action]
	if last ~= nil and now - last < cooldown then
		return false
	end
	byAction[action] = now
	return true
end

-- Vrai si le personnage du joueur est à maxDistance studs ou moins de target.
-- Renvoie false si le personnage (ou sa racine) n'existe pas.
local function isWithinDistance(player: Player, target: Vector3, maxDistance: number): boolean
	local character = player.Character
	if not character then
		return false
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	return (root.Position - target).Magnitude <= maxDistance
end

-- Renvoie les niveaux d'amélioration du joueur (niveau 1 partout par défaut).
local function getUpgrades(player: Player): Upgrades
	local upgrades = upgradesByPlayer[player]
	if not upgrades then
		upgrades = { oven = 1, counter = 1, display = 1 }
		upgradesByPlayer[player] = upgrades
	end
	return upgrades
end

-- Niveau maximal pour un identifiant d'amélioration connu (nil sinon).
local function getMaxLevel(id: string): number?
	if id == "oven" then
		return Config.MAX_OVEN_LEVEL
	elseif id == "counter" then
		return Config.COUNTER_MAX_LEVEL
	elseif id == "display" then
		return Config.DISPLAY_MAX_LEVEL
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
-- Renvoie nil si le joueur n'est pas chargé ou si sa fiche n'a pas pu être chargée
-- (dans ce cas, on ne sauvegarde jamais : les données par défaut ne doivent rien écraser).
local function buildSnapshot(player: Player): Snapshot?
	local money = moneyByPlayer[player]
	if not money or saveEnabledByPlayer[player] ~= true then
		return nil
	end
	local upgrades = getUpgrades(player)
	return {
		money = money.Value,
		upgrades = { oven = upgrades.oven, counter = upgrades.counter, display = upgrades.display },
	}
end

-- Écrit tous les attributs du joueur et met à jour le décor de sa parcelle.
-- Ne fait rien si le joueur n'est pas (ou plus) chargé.
local function refreshPlayer(player: Player)
	if moneyByPlayer[player] == nil then
		return
	end

	local data = plotsByPlayer[player]
	if not data then
		-- En attente de parcelle : aucun four prêt.
		player:SetAttribute("OvenLevel", 0)
		player:SetAttribute("CounterLevel", 0)
		player:SetAttribute("DisplayLevel", 0)
		player:SetAttribute("ReadyPizzas", 0)
		return
	end

	local upgrades = getUpgrades(player)
	player:SetAttribute("OvenLevel", upgrades.oven)
	player:SetAttribute("CounterLevel", upgrades.counter)
	player:SetAttribute("DisplayLevel", upgrades.display)
	player:SetAttribute("ReadyPizzas", data.readyPizzas)
	PlotBuilder.updateOvenLook(data.model, data.center, upgrades.oven)
	data.signLabel.Text = PlotBuilder.makeSignText(player.DisplayName, upgrades)
	data.prompt.Enabled = data.readyPizzas > 0
	for index, pizza in data.pizzas do
		PlotBuilder.setPizzaVisible(pizza, index <= data.readyPizzas)
	end
end

------------------------------------------------------------------------------
-- Monétisation (MarketplaceService)
------------------------------------------------------------------------------

-- Branche MonetizationService sur les données du jeu :
-- - grantCash : ajoute un pack d'argent au joueur (Developer Products "cash") ;
-- - savePlayer : sauvegarde tout de suite la fiche (avant de confirmer un achat à Roblox).
MonetizationService.init({
	grantCash = function(player: Player, amount: number): boolean
		local money = moneyByPlayer[player]
		if not money then
			return false
		end
		addMoney(player, math.floor(amount))
		return true
	end,
	savePlayer = function(player: Player): boolean
		local snapshot = buildSnapshot(player)
		if not snapshot then
			return false
		end
		return PlayerStore.save(player, snapshot, false)
	end,
})

------------------------------------------------------------------------------
-- Parcelles : en donner une, en libérer une
------------------------------------------------------------------------------

-- Donne une parcelle à un joueur et l'envoie dessus.
local function givePlot(player: Player, slot: number)
	usedSlots[slot] = true

	-- 1. On construit la parcelle et le four au niveau du joueur.
	local upgrades = getUpgrades(player)
	local center = getSlotCenter(slot)
	local plot, visuals = PlotBuilder.buildPlot(player.DisplayName, "Plot_" .. player.UserId, center, upgrades)
	plot.Parent = plotsFolder

	-- 2. On enregistre les données du joueur (la "vérité" du serveur).
	--    (On déclare "data" avant pour que l'invitation puisse le comparer.)
	--    L'invitation est posée sur la partie "base" du four : on retient sa position
	--    pour vérifier la distance du joueur qui sert.
	local promptParent = visuals.prompt.Parent
	local servePosition = if promptParent and promptParent:IsA("BasePart") then promptParent.Position else center

	local data: PlotData
	data = {
		slot = slot,
		center = center,
		servePosition = servePosition,
		model = plot,
		signLabel = visuals.signLabel,
		prompt = visuals.prompt,
		promptConnection = visuals.prompt.Triggered:Connect(function(who: any)
			-- 1. Type strict : l'invitation doit venir d'un vrai joueur.
			if typeof(who) ~= "Instance" then
				return
			end
			local whoInstance: Instance = who
			if not whoInstance:IsA("Player") then
				return
			end
			local servingPlayer: Player = whoInstance :: Player

			-- 2. Propriété de la parcelle : seul le propriétaire de CE four peut servir.
			if plotsByPlayer[servingPlayer] ~= data then
				return
			end

			-- 3. Anti-spam : une seule pizza servie toutes les Config.SERVE_COOLDOWN secondes.
			if not allowAction(servingPlayer, "serve", Config.SERVE_COOLDOWN) then
				return
			end

			-- 4. Rien à servir ?
			if data.readyPizzas < 1 then
				return
			end

			-- 5. Distance maximale : le joueur doit être près du four.
			if not isWithinDistance(servingPlayer, data.servePosition, Config.MAX_SERVE_DISTANCE) then
				return
			end

			-- 6. Vérification et modification dans le même fil, sans attente.
			data.readyPizzas -= 1
			local baseValue = Config.getPizzaValue(getUpgrades(servingPlayer).oven)
			local gain = math.floor(baseValue * MonetizationService.getCashMultiplier(servingPlayer))
			addMoney(servingPlayer, gain)
			refreshPlayer(servingPlayer)
		end),
		pizzas = visuals.pizzas,
		readyPizzas = 0,
		progressTenths = 0,
	}
	plotsByPlayer[player] = data

	-- 3. Le joueur apparaît sur sa parcelle, et y revient quand il réapparaît.
	local function moveCharacter(character: Model)
		character:PivotTo(CFrame.new(PlotBuilder.getSpawnPosition(center)))
	end
	if player.Character then
		moveCharacter(player.Character)
	end
	player.CharacterAdded:Connect(moveCharacter)

	-- 4. On met à jour les attributs et le décor : le four est prêt.
	refreshPlayer(player)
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

	-- 2. Charger la fiche du joueur (argent et trois niveaux).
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
		-- Fiche chargée : on reprend l'argent et les niveaux sauvegardés.
		money.Value = saved.money
		upgradesByPlayer[player] = {
			oven = saved.upgrades.oven,
			counter = saved.upgrades.counter,
			display = saved.upgrades.display,
		}
		saveEnabledByPlayer[player] = true
		player:SetAttribute("SaveFailed", false)
	else
		-- Chargement impossible : le joueur peut jouer, mais sa partie ne sera pas sauvegardée.
		upgradesByPlayer[player] = { oven = 1, counter = 1, display = 1 }
		saveEnabledByPlayer[player] = false
		-- Le HUD lit cet attribut pour prévenir le joueur.
		player:SetAttribute("SaveFailed", true)
	end

	-- 3. Gamepasses du joueur (lecture MarketplaceService, peut attendre).
	MonetizationService.loadPlayer(player)
	if not moneyByPlayer[player] then
		-- Le joueur est parti pendant la lecture des Gamepasses.
		MonetizationService.unloadPlayer(player)
		return
	end

	-- 4. Une parcelle libre ? Sinon, le joueur attend son tour.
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
	lastActionByPlayer[player] = nil
	MonetizationService.unloadPlayer(player)
	moneyByPlayer[player] = nil
	upgradesByPlayer[player] = nil
	saveEnabledByPlayer[player] = nil

	-- S'il attendait une parcelle, on le retire de la file d'attente.
	local waitingIndex = table.find(waitingPlayers, player)
	if waitingIndex then
		table.remove(waitingPlayers, waitingIndex)
	end

	local data = plotsByPlayer[player]
	if data then
		plotsByPlayer[player] = nil

		-- On déconnecte l'invitation avant de détruire la parcelle.
		data.promptConnection:Disconnect()

		-- On libère l'emplacement et on enlève la parcelle de la partie.
		usedSlots[data.slot] = nil
		data.model:Destroy()

		-- Une place vient de se libérer : on la donne au premier joueur qui attend.
		local nextPlayer = table.remove(waitingPlayers, 1)
		if nextPlayer then
			givePlot(nextPlayer, data.slot)
		end
	end

	-- 3. Sauvegarder les données et libérer le verrou de session.
	if canSave and snapshot then
		PlayerStore.save(player, snapshot, true)
	end
end

------------------------------------------------------------------------------
-- Achat d'une amélioration (demandé par le client, décidé par le serveur)
------------------------------------------------------------------------------

RequestUpgrade.OnServerEvent:Connect(function(player: Player, id: any)
	-- 0. Anti-spam : une seule demande par joueur toutes les Config.UPGRADE_COOLDOWN secondes.
	if not allowAction(player, "upgrade", Config.UPGRADE_COOLDOWN) then
		return
	end

	-- 1. Argument : type strict (typeof) et identifiant connu (liste blanche).
	if typeof(id) ~= "string" then
		return
	end
	local maxLevel = getMaxLevel(id)
	if not maxLevel then
		return
	end

	-- 2. Propriété de la parcelle : ce joueur doit avoir la sienne.
	local data = plotsByPlayer[player]
	if not data then
		return
	end

	-- 3. Distance maximale : le joueur doit être près de SA parcelle.
	if not isWithinDistance(player, data.center, Config.MAX_UPGRADE_DISTANCE) then
		return
	end

	-- 4. Le serveur vérifie le niveau maximal et calcule le prix lui-même.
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
	refreshPlayer(player)
end)

------------------------------------------------------------------------------
-- Cuisson : chaque four prépare des pizzas à intervalles réguliers
------------------------------------------------------------------------------

task.spawn(function()
	while true do
		task.wait(Config.PRODUCTION_TICK)

		-- On compte en dixièmes de seconde entiers : pas d'erreur d'arrondi.
		for player, data in plotsByPlayer do
			local upgrades = getUpgrades(player)
			local capacity = Config.getMaxReady(upgrades.display)
			-- Gamepasses (Cuisson rapide) et Rush Hour accélèrent la cuisson.
			local baseTenths = Config.getPizzaIntervalTenths(upgrades.counter)
			local cookMultiplier = MonetizationService.getCookTimeMultiplier(player)
			local intervalTenths = math.max(1, math.floor(baseTenths * cookMultiplier + 0.5))

			if data.readyPizzas >= capacity then
				-- Présentoir plein : le four s'arrête de cuire.
				data.progressTenths = 0
			else
				data.progressTenths += 1
				if data.progressTenths >= intervalTenths then
					data.progressTenths = 0
					data.readyPizzas += 1
					refreshPlayer(player)
				end
			end
		end
	end
end)

------------------------------------------------------------------------------
-- Sauvegarde automatique et arrêt du serveur (gérés par PlayerStore)
------------------------------------------------------------------------------

-- Sauvegarde automatique toutes les 2 min 30 s (uniquement les fiches chargées).
PlayerStore.startAutoSave(buildSnapshot)

-- À l'arrêt du serveur, sauvegarde tous les joueurs encore présents et attend la fin.
PlayerStore.bindToClose(buildSnapshot)

------------------------------------------------------------------------------
-- Démarrage : on branche les événements des joueurs
------------------------------------------------------------------------------

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)

-- Des joueurs peuvent déjà être présents quand le script démarre.
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

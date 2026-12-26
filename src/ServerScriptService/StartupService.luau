--!strict
--[[
	StartupService (module serveur)
	Contrats de lancement (chantier) des nouveaux joueurs :
	- à l'arrivée : valide les contrats « build »/« hire » déjà satisfaits (réparation d'un
	  état interrompu, récompense unique) ;
	- sur une parcelle « startup » : pose les repères du chantier (StartupSite), branche les
	  invitations (gravats, piquets, fondation offerte) et rafraîchit panneau + attributs ;
	- chaque interaction est validée côté serveur (propriétaire, parcelle, distance, contrat
	  actif, repère non déjà touché, anti-spam) : le client n'envoie aucune progression ;
	- une récompense est versée une seule fois, dans le même bloc synchrone que la validation
	  du contrat, puis sauvegardée immédiatement ; un repère touché seul est sauvegardé avec un
	  léger délai (et au plus tard au départ via l'instantané de PlayerService).
	Les anciens joueurs (startup.legacy) ne reçoivent jamais de récompense de contrat.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

local Config = require(Shared:WaitForChild("Config"))
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local Lifecycle = require(script.Parent:WaitForChild("Lifecycle"))
local EconomyService = require(script.Parent:WaitForChild("EconomyService"))
local SaveService = require(script.Parent:WaitForChild("SaveService"))
local ConstructionBuilder = require(script.Parent:WaitForChild("ConstructionBuilder"))
local StartupRules = require(script.Parent:WaitForChild("StartupRules"))
local StartupSite = require(script.Parent:WaitForChild("PlotBuilder"):WaitForChild("StartupSite"))

-- Bannière/son éphémères (payload < 200 octets) : l'état réel (argent, contrat) vient du serveur.
local RetentionNotice = Remotes:WaitForChild("RetentionNotice") :: UnreliableRemoteEvent

local StartupService = {}

-- Délai avant la sauvegarde d'une progression partielle (un repère touché, contrat non fini).
local SPOT_SAVE_DELAY = 1.5

-- Sauvegardes différées en attente (un seul délai par joueur).
local pendingSaves: { [Player]: boolean } = {}

local function notifyContract(player: Player, contract: StartupRules.Contract, reward: number)
	local message = if reward > 0 then string.format("+%d €", reward) else "Contrat validé"
	RetentionNotice:FireClient(player, "contract", "Contrat terminé : " .. contract.title, message)
end

-- Programme la sauvegarde différée de la progression du chantier (jamais pour un joueur non sauvegardable).
local function scheduleSave(player: Player)
	if GameState.saveEnabledByPlayer[player] ~= true or pendingSaves[player] then
		return
	end
	pendingSaves[player] = true
	task.delay(SPOT_SAVE_DELAY, function()
		pendingSaves[player] = nil
		if GameState.saveEnabledByPlayer[player] == true and GameState.startupByPlayer[player] ~= nil then
			if not SaveService.savePlayerNow(player) then
				warn(
					string.format(
						"Progression du chantier de %s non sauvegardée tout de suite (sauvegarde au départ)",
						player.Name
					)
				)
			end
		end
	end)
end

-- Vue du chantier d'un joueur pour StartupSite (panneau, repères, aperçu de fondation).
local function buildView(player: Player, state: StartupRules.StartupState): StartupSite.View
	local owned = GameState.getConstructions(player)
	local progress = StartupRules.getProgress(Config.Startup.LIST, state)
	local active = progress.active
	local touched: { [number]: boolean } = {}
	if active ~= nil and active.kind == "spots" then
		local raw = state.spots[active.id]
		if raw ~= nil then
			for index, value in raw do
				if value == true then
					touched[index] = true
				end
			end
		end
	end
	return {
		ownerName = player.DisplayName,
		step = progress.step,
		total = progress.total,
		allCompleted = active == nil,
		activeId = if active then active.id else "",
		title = if active then active.title else "Chantier terminé",
		description = if active then active.description else "",
		kind = if active then active.kind else "done",
		spotsKind = if active and active.spotsKind then active.spotsKind else "",
		spotsCount = progress.required,
		spotsTouched = touched,
		spotsDone = progress.done,
		freeConstruction = StartupRules.getFreeConstruction(active, owned),
		foundationOwned = owned.foundation == true,
		waiting = StartupRules.isWaiting(progress, owned),
	}
end

-- Niveaux des employés sous forme de table simple (clé -> niveau) pour StartupRules.
local function employeeLevels(player: Player): StartupRules.Employees
	local employees = GameState.getEmployees(player)
	return { chef = employees.chef, serveur = employees.serveur }
end

-- Construit la fondation dans le contexte de la parcelle (ne modifie ni possession ni contrat).
local function buildFoundation(data: GameState.PlotData): boolean
	local context: ConstructionBuilder.BuildContext = {
		plot = data.model,
		center = data.center,
		plotName = data.model.Name,
		ownerName = data.owner.DisplayName,
	}
	local ok, built, reason = pcall(ConstructionBuilder.build, "foundation", context)
	if not ok then
		warn(string.format("Fondation impossible à construire pour %s : %s", data.owner.Name, tostring(built)))
		return false
	end
	if built == nil or built.instance == nil then
		warn(string.format("Constructeur de fondation indisponible pour %s : %s", data.owner.Name, tostring(reason)))
		return false
	end
	return true
end

-- Construit la fondation si elle est possédée mais absente du modèle (reconnexion, réparation).
local function ensureFoundation(data: GameState.PlotData): boolean
	if data.model:FindFirstChild("Foundation") then
		return true
	end
	return buildFoundation(data)
end

local function disconnectSite(data: GameState.PlotData)
	local site = data.startupSite
	if site == nil then
		return
	end
	for _, connection in site.connections do
		Lifecycle.untrackPlot(data, connection)
		if connection.Connected then
			connection:Disconnect()
		end
	end
	table.clear(site.connections)
end

-- Invitation « Nettoyer » / « Repérer » d'un repère touché.
-- Toutes les vérifications sont refaites ici : rien ne vient du client.
local function onSpotTriggered(
	data: GameState.PlotData,
	contractId: string,
	spotIndex: number,
	anchor: BasePart,
	who: Player
)
	-- 1. Propriétaire de cette parcelle et parcelle de chantier.
	if GameState.plotsByPlayer[who] ~= data or data.plotKind ~= "startup" then
		return
	end
	-- 2. Distance vérifiée avec la position serveur du repère.
	if not GameState.isPlayerNear(who, anchor.Position, ServerConfig.STARTUP_INTERACT_DISTANCE) then
		return
	end
	-- 3. Anti-spam.
	local now = os.clock()
	if now - data.lastStartupAction < ServerConfig.STARTUP_ACTION_COOLDOWN then
		return
	end
	-- 4. Seul le contrat actif accepte un repère valide, une seule fois chacun.
	local state = GameState.getStartup(who)
	local outcome, reward = StartupRules.touchSpot(state, Config.Startup.LIST, contractId, spotIndex)
	if outcome == "ignored" then
		return
	end
	data.lastStartupAction = now

	-- 5. État, argent et affichage sont modifiés sans céder le pas (aucun doublon possible).
	if outcome == "completed" then
		if reward > 0 then
			GameState.addMoney(who, reward)
		end
		EconomyService.refreshPlayer(who)
		StartupService.refreshSite(data)
		local contract = Config.Startup.get(contractId)
		if contract ~= nil then
			notifyContract(who, contract :: any, reward)
		end
		-- Contrat validé : sauvegarde immédiate et critique (l'argent et le contrat sont dans le même instantané).
		if GameState.saveEnabledByPlayer[who] == true then
			if not SaveService.savePlayerNow(who) then
				warn(string.format("Contrat %s de %s non sauvegardé tout de suite", contractId, who.Name))
			end
		end
	else
		EconomyService.refreshPlayer(who)
		StartupService.refreshSite(data)
		scheduleSave(who)
	end
end

-- Invitation « Construire » de la fondation, offerte pendant le contrat first_stone.
local function onFoundationTriggered(data: GameState.PlotData, anchor: BasePart, who: Player)
	-- 1. Propriétaire, parcelle de chantier, distance et anti-spam.
	if GameState.plotsByPlayer[who] ~= data or data.plotKind ~= "startup" then
		return
	end
	if not GameState.isPlayerNear(who, anchor.Position, ServerConfig.STARTUP_INTERACT_DISTANCE) then
		return
	end
	local now = os.clock()
	if now - data.lastStartupAction < ServerConfig.STARTUP_ACTION_COOLDOWN then
		return
	end
	-- 2. La fondation n'est offerte que pendant le contrat actif qui la débloque (first_stone).
	local state = GameState.getStartup(who)
	local owned = GameState.getConstructions(who)
	local active = StartupRules.getActive(Config.Startup.LIST, state)
	if StartupRules.getFreeConstruction(active, owned) ~= "foundation" or owned.foundation == true then
		return
	end

	-- 3. Construction réelle d'abord : en cas d'échec, aucune construction ni contrat n'est validé.
	if not buildFoundation(data) then
		return
	end
	data.lastStartupAction = now

	-- 4. Construction possédée puis contrats validés dans l'ordre (first_stone : +20 €).
	owned.foundation = true
	local advanced, reward =
		StartupRules.reconcile(state, Config.Startup.LIST, owned, employeeLevels(who), GameState.getRecipes(who))
	if reward > 0 then
		GameState.addMoney(who, reward)
	end
	EconomyService.refreshPlayer(who)
	StartupService.refreshSite(data)
	for _, contract in advanced do
		notifyContract(who, contract, contract.reward)
	end
	if #advanced > 0 then
		if GameState.saveEnabledByPlayer[who] == true then
			if not SaveService.savePlayerNow(who) then
				warn(string.format("Contrats du chantier de %s non sauvegardés tout de suite", who.Name))
			end
		end
	else
		scheduleSave(who)
	end
end

-- (Re)construit le chantier de la parcelle (panneau, repères, fondation) et rebranche les invitations.
-- Les connexions précédentes sont retirées de Lifecycle puis déconnectées (aucun doublon).
function StartupService.refreshSite(data: GameState.PlotData)
	if data.plotKind ~= "startup" or GameState.plotsByPlayer[data.owner] ~= data then
		return
	end
	local player = data.owner
	disconnectSite(data)

	local owned = GameState.getConstructions(player)
	if owned.foundation == true then
		ensureFoundation(data)
	end

	local view = buildView(player, GameState.getStartup(player))
	local visuals = StartupSite.render(data.model, data.center, view)

	local existing = data.startupSite
	local rig: GameState.StartupSiteRig
	if existing == nil then
		local created: GameState.StartupSiteRig = { boardLabel = visuals.boardLabel, connections = {} }
		data.startupSite = created
		rig = created
	else
		existing.boardLabel = visuals.boardLabel
		rig = existing
	end
	for _, spec in visuals.prompts do
		local connection: RBXScriptConnection
		if spec.kind == "spot" and spec.contractId ~= nil and spec.index ~= nil then
			local contractId = spec.contractId
			local index = spec.index
			connection = spec.prompt.Triggered:Connect(function(who: Player)
				onSpotTriggered(data, contractId, index, spec.anchor, who)
			end)
		elseif spec.kind == "foundation" then
			connection = spec.prompt.Triggered:Connect(function(who: Player)
				onFoundationTriggered(data, spec.anchor, who)
			end)
		end
		if connection ~= nil then
			table.insert(rig.connections, Lifecycle.trackPlot(data, connection))
		end
	end
end

-- Prépare les repères du chantier d'une parcelle « startup » (appelé par PlotService.givePlot).
function StartupService.attachSite(data: GameState.PlotData)
	if data.plotKind ~= "startup" then
		return
	end
	data.startupSite = { boardLabel = nil, connections = {} }
	StartupService.refreshSite(data)
end

-- À l'arrivée du joueur (après le chargement de sa fiche, avant l'attribution de la parcelle) :
-- valide les contrats déjà satisfaits (réparation) et verse leur récompense une seule fois.
-- Peut céder le pas (sauvegarde) : l'appelant vérifie que le joueur est toujours là ensuite.
function StartupService.onPlayerLoaded(player: Player)
	local state = GameState.getStartup(player)
	if state.legacy == true then
		return
	end
	local owned = GameState.getConstructions(player)
	local advanced, reward =
		StartupRules.reconcile(state, Config.Startup.LIST, owned, employeeLevels(player), GameState.getRecipes(player))
	if #advanced == 0 then
		return
	end
	if reward > 0 then
		GameState.addMoney(player, reward)
	end
	EconomyService.refreshPlayer(player)
	for _, contract in advanced do
		notifyContract(player, contract, contract.reward)
	end
	if GameState.saveEnabledByPlayer[player] == true then
		if not SaveService.savePlayerNow(player) then
			warn(string.format("Contrats du chantier de %s non sauvegardés à l'arrivée", player.Name))
		end
	end
end

-- Libère la sauvegarde différée éventuelle d'un joueur qui part (appelé par PlayerService).
function StartupService.releasePlayer(player: Player)
	pendingSaves[player] = nil
end

return StartupService

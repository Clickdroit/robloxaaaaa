--!strict
--[[
	PlotService (module serveur)
	Gestion des parcelles :
	- emplacement libre, construction (PlotBuilder), sessions clients / employés, invitations du four
	  et du présentoir (connexions suivies par Lifecycle) ;
	- destruction complète d'une parcelle (départ du joueur ou reset de Prestige) ;
	- terrasse (tables ajoutées lors de l'amélioration) et déplacement du personnage sur la parcelle.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")
local Config = require(Shared:WaitForChild("Config"))
local ServerStorage = game:GetService("ServerStorage")
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))

local PlotBuilder = require(script.Parent:WaitForChild("PlotBuilder"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local EmployeeService = require(script.Parent:WaitForChild("EmployeeService"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local Lifecycle = require(script.Parent:WaitForChild("Lifecycle"))
local AmbianceService = require(script.Parent:WaitForChild("AmbianceService"))
local OvenService = require(script.Parent:WaitForChild("OvenService"))
local EconomyService = require(script.Parent:WaitForChild("EconomyService"))
local ConstructionService = require(script.Parent:WaitForChild("ConstructionService"))
local ConstructionSlotService = require(script.Parent:WaitForChild("ConstructionSlotService"))
local RestaurantService = require(script.Parent:WaitForChild("RestaurantService"))
local NetworkRouter = require(script.Parent:WaitForChild("NetworkRouter"))
local PlotSelectionRules = require(script.Parent:WaitForChild("PlotSelectionRules"))

local PlotSelectionState = Remotes:WaitForChild("PlotSelectionState") :: RemoteEvent
local RequestPlotSelect = Remotes:WaitForChild("RequestPlotSelect") :: RemoteEvent

local PlotService = {}

-- Dossier où l'on range les parcelles (il existe déjà dans Workspace).
local plotsFolder = workspace:WaitForChild("Plots")

local groundInitialized = false
local remoteRegistered = false

-- Centre de la parcelle pour un emplacement donné (grille 2x4, façade orientée +Z).
local function getSlotCenter(slot: number): Vector3
	local x, y, z = Config.PlotLayout.getSlotCoords(slot)
	return Vector3.new(x, y, z)
end

local function buildSelectionPayload(player: Player, notice: string?)
	local ownerNamesBySlot: { [number]: string } = {}
	for owner, data in GameState.plotsByPlayer do
		ownerNamesBySlot[data.slot] = owner.DisplayName
	end

	local ownPlot = GameState.plotsByPlayer[player]
	if ownPlot then
		return {
			mode = "assigned",
			assignedSlot = ownPlot.slot,
			slots = PlotSelectionRules.buildSlotStates(GameState.usedSlots, ownerNamesBySlot, Config.MAX_PLOTS),
			queuePosition = 0,
			queueCount = #GameState.waitingPlayers,
			notice = notice,
		}
	end

	local queuePos = table.find(GameState.waitingPlayers, player) or 0
	local hasFree = PlotService.findFreeSlot() ~= nil
	local mode = if not hasFree or queuePos > 1 then "waiting" else "select"
	return {
		mode = mode,
		assignedSlot = 0,
		slots = PlotSelectionRules.buildSlotStates(GameState.usedSlots, ownerNamesBySlot, Config.MAX_PLOTS),
		queuePosition = queuePos,
		queueCount = #GameState.waitingPlayers,
		notice = notice,
	}
end

function PlotService.sendSelectionState(player: Player, notice: string?)
	if player.Parent ~= Players then
		return
	end
	PlotSelectionState:FireClient(player, buildSelectionPayload(player, notice))
end

function PlotService.broadcastSelectionState()
	for _, other in Players:GetPlayers() do
		if GameState.moneyByPlayer[other] and not GameState.plotsByPlayer[other] then
			PlotService.sendSelectionState(other)
		end
	end
end

-- Appelé une seule fois par le bootstrap, avant toute construction de parcelle.
function PlotService.init()
	if not groundInitialized then
		groundInitialized = true
		local ground = workspace:WaitForChild("World"):WaitForChild("Ground")
		if ground:IsA("BasePart") then
			local neededWidth: number = Config.PlotLayout.GRID_COLS * Config.PlotLayout.PLOT_SPACING_X + 120
			local neededDepth: number = Config.PlotLayout.GRID_ROWS * Config.PlotLayout.PLOT_SPACING_Z + 120
			local newX = math.max(ground.Size.X, neededWidth)
			local newZ = math.max(ground.Size.Z, neededDepth)
			if newX ~= ground.Size.X or newZ ~= ground.Size.Z then
				ground.Size = Vector3.new(newX, ground.Size.Y, newZ)
			end
		end
	end

	if not remoteRegistered then
		remoteRegistered = true
		NetworkRouter.register({
			name = "RequestPlotSelect",
			remote = RequestPlotSelect,
			cooldown = 0.4,
			lock = "plotSelect",
			validate = function(_player: Player, args: NetworkRouter.Args): { any }?
				if args.n ~= 1 then
					return nil
				end
				local rawSlot = args[1]
				if not PlotSelectionRules.isValidSlot(rawSlot, Config.MAX_PLOTS) then
					return nil
				end
				return { rawSlot }
			end,
			handler = function(player: Player, slotArg: any)
				local slot = slotArg :: number
				if not GameState.moneyByPlayer[player] then
					return
				end

				local okClaim, reason = PlotSelectionRules.validateAndClaim(
					GameState.usedSlots,
					GameState.plotsByPlayer,
					GameState.waitingPlayers,
					player,
					slot,
					Config.MAX_PLOTS
				)
				if not okClaim then
					if reason == "already_owns_plot" then
						PlotService.sendSelectionState(player)
					elseif reason == "queue_blocked" then
						PlotService.sendSelectionState(player, "Une file d'attente est en cours, patiente un instant.")
					elseif reason == "slot_taken" then
						PlotService.sendSelectionState(player, "Ce terrain vient d'être pris par un autre joueur.")
					end
					return
				end

				local ok, err = pcall(PlotService.givePlot, player, slot)
				if not ok then
					GameState.usedSlots[slot] = nil
					warn(string.format("Attribution du terrain %d impossible pour %s : %s", slot, player.Name, tostring(err)))
					PlotService.sendSelectionState(player, "Impossible d'attribuer ce terrain, réessaie.")
					return
				end

				PlotSelectionRules.finishSelection(GameState.waitingPlayers, player)
				PlotService.sendSelectionState(player)
				PlotService.broadcastSelectionState()
			end,
		})
	end
end

-- Trouve un emplacement libre. Renvoie nil si toutes les parcelles sont prises.
function PlotService.findFreeSlot(): number?
	for slot = 1, Config.MAX_PLOTS do
		if not GameState.usedSlots[slot] then
			return slot
		end
	end
	return nil
end

-- Ajoute les tables de terrasse manquantes pour le niveau d'amélioration donné
-- et met à jour les places des clients (le Serveur PNJ et les nouveaux clients en profitent).
function PlotService.applyTerraceLevel(data: GameState.PlotData, terraceLevel: number)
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

-- Déconnecte toutes les invitations / tables sales (via Lifecycle), retire les employés /
-- clients / tables sales et détruit la parcelle.
-- Sert au départ d'un joueur et à la reconstruction complète lors d'un Prestige.
function PlotService.destroyPlotRuntime(data: GameState.PlotData)
	-- Animations de construction en cours : les arrêter avant de détruire la parcelle
	-- (la progression est déjà sauvegardée, l'animation est purement visuelle).
	ConstructionService.releasePlot(data)

	-- 1. Toutes les connexions de la parcelle (invitations four, présentoir, tables sales).
	Lifecycle.cleanupPlot(data)

	-- 2. Tables sales : modèles d'assiettes et nettoyage.
	local dirtyNames: { string } = {}
	for tableName in data.dirtyTables do
		table.insert(dirtyNames, tableName)
	end
	for _, tableName in dirtyNames do
		AmbianceService.clearDirtyTable(data, tableName, false)
	end

	-- 3. Employés PNJ, clients PNJ et modèle de la parcelle.
	EmployeeService.destroySession(data.employeeSession)
	CustomerService.destroySession(data.session)
	if data.model and data.model.Parent then
		data.model:Destroy()
	end
end

-- Envoie le personnage du joueur devant le four de sa parcelle (s'il en a une).
function PlotService.moveCharacterToPlot(player: Player, character: Model)
	CustomerService.setPlayerCollisionGroup(character)
	local data = GameState.plotsByPlayer[player]
	if data then
		character:PivotTo(CFrame.new(PlotBuilder.getSpawnPosition(data.center)))
	end
end

-- Construit la parcelle et toutes ses sessions. En cas d'erreur, nettoie ce qui a déjà été créé.
local function buildPlotData(player: Player, slot: number): GameState.PlotData
	local center = getSlotCenter(slot)
	local plot: Model? = nil
	local session: CustomerService.Session? = nil
	local employeeSession: EmployeeService.Session? = nil
	local data: GameState.PlotData? = nil

	local ok, err = pcall(function()
		-- 1. Ancien joueur migré (startup.legacy) : restaurant complet d'origine. Nouveau joueur :
		--    terrain totalement vide (ni bâtiment, ni four, ni comptoir, ni présentoir, ni table).
		local legacyPlot = GameState.getStartup(player).legacy == true
		local builtPlot: Model
		local visuals: PlotBuilder.PlotVisuals? = nil
		if legacyPlot then
			builtPlot, visuals = PlotBuilder.buildPlot(
				player.DisplayName,
				"Plot_" .. player.UserId,
				center,
				GameState.makePlotUpgrades(player)
			)
		else
			builtPlot = PlotBuilder.buildStartupPlot(player.DisplayName, "Plot_" .. player.UserId, center)
		end
		plot = builtPlot
		builtPlot.Parent = plotsFolder

		-- 2. On enregistre les données du joueur (la "vérité" du serveur).
		local plotData = {} :: GameState.PlotData
		data = plotData
		plotData.owner = player
		plotData.slot = slot
		plotData.center = center
		plotData.model = builtPlot
		plotData.plotKind = if legacyPlot then "legacy" else "startup"
		plotData.restaurantOpen = legacyPlot
		plotData.signLabel = if visuals then visuals.signLabel else nil
		plotData.cookPrompt = if visuals then visuals.cookPrompt else nil
		plotData.takePrompt = if visuals then visuals.takePrompt else nil
		plotData.cookAnchor = if visuals then visuals.cookAnchor else nil
		plotData.takeAnchor = if visuals then visuals.takeAnchor else nil
		plotData.statusLabel = if visuals then visuals.statusLabel else nil
		plotData.pizzas = if visuals then visuals.pizzas else {}
		plotData.lastStartupAction = 0
		plotData.lastConstructionAction = 0
		plotData.readyPizzas = {}
		plotData.takenTickets = {}
		plotData.waiterTickets = {}
		plotData.cooking = nil
		plotData.payments = {}
		plotData.lastCookAction = 0
		plotData.lastTakeAction = 0
		plotData.lastServeAction = 0
		plotData.lastCleanAction = 0
		plotData.dirtyTables = {}
		plotData.recentOutcomes = {}
		plotData.shiftStartedAt = os.clock()
		plotData.ambianceScore = 0.5
		plotData.ambianceStars = ServerConfig.getAmbianceStars(0.5)
		plotData.ambianceSignature = ""

		-- Clients PNJ : les rappels retombent sur OvenService (le serveur reste seul juge).
		local newSession = CustomerService.createSession(builtPlot, center, {
			onCustomerSpawned = function()
				OvenService.refreshOven(plotData)
			end,
			onServeRequested = function(customer, who)
				OvenService.onServeRequested(plotData, customer, who)
			end,
			onEatingFinished = function(customer)
				OvenService.onEatingFinished(plotData, customer)
			end,
			onCustomerRemoved = function(customer, reason)
				OvenService.onCustomerRemoved(plotData, customer, reason)
			end,
		})
		session = newSession
		plotData.session = newSession

		-- Les clients commandent parmi les recettes débloquées par le propriétaire.
		CustomerService.setOrders(newSession, Config.getUnlockedOrders(GameState.getRecipes(player)))

		-- Session des employés PNJ : le Chef et le Serveur ne font qu'obéir aux rappels ci-dessous.
		local newEmployeeSession = EmployeeService.createSession(builtPlot, center, {
			findCookableOrder = function()
				local customer = OvenService.findPendingCustomer(plotData)
				if not customer then
					return nil
				end
				return { ticketId = customer.ticketId, order = customer.order }
			end,
			startCooking = function(ticketId: number, order: Config.Order): boolean
				return OvenService.startCookingJob(plotData, ticketId, order)
			end,
			findDeliverable = function()
				return OvenService.findDeliverable(plotData)
			end,
			takeReady = function(ticketId: number): boolean
				return OvenService.takeReadyForEmployee(plotData, ticketId)
			end,
			deliver = function(ticketId: number): boolean
				return OvenService.deliverForEmployee(plotData, ticketId)
			end,
		}, if legacyPlot then "legacy" else "startup")
		employeeSession = newEmployeeSession
		plotData.employeeSession = newEmployeeSession

		-- Employés achetés (sauvegardés) : on pose leurs PNJ sur la parcelle.
		local employees = GameState.getEmployees(player)
		EmployeeService.setEmployeeLevel(newEmployeeSession, "chef", employees.chef)
		EmployeeService.setEmployeeLevel(newEmployeeSession, "serveur", employees.serveur)
		local prestige = GameState.getPrestige(player)
		EmployeeService.setSpeedMultiplier(
			newEmployeeSession,
			Config.getPrestigeEmployeeSpeedMultiplier(prestige.perks)
		)
	end)

	if not ok then
		-- Nettoyage de ce qui a déjà été créé avant de relancer l'erreur.
		if employeeSession then
			EmployeeService.destroySession(employeeSession)
		end
		if session then
			CustomerService.destroySession(session)
		end
		if plot and plot.Parent then
			plot:Destroy()
		end
		error(err, 0)
	end
	return data :: GameState.PlotData
end

-- Donne une parcelle à un joueur et l'envoie dessus. En cas d'échec, tout est nettoyé
-- (connexions, sessions, modèle, emplacement) puis l'erreur est relancée pour que
-- l'appelant (Prestige) puisse restaurer l'état d'avant.
function PlotService.givePlot(player: Player, slot: number)
	GameState.usedSlots[slot] = true

	local ok, err = pcall(function()
		local data = buildPlotData(player, slot)

		-- 3. On enregistre la parcelle du joueur, puis on branche ses invitations :
		--    - parcelle legacy : four et présentoir (connexions suivies par Lifecycle) ;
		--    - parcelle startup : constructions possédées reconstruites à l'identique (aucune
		--      animation rejouée), emplacements restants posés, puis ouverture éventuelle du
		--      restaurant (four + comptoir + présentoir).
		GameState.plotsByPlayer[player] = data
		if data.plotKind == "legacy" then
			local cookPrompt = data.cookPrompt
			local takePrompt = data.takePrompt
			if cookPrompt then
				Lifecycle.trackPlot(
					data,
					cookPrompt.Triggered:Connect(function(who: Player)
						OvenService.onCookPrompt(data, who)
					end)
				)
			end
			if takePrompt then
				Lifecycle.trackPlot(
					data,
					takePrompt.Triggered:Connect(function(who: Player)
						OvenService.onTakePrompt(data, who)
					end)
				)
			end
		else
			ConstructionService.ensureOwned(data)
			ConstructionSlotService.refreshPads(data)
			RestaurantService.sync(data)
		end

		-- 4. Le joueur apparaît sur sa parcelle (il y revient à chaque réapparition via PlayerService).
		if player.Character then
			PlotService.moveCharacterToPlot(player, player.Character)
		end

		-- 5. On met à jour les attributs et le décor (four prêt sur une parcelle legacy, attributs
		--    du chantier sur une parcelle startup).
		EconomyService.refreshPlayer(player)
		AmbianceService.applyAmbiance(data, true)
	end)

	if not ok then
		local data = GameState.plotsByPlayer[player]
		GameState.plotsByPlayer[player] = nil
		if data then
			PlotService.destroyPlotRuntime(data)
		end
		GameState.usedSlots[slot] = nil
		error(err, 0)
	end
end

return PlotService

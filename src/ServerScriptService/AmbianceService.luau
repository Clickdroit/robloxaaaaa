--!strict
--[[
	AmbianceService (module serveur)
	Ambiance d'une parcelle : propreté des tables, déco et vitesse de service.
	- calcule le score d'ambiance (0..1) et la note (1..5) ;
	- pousse les attributs du propriétaire, la note du classement, la fréquence des clients
	  et la chance de VIP ;
	- gère les tables sales (assiettes à débarrasser) et l'invitation « Débarrasser » ;
	- boucle d'entretien (1 s) : nettoyage automatique et rafraîchissement de l'ambiance.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

-- Tous les require() sont regroupés ici, avant les RemoteEvents.
local Config = require(Shared:WaitForChild("Config"))
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local EventService = require(script.Parent:WaitForChild("EventService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local Lifecycle = require(script.Parent:WaitForChild("Lifecycle"))

-- Bannière/son éphémères (payload < 400 octets) : perte sans conséquence.
local RetentionNotice = Remotes:WaitForChild("RetentionNotice") :: UnreliableRemoteEvent

local AmbianceService = {}

local maintenanceStarted = false

-- Vrai pendant le rush d'ouverture (les premières minutes d'une pizzeria neuve).
local function isOpeningRush(data: GameState.PlotData): boolean
	return os.clock() - data.shiftStartedAt < ServerConfig.EARLY_OPENING_RUSH_SECONDS
end

-- Score de service (0..1) : moyenne des derniers clients servis / partis sans payer.
local function computeServiceScore(data: GameState.PlotData): number
	local outcomes = data.recentOutcomes
	if #outcomes == 0 then
		return ServerConfig.Ambiance.neutralService
	end
	local total = 0
	for _, value in outcomes do
		total += value
	end
	return total / #outcomes
end

-- Propreté (0..1) : part des tables sans assiettes sales.
local function computeCleanliness(data: GameState.PlotData): number
	local totalTables = math.max(1, Config.getTerraceTables(GameState.getUpgrades(data.owner).terrace))
	local dirtyCount = 0
	for _ in data.dirtyTables do
		dirtyCount += 1
	end
	return math.clamp(1 - dirtyCount / totalTables, 0, 1)
end

-- Recalcule l'ambiance de la parcelle et pousse les attributs, la note du classement,
-- la fréquence des clients et la chance de VIP. force = true pousse toujours les attributs.
function AmbianceService.applyAmbiance(data: GameState.PlotData, force: boolean?)
	local player = data.owner
	if GameState.plotsByPlayer[player] ~= data then
		return
	end
	local upgrades = GameState.getUpgrades(player)
	local prestige = GameState.getPrestige(player)
	local recipes = GameState.getRecipes(player)
	local extraRecipes = 0
	for _, recipeId in Config.RECIPE_IDS do
		if recipes[recipeId] == true and Config.Recipes[recipeId].unlockCost > 0 then
			extraRecipes += 1
		end
	end
	local decorScore = ServerConfig.getDecorScore(upgrades :: { [string]: number }, extraRecipes, prestige.rebirths)
	local serviceScore = computeServiceScore(data)
	local cleanliness = computeCleanliness(data)
	local score = ServerConfig.getAmbianceScore(serviceScore, cleanliness, decorScore)
	local stars = ServerConfig.getAmbianceStars(score)
	data.ambianceScore = score
	data.ambianceStars = stars

	local signature = string.format("%.3f|%.3f|%.3f", score, stars, cleanliness)
	if force == true or signature ~= data.ambianceSignature then
		data.ambianceSignature = signature
		-- Détail lisible de la note : ce qui la fait monter (service, propreté, décor) ou baisser.
		player:SetAttribute("ServiceScore", math.floor(serviceScore * 100 + 0.5))
		player:SetAttribute("Cleanliness", math.floor(cleanliness * 100 + 0.5))
		player:SetAttribute("DecorScore", math.floor(decorScore * 100 + 0.5))
		LeaderboardService.setAmbiance(player, score)
	end

	-- Fréquence des clients et chance de VIP : ambiance × événement en cours (Rush = plus de
	-- clients, Heure VIP = plus de VIP) × note globale (4,5 ★ et plus = plus de VIP).
	local ratingAverage = LeaderboardService.getReputationInfo(player).average
	local spawnInterval = ServerConfig.getCustomerSpawnInterval(score, isOpeningRush(data))
		* EventService.getSpawnIntervalMultiplier()
	local vipFactor = EventService.getVipChanceMultiplier() * ServerConfig.getRatingVipFactor(ratingAverage)
	CustomerService.setSpawnInterval(data.session, spawnInterval)
	CustomerService.setVipChance(data.session, ServerConfig.getVipChance(score, vipFactor))
end

-- Ajoute le résultat d'un client (service ou abandon) à l'historique puis recalcule l'ambiance.
function AmbianceService.recordOutcome(data: GameState.PlotData, outcome: number)
	table.insert(data.recentOutcomes, math.clamp(outcome, 0, 1))
	while #data.recentOutcomes > ServerConfig.Ambiance.historySize do
		table.remove(data.recentOutcomes, 1)
	end
	AmbianceService.applyAmbiance(data)
end

-- Enlève les assiettes sales d'une table (débarrassage à la main ou automatique).
function AmbianceService.clearDirtyTable(data: GameState.PlotData, tableName: string, refresh: boolean)
	local dirty = data.dirtyTables[tableName]
	if not dirty then
		return
	end
	data.dirtyTables[tableName] = nil
	if dirty.connection then
		Lifecycle.untrackPlot(data, dirty.connection)
		dirty.connection:Disconnect()
	end
	if dirty.model and dirty.model.Parent then
		dirty.model:Destroy()
	end
	if refresh then
		AmbianceService.applyAmbiance(data)
	end
end

-- Le propriétaire débarrasse une table à la main (ProximityPrompt « Débarrasser »).
local function onCleanPrompt(data: GameState.PlotData, tableName: string, who: Player)
	if GameState.plotsByPlayer[who] ~= data then
		return
	end
	local dirty = data.dirtyTables[tableName]
	if not dirty or not dirty.model.Parent then
		return
	end
	local position = if dirty.model.PrimaryPart
		then dirty.model.PrimaryPart.Position
		else dirty.model:GetPivot().Position
	if not GameState.isPlayerNear(who, position, ServerConfig.Ambiance.cleanPromptDistance + 4) then
		return
	end
	local now = os.clock()
	if now - data.lastCleanAction < ServerConfig.UPGRADE_COOLDOWN then
		return
	end
	data.lastCleanAction = now
	AmbianceService.clearDirtyTable(data, tableName, true)
	RetentionNotice:FireClient(who, "clean", "Table débarrassée !", "Propreté au top : ta note d'ambiance grimpe.")
end

-- Crée de petites assiettes sales sur la table d'un client parti (avec invitation « Débarrasser »).
function AmbianceService.markTableDirty(data: GameState.PlotData, tableName: string)
	if data.dirtyTables[tableName] then
		return
	end
	-- Recherche récursive : tables du chantier enfants de Tables/Terrace/DiningRoom, tables
	-- de l'ancien jeu (DiningTable<n>) à la racine de la parcelle.
	local tableModel = data.model:FindFirstChild(tableName, true)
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
	prompt.MaxActivationDistance = ServerConfig.Ambiance.cleanPromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = stack

	-- Connexion suivie par Lifecycle : déconnectée au nettoyage de la table ou à la destruction de la parcelle.
	local connection = Lifecycle.trackPlot(
		data,
		prompt.Triggered:Connect(function(who: Player)
			onCleanPrompt(data, tableName, who)
		end)
	)

	data.dirtyTables[tableName] = {
		model = dishes,
		connection = connection,
		cleanAt = os.clock() + ServerConfig.Ambiance.dirtyDurationSeconds,
	}
	AmbianceService.applyAmbiance(data)
end

-- Chaque seconde : on débarrasse les tables laissées trop longtemps et on rafraîchit
-- l'ambiance (fin du rush d'ouverture, changement d'événement, décor).
function AmbianceService.startMaintenance()
	if maintenanceStarted then
		return
	end
	maintenanceStarted = true

	task.spawn(function()
		while true do
			task.wait(1)
			local now = os.clock()
			for _, data in GameState.plotsByPlayer do
				if GameState.plotsByPlayer[data.owner] == data then
					local expired: { string } = {}
					for tableName, dirty in data.dirtyTables do
						if now >= dirty.cleanAt then
							table.insert(expired, tableName)
						end
					end
					for _, tableName in expired do
						AmbianceService.clearDirtyTable(data, tableName, true)
					end
					AmbianceService.applyAmbiance(data)
				end
			end
		end
	end)
end

return AmbianceService

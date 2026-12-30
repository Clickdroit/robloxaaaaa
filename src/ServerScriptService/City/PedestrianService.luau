--!strict
--[[
	City.PedestrianService (module serveur)
	Gère les piétons de ville, indépendants des clients et employés des pizzerias :
	- valide les itinéraires (PedestrianRules.validateRoute) : trottoirs et place
	  uniquement, aucun obstacle ni parcelle traversés, arrêts bornés ;
	- répartit les PNJ (PedestrianRules.planPedestrians) dans la limite du plafond ;
	- construit les modèles (CityModels.buildPedestrian) dans
	  Workspace.City.Pedestrians et pose RouteId, StartFraction et Seed ;
	- tient un registre pour supprimer proprement un PNJ ou tout nettoyer.
	Le déplacement est déterministe et calculé côté client (CityController) à
	partir de l'horaire partagé (PedestrianRules) : aucun script par PNJ, aucune
	boucle serveur, aucun PathfindingService pour ces trajets urbains simples.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local CityRules = Shared:WaitForChild("City")
local PedestrianRules = require(CityRules:WaitForChild("PedestrianRules"))
local CityModels = require(script.Parent:WaitForChild("CityModels"))

local CityConfig = Config.City
local PedestrianService = {}

local started = false
local pedestriansFolder: Folder? = nil
local registry: { [Model]: any } = {}
local connections: { [Model]: RBXScriptConnection } = {}
local pedestrianCount = 0

-- Configuration complète attendue par PedestrianRules (zones + parcelles).
local function buildRuleConfig(): any
	local ped = CityConfig.Pedestrians
	return {
		walkSpeed = ped.walkSpeed,
		bodyHalf = ped.bodyHalf,
		maxWaitSeconds = ped.maxWaitSeconds,
		walkable = ped.walkable,
		obstacles = ped.obstacles,
		plots = CityConfig.PLOTS,
	}
end

local function findRoute(routeId: string): any?
	for _, route in CityConfig.Pedestrians.routes do
		if route.id == routeId then
			return route
		end
	end
	return nil
end

local function ensureFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

-- Supprime un piéton et libère ses références (registre + connexion de nettoyage).
function PedestrianService.destroyPedestrian(model: Model)
	local entry = registry[model]
	if entry then
		local connection = connections[model]
		if connection then
			connections[model] = nil
			if connection.Connected then
				connection:Disconnect()
			end
		end
		registry[model] = nil
		if entry.routeId then
			pedestrianCount = math.max(0, pedestrianCount - 1)
		end
	end
	if model.Parent then
		model:Destroy()
	end
	Workspace:SetAttribute("CityPedestrianCount", pedestrianCount)
end

function PedestrianService.init()
	if started then
		return
	end
	started = true

	local ruleConfig = buildRuleConfig()
	local validRoutes: { [string]: boolean } = {}
	for _, route in CityConfig.Pedestrians.routes do
		local errors = PedestrianRules.validateRoute(route, ruleConfig)
		if #errors == 0 then
			validRoutes[route.id] = true
		else
			for _, err in errors do
				warn("PedestrianService : " .. err)
			end
		end
	end

	local cityFolder = ensureFolder(Workspace, "City")
	local folder = ensureFolder(cityFolder, "Pedestrians")
	pedestriansFolder = folder

	local planned = PedestrianRules.planPedestrians(CityConfig.Pedestrians)
	for _, plan in planned do
		local route = findRoute(plan.routeId)
		if route and validRoutes[route.id] then
			local seed = plan.routeIndex * 17 + 3
			local model = CityModels.buildPedestrian(plan.id, seed)
			model:SetAttribute("RouteId", plan.routeId)
			model:SetAttribute("StartFraction", plan.startFraction)
			model.Parent = folder
			registry[model] = { routeId = plan.routeId, seed = seed }
			pedestrianCount += 1
			-- Si le modèle est détruit par un autre système, le registre suit.
			connections[model] = model.Destroying:Connect(function()
				local connection = connections[model]
				if connection then
					connections[model] = nil
					connection:Disconnect()
				end
				registry[model] = nil
				pedestrianCount = math.max(0, pedestrianCount - 1)
				Workspace:SetAttribute("CityPedestrianCount", pedestrianCount)
			end)
		end
	end
	Workspace:SetAttribute("CityPedestrianCount", pedestrianCount)
end

function PedestrianService.getPedestrianCount(): number
	return pedestrianCount
end

-- Supprime tous les piétons et leurs connexions.
function PedestrianService.destroyAll()
	for model in registry do
		PedestrianService.destroyPedestrian(model)
	end
	registry = {}
	connections = {}
	pedestrianCount = 0
	Workspace:SetAttribute("CityPedestrianCount", 0)
	if pedestriansFolder then
		pedestriansFolder:Destroy()
		pedestriansFolder = nil
	end
	started = false
end

return PedestrianService

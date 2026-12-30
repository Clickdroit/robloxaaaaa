--!strict
--[[
	City.TrafficService (module serveur)
	Met en place les véhicules décoratifs de la ville :
	- valide les itinéraires de CityConfig.Traffic (TrafficRules.validateRoute) ;
	- répartit les véhicules (TrafficRules.planVehicles) dans la limite du plafond
	  et de l'espacement minimal ;
	- construit les modèles (CityModels.buildVehicle) dans Workspace.City.Traffic
	  et pose les attributs de synchronisation (RouteId, StartOffset, Seed) ;
	- publie l'époque partagée (Workspace.CityTrafficEpoch) : le client calcule
	  ensuite la position de chaque véhicule à partir de l'heure serveur
	  (workspace:GetServerTimeNow()), avec TrafficRules.getVehicleState.
	Aucune IA, aucune physique, aucune réplication de CFrame : le trajet est
	entièrement déterministe et identique pour tous les joueurs.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local CityRules = Shared:WaitForChild("City")
local TrafficRules = require(CityRules:WaitForChild("TrafficRules"))
local CityModels = require(script.Parent:WaitForChild("CityModels"))

local CityConfig = Config.City
local TrafficService = {}

local started = false
local vehiclesFolder: Folder? = nil
local vehicleCount = 0

-- Configuration complète attendue par TrafficRules (chaussées + parcelles).
local function buildRuleConfig(): any
	local traffic = CityConfig.Traffic
	return {
		maxVehicles = traffic.maxVehicles,
		defaultSpeed = traffic.defaultSpeed,
		minGap = traffic.minGap,
		cornerRadius = traffic.cornerRadius,
		fadeDistance = traffic.fadeDistance,
		vehicleHalfWidth = traffic.vehicleHalfWidth,
		roads = traffic.roads,
		intersections = traffic.intersections,
		colors = traffic.colors,
		routes = traffic.routes,
		plots = CityConfig.PLOTS,
	}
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

function TrafficService.init()
	if started then
		return
	end
	started = true

	local ruleConfig = buildRuleConfig()
	for _, route in CityConfig.Traffic.routes do
		local errors = TrafficRules.validateRoute(route, ruleConfig)
		for _, err in errors do
			warn("TrafficService : " .. err)
		end
	end

	local cityFolder = ensureFolder(Workspace, "City")
	local folder = ensureFolder(cityFolder, "Traffic")
	vehiclesFolder = folder

	local planned = TrafficRules.planVehicles(ruleConfig)
	local colors = CityConfig.Traffic.colors
	for _, vehicle in planned do
		local color = colors[vehicle.colorIndex] or { r = 0.72, g = 0.22, b = 0.2 }
		local model = CityModels.buildVehicle(vehicle.id, color, vehicle.seed)
		model:SetAttribute("RouteId", vehicle.routeId)
		model:SetAttribute("StartOffset", vehicle.startOffset)
		model:SetAttribute("VehicleSpeed", vehicle.speed)
		model.Parent = folder
	end
	vehicleCount = #planned

	-- Époque partagée : tous les clients calculent la même position au même instant.
	Workspace:SetAttribute("CityTrafficEpoch", Workspace:GetServerTimeNow())
	Workspace:SetAttribute("CityVehicleCount", vehicleCount)
end

function TrafficService.getVehicleCount(): number
	return vehicleCount
end

-- Supprime tous les véhicules (arrêt du serveur ou nettoyage de test).
function TrafficService.destroyAll()
	if vehiclesFolder then
		vehiclesFolder:ClearAllChildren()
	end
	vehicleCount = 0
	Workspace:SetAttribute("CityVehicleCount", 0)
	if vehiclesFolder then
		vehiclesFolder:Destroy()
		vehiclesFolder = nil
	end
	started = false
end

return TrafficService

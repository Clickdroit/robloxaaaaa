--!strict
--[[
	CityController (contrôleur client)
	Anime localement la ville vivante, sans aucune décision de jeu :
	- véhicules : position et cap calculés à partir des attributs répliqués
	  (RouteId, StartOffset), de l'époque partagée Workspace.CityTrafficEpoch et
	  de Workspace:GetServerTimeNow(), avec TrafficRules.getVehicleState ;
	  fondu d'apparition/disparition en bout d'itinéraire ouvert ;
	- piétons : avancement avec PedestrianRules.stepWalker (dt borné, réparation
	  anti-blocage) et animation procédurale des bras et des jambes ;
	- une seule boucle Heartbeat pour tous les véhicules et tous les piétons ;
	- nettoyage des entrées dont le modèle a été supprimé (pruneTracked /
	  pruneWalkers).
	Aucun CFrame de véhicule ou de PNJ n'est répliqué : tout est visuel et local.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local CityRules = Shared:WaitForChild("City")
local TrafficRules = require(CityRules:WaitForChild("TrafficRules"))
local PedestrianRules = require(CityRules:WaitForChild("PedestrianRules"))

local CityConfig = Config.City
local CityController = {}

local initialized = false
local vehicles: { [any]: any } = {}
local walkers: { [any]: any } = {}

local function addVehicle(model: Model)
	local routeId = model:GetAttribute("RouteId")
	if type(routeId) ~= "string" then
		return
	end
	local route = TrafficRules.getRoute(CityConfig.Traffic, routeId)
	if not route then
		return
	end
	local closed = route.kind == "loop"
	local path = TrafficRules.buildPath(route.waypoints, closed, CityConfig.Traffic.cornerRadius)
	local startOffset = model:GetAttribute("StartOffset")
	if type(startOffset) ~= "number" then
		startOffset = 0
	end
	local baseTransparency: { [BasePart]: number } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			baseTransparency[descendant] = descendant.Transparency
		end
	end
	local yaw = 0
	local firstDir = path.dirs[1]
	if firstDir then
		yaw = math.atan2(firstDir.x, firstDir.z)
	end
	vehicles[model] = {
		model = model,
		route = route,
		path = path,
		startOffset = startOffset,
		yaw = yaw,
		baseTransparency = baseTransparency,
		lastAlpha = 1,
		hidden = false,
	}
end

local function addPedestrian(model: Model)
	local routeId = model:GetAttribute("RouteId")
	if type(routeId) ~= "string" then
		return
	end
	local route: any = nil
	for _, candidate in CityConfig.Pedestrians.routes do
		if candidate.id == routeId then
			route = candidate
			break
		end
	end
	if not route then
		return
	end
	local fraction: number = 0
	local fractionValue = model:GetAttribute("StartFraction")
	if type(fractionValue) == "number" then
		fraction = fractionValue
	end
	local seed: number = 0
	local seedValue = model:GetAttribute("Seed")
	if type(seedValue) == "number" then
		seed = seedValue
	end
	local limbs: { [string]: BasePart } = {}
	for _, name in { "LeftArm", "RightArm", "LeftLeg", "RightLeg" } do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			limbs[name] = part
		end
	end
	-- Époque partagée : le piéton est placé là où les autres joueurs le voient au même instant.
	local elapsedOffset: number = 0
	local epochValue = Workspace:GetAttribute("CityPedestrianEpoch")
	if type(epochValue) == "number" then
		local cycleTotal = PedestrianRules.buildCycle(route, CityConfig.Pedestrians.walkSpeed).total
		elapsedOffset = PedestrianRules.getSharedElapsed(Workspace:GetServerTimeNow(), epochValue, cycleTotal)
	end
	walkers[model] = {
		model = model,
		route = route,
		walker = PedestrianRules.createWalker(route, CityConfig.Pedestrians.walkSpeed, fraction, elapsedOffset),
		limbs = limbs,
		seed = seed % 17,
	}
end

-- Applique la rotation d'un membre autour de son pivot (épaule ou hanche).
local function limbCFrame(base: CFrame, x: number, pivotY: number, centerY: number, angle: number): CFrame
	return base * CFrame.new(x, pivotY, 0) * CFrame.Angles(angle, 0, 0) * CFrame.new(0, centerY - pivotY, 0)
end

local function updateVehicles(dt: number)
	local traffic = CityConfig.Traffic
	local epochValue = Workspace:GetAttribute("CityTrafficEpoch")
	if type(epochValue) ~= "number" then
		return
	end
	local elapsed = Workspace:GetServerTimeNow() - epochValue
	if elapsed < 0 then
		elapsed = 0
	end
	local maxTurn = math.rad(220) * math.max(dt, 0.001)
	for model, entry in vehicles do
		if not model.Parent then
			continue
		end
		local state =
			TrafficRules.getVehicleState(entry.route, entry.path, entry.startOffset, elapsed, traffic.fadeDistance)
		if state.active then
			local targetYaw = math.atan2(state.dirX, state.dirZ)
			entry.yaw = TrafficRules.smoothHeading(entry.yaw, targetYaw, maxTurn)
			local dirX, dirZ = math.sin(entry.yaw), math.cos(entry.yaw)
			local position = Vector3.new(state.x, state.y, state.z)
			model:PivotTo(CFrame.lookAt(position, position + Vector3.new(dirX, 0, dirZ)))
			if math.abs(state.alpha - entry.lastAlpha) > 0.02 then
				entry.lastAlpha = state.alpha
				for part, base in entry.baseTransparency do
					if part.Parent then
						part.Transparency = base + (1 - base) * (1 - state.alpha)
					end
				end
			end
			entry.hidden = false
		elseif not entry.hidden then
			entry.hidden = true
			model:PivotTo(CFrame.new(0, -80, 0))
		end
	end
end

local function updatePedestrians(dt: number)
	local pedConfig = CityConfig.Pedestrians
	local rig = pedConfig.rig
	for model, entry in walkers do
		if not model.Parent then
			continue
		end
		local pose = PedestrianRules.stepWalker(entry.walker, entry.route, dt, pedConfig.maxStepSeconds)
		local position = Vector3.new(pose.x, pose.y, pose.z)
		local base = CFrame.lookAt(position, position + Vector3.new(pose.dirX, 0, pose.dirZ))
		model:PivotTo(base)
		local phase = entry.walker.elapsed * rig.walkFrequency + entry.seed
		local legSwing = 0
		local armSwing = math.sin(entry.walker.elapsed * 1.8 + entry.seed) * 0.05
		if pose.mode == "walk" then
			legSwing = math.sin(phase) * rig.legSwing
			armSwing = -math.sin(phase) * rig.armSwing
		end
		local limbs = entry.limbs
		if limbs.LeftLeg then
			limbs.LeftLeg.CFrame = limbCFrame(base, -rig.legX, rig.hipY, rig.legCenterY, legSwing)
		end
		if limbs.RightLeg then
			limbs.RightLeg.CFrame = limbCFrame(base, rig.legX, rig.hipY, rig.legCenterY, -legSwing)
		end
		if limbs.LeftArm then
			limbs.LeftArm.CFrame = limbCFrame(base, -rig.armX, rig.armPivotY, rig.armCenterY, armSwing)
		end
		if limbs.RightArm then
			limbs.RightArm.CFrame = limbCFrame(base, rig.armX, rig.armPivotY, rig.armCenterY, -armSwing)
		end
	end
end

local function vehicleEntryAlive(entry: any): boolean
	return entry.model.Parent ~= nil
end

local function walkerEntryAlive(entry: any): boolean
	return entry.model.Parent ~= nil
end

local function pruneAll()
	TrafficRules.pruneTracked(vehicles, vehicleEntryAlive)
	PedestrianRules.pruneWalkers(walkers, walkerEntryAlive)
end

function CityController.init()
	if initialized then
		return
	end
	-- Attente bornée : un dossier absent ou en retard ne bloque jamais le HUD.
	local city = Workspace:WaitForChild("City", 10)
	if not city or not city:IsA("Folder") then
		warn("CityController : dossier Workspace.City introuvable")
		return
	end
	local trafficFolder = city:WaitForChild("Traffic", 10)
	local pedestriansFolder = city:WaitForChild("Pedestrians", 10)
	if not trafficFolder or not pedestriansFolder then
		warn("CityController : dossiers Traffic ou Pedestrians introuvables")
		return
	end
	initialized = true

	-- Véhicules et piétons déjà présents, puis ceux ajoutés plus tard.
	local function registerFrom(instance: Instance)
		if instance:IsA("Model") then
			if instance:GetAttribute("RouteId") ~= nil then
				if instance:GetAttribute("StartOffset") ~= nil then
					addVehicle(instance)
				else
					addPedestrian(instance)
				end
			end
		end
	end
	for _, child in trafficFolder:GetChildren() do
		registerFrom(child)
	end
	for _, child in pedestriansFolder:GetChildren() do
		registerFrom(child)
	end
	trafficFolder.ChildAdded:Connect(registerFrom)
	pedestriansFolder.ChildAdded:Connect(registerFrom)
	trafficFolder.ChildRemoved:Connect(function(child: Instance)
		if vehicles[child] then
			vehicles[child] = nil
		end
	end)
	pedestriansFolder.ChildRemoved:Connect(function(child: Instance)
		if walkers[child] then
			walkers[child] = nil
		end
	end)

	-- Boucle unique : véhicules puis piétons, avec dt borné.
	RunService.Heartbeat:Connect(function(dt: number)
		local step = math.clamp(dt, 0, 0.1)
		-- Les modèles supprimés par le serveur sont retirés des tables suivies.
		pruneAll()
		updateVehicles(step)
		updatePedestrians(step)
	end)
end

return CityController

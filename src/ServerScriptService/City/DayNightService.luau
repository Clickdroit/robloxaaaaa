--!strict
--[[
	City.DayNightService (module serveur)
	Cycle jour/nuit centralisé et synchronisé :
	- une seule horloge serveur : époque = workspace:GetServerTimeNow() au démarrage,
	  publiée dans l'attribut Workspace.CityCycleEpoch ; l'état vient de
	  DayNightRules.getState(elapsed, CityConfig.DayNight, modificateurMétéo) ;
	- toutes les valeurs d'éclairage (ClockTime, Brightness, Ambient,
	  OutdoorAmbient, ColorShift_Top/Bottom, Atmosphere) sont écrites sur Lighting,
	  donc répliquées automatiquement à tous les joueurs, y compris ceux qui
	  rejoignent en cours de nuit ;
	- les 16 lampadaires existants (World.StreetFurniture.StreetLight_*) suivent
	  le niveau `lampLevel` (allumés le soir et la nuit, éteints le jour) ;
	- les consommateurs enregistrés (éclairages intérieurs des bâtiments) sont
	  prévenus à chaque changement d'état ;
	- point d'extension météo : setWeatherModifier / clearWeatherModifier
	  appliquent un modificateur sans modifier l'heure ni la période.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local CityRules = Shared:WaitForChild("City")
local DayNightRules = require(CityRules:WaitForChild("DayNightRules"))

local dayNightConfig = Config.City.DayNight
local DayNightService = {}

local started = false
local epoch = 0
local lastState: DayNightRules.State? = nil
local lastSignature = ""
local weatherModifier: any = nil
local atmosphere: Atmosphere? = nil
local lamps: { any } = {}
local consumers: { [string]: (DayNightRules.State) -> () } = {}

local function findAtmosphere(): Atmosphere
	local existing = Lighting:FindFirstChildOfClass("Atmosphere")
	if existing then
		return existing
	end
	local created = Instance.new("Atmosphere")
	created.Parent = Lighting
	return created
end

-- Recense les lampadaires existants et leur PointLight (aucune source créée).
local function collectLamps()
	lamps = {}
	local world = Workspace:FindFirstChild("World")
	if not world then
		return
	end
	local furniture = world:FindFirstChild("StreetFurniture")
	if not furniture then
		return
	end
	for _, model in furniture:GetChildren() do
		if model:IsA("Model") and string.sub(model.Name, 1, 11) == "StreetLight" then
			local lampPart = model:FindFirstChild("Lamp")
			if lampPart and lampPart:IsA("BasePart") then
				local light = lampPart:FindFirstChildOfClass("PointLight")
				if light then
					table.insert(lamps, {
						part = lampPart,
						light = light,
						baseBrightness = dayNightConfig.lampBaseBrightness,
					})
				end
			end
		end
	end
end

local function color3(values: { number }): Color3
	return Color3.new(values[1], values[2], values[3])
end

-- Applique l'état à Lighting, aux lampadaires, aux attributs et aux consommateurs.
function DayNightService.applyState(state: DayNightRules.State, _force: boolean?)
	lastState = state
	lastSignature = DayNightRules.signature(state) .. "|" .. state.period .. "|" .. tostring(state.weatherApplied)
	Lighting.ClockTime = state.clockTime
	Lighting.Brightness = state.brightness
	Lighting.Ambient = color3(state.ambient)
	Lighting.OutdoorAmbient = color3(state.outdoorAmbient)
	Lighting.ColorShift_Top = color3(state.colorShiftTop)
	Lighting.ColorShift_Bottom = color3(state.colorShiftBottom)
	local atm = atmosphere
	if atm then
		atm.Density = state.atmosphereDensity
		atm.Offset = state.atmosphereOffset
		atm.Color = color3(state.atmosphereColor)
		atm.Decay = color3(state.atmosphereDecay)
		atm.Glare = state.atmosphereGlare
		atm.Haze = state.atmosphereHaze
	end

	local lampOn = DayNightRules.isLampOn(state.lampLevel, dayNightConfig)
	local brightness = if lampOn then math.max(0.1, state.lampLevel) * dayNightConfig.lampBaseBrightness else 0
	for _, lamp in lamps do
		local light: PointLight = lamp.light
		if light.Enabled ~= lampOn then
			light.Enabled = lampOn
		end
		local target = brightness * (lamp.baseBrightness / dayNightConfig.lampBaseBrightness)
		if math.abs(light.Brightness - target) > 0.01 then
			light.Brightness = target
		end
	end

	Workspace:SetAttribute("CityPeriod", state.period)
	Workspace:SetAttribute("CityClockTime", state.clockTime)
	Workspace:SetAttribute("CityNightFactor", state.nightFactor)
	Workspace:SetAttribute("CityLampLevel", state.lampLevel)
	Workspace:SetAttribute("CityInteriorLevel", state.interiorLevel)
	Workspace:SetAttribute("CityWeatherActive", state.weatherApplied)

	for name, consumer in consumers do
		local ok, err = pcall(consumer, state)
		if not ok then
			warn(string.format("DayNightService : consommateur %s en erreur : %s", name, tostring(err)))
		end
	end
end

-- Calcule puis applique l'état courant si nécessaire.
function DayNightService.update(force: boolean?)
	local now = Workspace:GetServerTimeNow()
	local elapsed = DayNightRules.getElapsed(now, epoch, dayNightConfig.cycleDuration)
	local state = DayNightRules.getState(elapsed, dayNightConfig, weatherModifier)
	local signature = DayNightRules.signature(state) .. "|" .. state.period .. "|" .. tostring(state.weatherApplied)
	if not force and signature == lastSignature then
		return
	end
	DayNightService.applyState(state, force)
end

-- Enregistre un consommateur d'éclairage (ex. éclairages intérieurs). Le rappel
-- reçoit immédiatement le dernier état connu.
function DayNightService.registerConsumer(name: string, callback: (DayNightRules.State) -> ())
	consumers[name] = callback
	if lastState then
		local ok, err = pcall(callback, lastState)
		if not ok then
			warn(string.format("DayNightService : consommateur %s en erreur : %s", name, tostring(err)))
		end
	end
end

-- Un joueur rejoint en cours de cycle : il reçoit par attributs l'heure et l'état
-- courants (l'éclairage lui-même est déjà répliqué par Lighting et les lampadaires).
function DayNightService.syncPlayer(player: Player)
	local state = lastState
	if not state then
		DayNightService.update(true)
		state = lastState
	end
	if not state then
		return
	end
	player:SetAttribute("CityPeriod", state.period)
	player:SetAttribute("CityClockTime", state.clockTime)
	player:SetAttribute("CityNightFactor", state.nightFactor)
	player:SetAttribute("CityLampLevel", state.lampLevel)
end

-- Point d'extension météo : modificateur (luminosité, brume, densité...) borné,
-- appliqué sans toucher à l'heure ni à la période. nil = météo neutre.
function DayNightService.setWeatherModifier(modifier: any?)
	weatherModifier = DayNightRules.sanitizeWeatherModifier(modifier, dayNightConfig)
	DayNightService.update(true)
end

function DayNightService.clearWeatherModifier()
	weatherModifier = nil
	DayNightService.update(true)
end

function DayNightService.getState(): DayNightRules.State?
	return lastState
end

function DayNightService.getElapsed(): number
	return DayNightRules.getElapsed(Workspace:GetServerTimeNow(), epoch, dayNightConfig.cycleDuration)
end

function DayNightService.init()
	if started then
		return
	end
	started = true
	epoch = Workspace:GetServerTimeNow()
	Workspace:SetAttribute("CityCycleEpoch", epoch)
	Workspace:SetAttribute("CityCycleDuration", dayNightConfig.cycleDuration)
	atmosphere = findAtmosphere()
	collectLamps()
	DayNightService.update(true)

	Players.PlayerAdded:Connect(function(player: Player)
		DayNightService.syncPlayer(player)
	end)
	for _, player in Players:GetPlayers() do
		DayNightService.syncPlayer(player)
	end

	task.spawn(function()
		while true do
			task.wait(dayNightConfig.updateInterval)
			local ok, err = pcall(DayNightService.update, false)
			if not ok then
				warn("DayNightService : mise à jour en erreur : " .. tostring(err))
			end
		end
	end)
end

return DayNightService

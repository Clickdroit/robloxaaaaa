--!strict
--[[
	OvenFlameController (module client)
	Dessine localement le vacillement de la lumière du feu de chaque four, sans aucune
	écriture de propriété visuelle répliquée par le serveur :
	- le serveur pose la luminosité de base du palier du four dans l'attribut
	  « BaseBrightness » du PointLight « FireLight » (enfant de « Fire », dans « Oven ») ;
	- ce contrôleur suit les FireLight présents sous Workspace.Plots : parcelles déjà
	  construites, nouvelles parcelles, reconstruction après Prestige et streaming ;
	- une seule boucle centralisée fait varier localement Brightness entre 88 % et 112 %
	  de la base toutes les 0,14 s, avec la même formule que l'ancienne boucle serveur ;
	- la boucle démarre à la première flamme suivie et s'arrête dès qu'il n'en reste plus.
	Rien n'est renvoyé au serveur : le vacillement est purement visuel.
]]

local Workspace = game:GetService("Workspace")

local OvenFlameController = {}

-- Réglages identiques à l'ancienne boucle serveur d'Oven.luau.
local FLICKER_INTERVAL = 0.14 -- période entre deux variations (secondes)
local FLICKER_MIN = 0.88 -- part minimale de la luminosité de base
local FLICKER_RANGE = 0.24 -- amplitude : de 88 % à 112 % de la base
local FLAME_NAME = "FireLight"
local BASE_ATTRIBUTE = "BaseBrightness"

local initialized = false

-- Branche le contrôleur sur Workspace.Plots (fours déjà présents et nouveaux fours).
function OvenFlameController.init()
	if initialized then
		return
	end
	initialized = true
	local plotsFolder = Workspace:WaitForChild("Plots")

	-- Ensemble des lumières suivies : aucune allocation ni parcours inutile par tic.
	local flames: { [PointLight]: boolean } = {}
	local flameCount = 0
	local running = false -- vrai quand la boucle de vacillement tourne déjà

	-- Renvoie la lumière si l'instance est la lumière du feu d'un four.
	local function toFireLight(instance: Instance): PointLight?
		if instance:IsA("PointLight") and instance.Name == FLAME_NAME then
			return instance
		end
		return nil
	end

	-- Retire une lumière de l'ensemble suivi (sans effet si elle n'y est pas).
	local function removeFlame(light: PointLight)
		if not flames[light] then
			return
		end
		flames[light] = nil
		flameCount -= 1
	end

	-- Un tic de vacillement : variation locale de chaque lumière encore rattachée aux parcelles.
	local function flicker()
		for light in flames do
			-- Contrôle de sécurité : four détruit ou retiré (retrait non signalé, Prestige, streaming).
			-- En Lua, effacer la clé en cours pendant le parcours est sûr et ne saute aucune lumière.
			if not light:IsDescendantOf(plotsFolder) then
				removeFlame(light)
				continue
			end
			local baseBrightness = light:GetAttribute(BASE_ATTRIBUTE)
			if type(baseBrightness) == "number" then
				light.Brightness = baseBrightness * (FLICKER_MIN + math.random() * FLICKER_RANGE)
			end
		end
	end

	-- Boucle unique et centralisée : elle s'arrête d'elle-même quand plus aucune flamme n'est suivie.
	local function runFlicker()
		while flameCount > 0 do
			task.wait(FLICKER_INTERVAL)
			if flameCount > 0 then
				flicker()
			end
		end
		running = false
	end

	-- Ajoute une lumière à l'ensemble suivi et démarre la boucle si besoin (inscription unique).
	local function addFlame(light: PointLight)
		if flames[light] then
			return
		end
		flames[light] = true
		flameCount += 1
		if not running then
			running = true
			task.spawn(runFlicker)
		end
	end

	-- Fours déjà présents à l'arrivée du client.
	for _, descendant in plotsFolder:GetDescendants() do
		local light = toFireLight(descendant)
		if light then
			addFlame(light)
		end
	end

	-- Fours ajoutés ou retirés ensuite (nouvelle parcelle, Prestige, streaming).
	plotsFolder.DescendantAdded:Connect(function(instance: Instance)
		local light = toFireLight(instance)
		if light then
			addFlame(light)
		end
	end)
	plotsFolder.DescendantRemoving:Connect(function(instance: Instance)
		if instance:IsA("PointLight") then
			removeFlame(instance)
		end
	end)
end

return OvenFlameController

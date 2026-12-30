--!strict
--[[
	Tests de la ville vivante (PR #34) : circulation, piétons, bâtiments accessibles
	et cycle jour/nuit. Les tests utilisent les vrais modules de production :
	- CityConfig (paramètres partagés) ;
	- TrafficRules, PedestrianRules, DayNightRules, BuildingRules (logique pure
	  appelée par TrafficService, PedestrianService, DayNightService,
	  BuildingInteriorService et CityController) ;
	- World.model.json (coordonnées réelles des routes, barrière sud et bâtiments).
]]

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local Assert = require("./assert")
local Harness = require("./harness")

local PlotLayout = require("../src/ReplicatedStorage/Shared/Config/PlotLayout")
local CityConfig = require("../src/ReplicatedStorage/Shared/Config/CityConfig")
local TrafficRules = require("../src/ReplicatedStorage/Shared/City/TrafficRules")
local PedestrianRules = require("../src/ReplicatedStorage/Shared/City/PedestrianRules")
local DayNightRules = require("../src/ReplicatedStorage/Shared/City/DayNightRules")
local BuildingRules = require("../src/ReplicatedStorage/Shared/City/BuildingRules")

-- Charge World.model.json une seule fois.
local world = serde.decode("json", fs.readFile("src/Workspace/World.model.json"))

local function findChild(node: any, name: string): any?
	for _, child in node.children or {} do
		if child.name == name then
			return child
		end
	end
	return nil
end

local function findDescendant(node: any, name: string): any?
	if node.name == name then
		return node
	end
	for _, child in node.children or {} do
		local found = findDescendant(child, name)
		if found then
			return found
		end
	end
	return nil
end

-- Mêmes configs que les services (assemblées par les règles elles-mêmes).
local function trafficRuleConfig(): any
	return TrafficRules.buildConfig(CityConfig)
end

local function pedestrianRuleConfig(): any
	return PedestrianRules.buildConfig(CityConfig)
end

local function buildingRuleConfig(): any
	return BuildingRules.buildConfig(CityConfig)
end

return function(harness: Harness.Harness)
	----------------------------------------------------------------------------
	-- A. Circulation
	----------------------------------------------------------------------------

	harness:add("circulation : itinéraires existants, points valides, sens et virages", function()
		local config = trafficRuleConfig()
		Assert.isTrue(#config.routes >= 3, "au moins trois itinéraires")
		local byId: { [string]: any } = {}
		for _, route in config.routes do
			byId[route.id] = route
			local errors = TrafficRules.validateRoute(route, config)
			Assert.equals(
				#errors,
				0,
				string.format("itinéraire %s valide (%s)", route.id, table.concat(errors, " ; "))
			)
			Assert.isTrue(#route.waypoints >= 2, "points de passage présents")
		end
		Assert.isTrue(byId.perimeter ~= nil and byId.center ~= nil and byId.express ~= nil, "itinéraires nommés")
		-- Chaque boucle comporte des virages, tous situés dans une intersection déclarée.
		for _, route in config.routes do
			if route.kind == "loop" then
				local turns = 0
				local wps = route.waypoints
				for i = 1, #wps do
					local prev = wps[if i == 1 then #wps else i - 1]
					local cur = wps[i]
					local nxt = wps[if i == #wps then 1 else i + 1]
					local inX, inZ = cur.x - prev.x, cur.z - prev.z
					local outX, outZ = nxt.x - cur.x, nxt.z - cur.z
					local inLen, outLen = math.sqrt(inX * inX + inZ * inZ), math.sqrt(outX * outX + outZ * outZ)
					local cross = (inX / inLen) * (outZ / outLen) - (inZ / inLen) * (outX / outLen)
					if math.abs(cross) > 0.2 then
						turns += 1
						Assert.isTrue(
							TrafficRules.findIntersection(cur.x, cur.z, config.intersections) ~= nil,
							"virage dans une intersection"
						)
					end
				end
				Assert.isTrue(turns >= 4, string.format("%s : virages présents", route.id))
			end
		end
		-- Aucune trajectoire échantillonnée ne traverse une parcelle.
		for _, route in config.routes do
			local path = TrafficRules.buildPath(route.waypoints, route.kind == "loop", config.cornerRadius)
			local d = 0
			while d <= path.total do
				local x, z = TrafficRules.getPositionAt(path, d)
				Assert.isFalse(
					TrafficRules.isInPlot(x, z, CityConfig.PLOTS, 0.95),
					string.format("%s : pas de parcelle traversée", route.id)
				)
				d += 2
			end
		end
	end)

	harness:add("circulation : routes de CityConfig identiques aux chaussées de World.model.json", function()
		local roads = findDescendant(world, "Roads")
		Assert.isTruthy(roads, "dossier Roads présent")
		local byId = {
			north_perimeter = "NorthPerimeterRoad",
			main_avenue = "MainAvenue",
			south_boulevard = "SouthBoulevard",
			west_perimeter = "WestPerimeterRoad",
			east_perimeter = "EastPerimeterRoad",
			west_cross = "WestCrossStreet",
			east_cross = "EastCrossStreet",
		}
		for _, road in CityConfig.Traffic.roads do
			local part = findChild(roads, byId[road.id])
			Assert.isTruthy(part, "chaussée " .. road.id)
			local pos, size = part.properties.CFrame, part.properties.Size
			Assert.finite(pos[1], "position x")
			Assert.equals(road.minX, pos[1] - size[1] / 2, road.id .. " minX")
			Assert.equals(road.maxX, pos[1] + size[1] / 2, road.id .. " maxX")
			Assert.equals(road.minZ, pos[3] - size[3] / 2, road.id .. " minZ")
			Assert.equals(road.maxZ, pos[3] + size[3] / 2, road.id .. " maxZ")
		end
	end)

	harness:add("circulation : limitation du nombre de véhicules et espacement", function()
		local config = trafficRuleConfig()
		local planned = TrafficRules.planVehicles(config)
		Assert.isTrue(#planned <= config.maxVehicles, "plafond global respecté")
		Assert.equals(#planned, 7, "7 véhicules pour un serveur de 8 joueurs")
		Assert.equals(config.maxVehicles, 8, "plafond configuré à 8")
		local perRoute: { [string]: number } = {}
		for _, vehicle in planned do
			perRoute[vehicle.routeId] = (perRoute[vehicle.routeId] or 0) + 1
			Assert.isTrue(TrafficRules.getRoute(config, vehicle.routeId) ~= nil, "itinéraire connu")
			Assert.isTrue(vehicle.colorIndex >= 1 and vehicle.colorIndex <= #config.colors, "couleur dans la palette")
			Assert.finite(vehicle.startOffset, "décalage de départ fini")
		end
		Assert.equals(perRoute.perimeter, 3, "3 véhicules sur la rocade")
		Assert.equals(perRoute.center, 2, "2 véhicules sur la boucle intérieure")
		Assert.equals(perRoute.express, 2, "2 véhicules sur la ligne express")

		-- Un plafond plus bas retire bien des véhicules.
		local reduced = table.clone(config)
		reduced.maxVehicles = 3
		Assert.equals(#TrafficRules.planVehicles(reduced), 3, "plafond réduit respecté")

		-- Aucun chevauchement : même itinéraire >= minGap, itinéraires différents >= 2 studs.
		local paths: { [string]: any } = {}
		for _, route in config.routes do
			paths[route.id] = TrafficRules.buildPath(route.waypoints, route.kind == "loop", config.cornerRadius)
		end
		local t = 0
		while t <= 140 do
			local positions: { any } = {}
			for _, vehicle in planned do
				local route = TrafficRules.getRoute(config, vehicle.routeId)
				local state = TrafficRules.getVehicleState(
					route,
					paths[vehicle.routeId],
					vehicle.startOffset,
					t,
					config.fadeDistance
				)
				if state.active then
					table.insert(positions, { vehicle = vehicle, state = state })
				end
			end
			for i = 1, #positions do
				for j = i + 1, #positions do
					local a, b = positions[i], positions[j]
					local dx, dz = a.state.x - b.state.x, a.state.z - b.state.z
					local dist = math.sqrt(dx * dx + dz * dz)
					if a.vehicle.routeId == b.vehicle.routeId then
						Assert.isTrue(
							dist >= config.minGap,
							string.format("espacement %.1f < %.1f à t=%.2f", dist, config.minGap, t)
						)
					else
						Assert.isTrue(
							dist >= 2,
							string.format("superposition inter-itinéraires %.2f à t=%.2f", dist, t)
						)
					end
				end
			end
			t += 0.25
		end
	end)

	harness:add("circulation : réapparition après le trajet et fondu", function()
		local config = trafficRuleConfig()
		local express = TrafficRules.getRoute(config, "express")
		Assert.isTruthy(express, "itinéraire express présent")
		local path = TrafficRules.buildPath(express.waypoints, false, config.cornerRadius)
		local cycle = TrafficRules.getCycle(express, path)
		Assert.equals(cycle.respawn, express.respawnDelay, "temps de réapparition configuré")
		Assert.isTrue(cycle.respawn > 0, "attente avant réapparition")
		local during = TrafficRules.getVehicleState(express, path, 0, cycle.travel + 1, config.fadeDistance)
		Assert.isFalse(during.active, "inactif après le trajet")
		Assert.equals(during.alpha, 0, "invisible pendant la réapparition")
		local after = TrafficRules.getVehicleState(express, path, 0, cycle.total + 0.01, config.fadeDistance)
		Assert.isTrue(after.active, "réapparaît après l'attente")
		Assert.isTrue(after.alpha < 1, "fondu d'apparition")
		local mid = TrafficRules.getVehicleState(express, path, 0, cycle.travel * 0.5, config.fadeDistance)
		Assert.isTrue(mid.active and mid.alpha == 1, "opaque au milieu du trajet")
		-- Boucle : jamais inactive.
		local loop = TrafficRules.getRoute(config, "perimeter")
		local loopPath = TrafficRules.buildPath(loop.waypoints, true, config.cornerRadius)
		local loopState = TrafficRules.getVehicleState(loop, loopPath, 0, 9999, config.fadeDistance)
		Assert.isTrue(loopState.active, "boucle toujours active")
	end)

	harness:add("circulation : nettoyage des véhicules supprimés", function()
		local tracked: { [any]: any } = {
			car_a = { model = { Parent = "ok" } },
			car_b = { model = { Parent = nil } },
			car_c = { model = { Parent = "ok" } },
		}
		local removed = TrafficRules.pruneTracked(tracked, function(entry: any): boolean
			return entry.model.Parent ~= nil
		end)
		Assert.equals(removed, 1, "un véhicule supprimé retiré")
		Assert.isNil(tracked.car_b, "le véhicule supprimé n'est plus suivi")
		local alive = 0
		for _ in tracked do
			alive += 1
		end
		Assert.equals(alive, 2, "les véhicules vivants restent suivis")
	end)

	harness:add("circulation : cap interpolé sans saut", function()
		local heading = TrafficRules.smoothHeading(0, math.pi * 0.9, 0.1)
		Assert.isTrue(math.abs(heading - 0.1) < 0.001, "rotation bornée par image")
		local wrapped = TrafficRules.smoothHeading(math.pi - 0.05, -math.pi + 0.05, 0.2)
		Assert.isTrue(math.abs(wrapped - (-math.pi + 0.05)) < 0.001, "passage par l'angle plat sans détour")
	end)

	----------------------------------------------------------------------------
	-- B. Piétons
	----------------------------------------------------------------------------

	harness:add("piétons : itinéraires valides sur trottoirs, hors obstacles et parcelles", function()
		local config = pedestrianRuleConfig()
		Assert.isTrue(#CityConfig.Pedestrians.routes >= 8, "au moins huit itinéraires piétons")
		for _, route in CityConfig.Pedestrians.routes do
			local errors = PedestrianRules.validateRoute(route, config)
			Assert.equals(
				#errors,
				0,
				string.format("itinéraire %s valide (%s)", route.id, table.concat(errors, " ; "))
			)
		end
		-- Les points d'arrêt sont bornés (aucun PNJ bloqué indéfiniment).
		for _, route in CityConfig.Pedestrians.routes do
			for _, wp in route.waypoints do
				local wait = wp.wait or 0
				Assert.isTrue(wait >= 0 and wait <= config.maxWaitSeconds, "attente bornée")
			end
		end
		-- Aucun point d'itinéraire dans une parcelle (emprise 32 x 32).
		for _, route in CityConfig.Pedestrians.routes do
			for _, wp in route.waypoints do
				Assert.isFalse(
					TrafficRules.isInPlot(wp.x, wp.z, CityConfig.PLOTS, config.bodyHalf),
					string.format("%s : point (%.1f, %.1f) hors parcelle", route.id, wp.x, wp.z)
				)
			end
		end
	end)

	harness:add("piétons : plan de peuplement configurable et déplacements déterministes", function()
		local config = pedestrianRuleConfig()
		local planned = PedestrianRules.planPedestrians(CityConfig.Pedestrians)
		Assert.isTrue(#planned <= CityConfig.Pedestrians.maxPedestrians, "plafond de PNJ respecté")
		Assert.equals(#planned, 10, "10 piétons pour un serveur de 8 joueurs")
		local routeIds: { [string]: boolean } = {}
		for _, route in CityConfig.Pedestrians.routes do
			routeIds[route.id] = true
		end
		for _, plan in planned do
			Assert.isTrue(routeIds[plan.routeId] == true, "itinéraire du PNJ existant")
			Assert.isTrue(plan.startFraction >= 0 and plan.startFraction < 1, "déphasage dans [0, 1[")
		end

		-- Simulation d'un cycle complet : positions finies, toujours sur une zone marchable,
		-- et passage par une phase d'arrêt pour les itinéraires qui en ont.
		for _, route in CityConfig.Pedestrians.routes do
			local walker = PedestrianRules.createWalker(route, config.walkSpeed)
			Assert.isTrue(walker.cycle.total > 0, "cycle non nul")
			local sawWalk, sawIdle = false, false
			local steps = math.ceil(walker.cycle.total * 2)
			for _ = 1, steps do
				local pose = PedestrianRules.stepWalker(walker, route, 0.5, CityConfig.Pedestrians.maxStepSeconds)
				Assert.finite(pose.x, "x fini")
				Assert.finite(pose.z, "z fini")
				Assert.isTrue(
					PedestrianRules.isBodyInside(pose.x, pose.z, config.bodyHalf, config.walkable),
					string.format("%s : pose hors trottoir", route.id)
				)
				if pose.mode == "walk" then
					sawWalk = true
				else
					sawIdle = true
				end
			end
			Assert.isTrue(sawWalk, string.format("%s : le PNJ marche", route.id))
			local hasWait = false
			for _, wp in route.waypoints do
				if (wp.wait or 0) > 0 then
					hasWait = true
				end
			end
			if hasWait then
				Assert.isTrue(sawIdle, string.format("%s : le PNJ s'arrête aux points d'intérêt", route.id))
			end
		end
		-- Déterminisme : même graine => même position.
		local route = CityConfig.Pedestrians.routes[1]
		local a = PedestrianRules.createWalker(route, config.walkSpeed, 0.3)
		local b = PedestrianRules.createWalker(route, config.walkSpeed, 0.3)
		for _ = 1, 20 do
			local pa = PedestrianRules.stepWalker(a, route, 0.25, 0.5)
			local pb = PedestrianRules.stepWalker(b, route, 0.25, 0.5)
			Assert.equals(pa.x, pb.x, "x identique")
			Assert.equals(pa.z, pb.z, "z identique")
		end
	end)

	harness:add("piétons : synchronisation entre joueurs (époque partagée)", function()
		local config = pedestrianRuleConfig()
		local route = CityConfig.Pedestrians.routes[2]
		local walkSpeed = config.walkSpeed
		local cycleTotal = PedestrianRules.buildCycle(route, walkSpeed).total
		local epoch = 1000
		local fraction = route.startFraction or 0
		-- Joueur A présent à l'époque, joueur B qui rejoint 250 s plus tard.
		local joinA = 1000
		local joinB = 1250
		local offsetA = PedestrianRules.getSharedElapsed(joinA, epoch, cycleTotal)
		local offsetB = PedestrianRules.getSharedElapsed(joinB, epoch, cycleTotal)
		local walkerA = PedestrianRules.createWalker(route, walkSpeed, fraction, offsetA)
		local walkerB = PedestrianRules.createWalker(route, walkSpeed, fraction, offsetB)
		-- Au même instant t = 1250, les deux joueurs voient le même piéton.
		local poseA = PedestrianRules.stepWalker(walkerA, route, joinB - joinA, 1000)
		Assert.equals(poseA.x, walkerB.pose.x, "x synchronisé")
		Assert.equals(poseA.z, walkerB.pose.z, "z synchronisé")
		Assert.equals(poseA.segment, walkerB.pose.segment, "segment synchronisé")
		-- Un joueur qui rejoint un tour complet plus tard est encore au même endroit.
		local joinC = joinB + cycleTotal
		local offsetC = PedestrianRules.getSharedElapsed(joinC, epoch, cycleTotal)
		local poseA2 = PedestrianRules.stepWalker(walkerA, route, joinC - joinB, 5000)
		local walkerC = PedestrianRules.createWalker(route, walkSpeed, fraction, offsetC)
		Assert.equals(poseA2.x, walkerC.pose.x, "x identique après un tour")
		Assert.equals(poseA2.z, walkerC.pose.z, "z identique après un tour")
		-- Décalage neutre si l'époque ou le cycle est invalide.
		Assert.equals(PedestrianRules.getSharedElapsed(0 / 0, epoch, cycleTotal), 0, "époque NaN neutre")
		Assert.equals(PedestrianRules.getSharedElapsed(5, 5, 0), 0, "cycle nul neutre")
	end)

	harness:add("piétons : gestion des blocages (dt invalide, retour d'onglet, reprise)", function()
		local config = pedestrianRuleConfig()
		local route = CityConfig.Pedestrians.routes[1]
		local walker = PedestrianRules.createWalker(route, config.walkSpeed, 0)
		local before = walker.elapsed
		-- NaN : ignoré, la pose reste valide.
		local poseNaN = PedestrianRules.stepWalker(walker, route, 0 / 0, config.maxStepSeconds)
		Assert.finite(poseNaN.x, "pose valide après NaN")
		Assert.equals(walker.elapsed, before, "NaN neutralisé")
		-- Négatif : ignoré.
		PedestrianRules.stepWalker(walker, route, -5, config.maxStepSeconds)
		Assert.equals(walker.elapsed, before, "dt négatif neutralisé")
		-- Retour d'onglet (dt énorme) : avance bornée et réparation comptée.
		local poseHuge = PedestrianRules.stepWalker(walker, route, 1e9, config.maxStepSeconds)
		Assert.finite(poseHuge.x, "pose valide après grand dt")
		Assert.isTrue(walker.elapsed <= before + config.maxStepSeconds + 0.001, "avance bornée")
		Assert.isTrue(walker.recoveries >= 1, "récupération comptée")
		-- Un PNJ en arrêt repart : jamais bloqué plus de maxWaitSeconds.
		for _, candidate in CityConfig.Pedestrians.routes do
			local cycle = PedestrianRules.buildCycle(candidate, config.walkSpeed)
			for _, segment in cycle.segments do
				Assert.isTrue(segment.wait <= config.maxWaitSeconds, "arrêt borné")
				Assert.isTrue(segment.travel > 0, "segment marchable non nul")
			end
			-- Simulation : aucun état "idle" ne dure plus de maxWaitSeconds.
			local w = PedestrianRules.createWalker(candidate, config.walkSpeed, 0)
			local idleTime = 0
			for _ = 1, math.ceil(cycle.total * 4) do
				local pose = PedestrianRules.stepWalker(w, candidate, 0.25, config.maxStepSeconds)
				if pose.mode == "idle" then
					idleTime += 0.25
					Assert.isTrue(
						idleTime <= config.maxWaitSeconds + 0.5,
						string.format("%s : arrêt trop long (%.1f s)", candidate.id, idleTime)
					)
				else
					idleTime = 0
				end
			end
		end
	end)

	harness:add("piétons : nettoyage des PNJ supprimés", function()
		local walkers: { [any]: any } = {
			ped_a = { model = { Parent = "ok" } },
			ped_b = { model = { Parent = nil } },
			ped_c = { model = { Parent = "ok" } },
			ped_d = { model = { Parent = nil } },
		}
		local removed = PedestrianRules.pruneWalkers(walkers, function(entry: any): boolean
			return entry.model.Parent ~= nil
		end)
		Assert.equals(removed, 2, "deux PNJ supprimés retirés")
		Assert.isNil(walkers.ped_b, "le PNJ supprimé n'est plus suivi")
		Assert.isNil(walkers.ped_d, "le PNJ supprimé n'est plus suivi")
		local alive = 0
		for _ in walkers do
			alive += 1
		end
		Assert.equals(alive, 2, "les PNJ vivants restent suivis")
	end)

	----------------------------------------------------------------------------
	-- C. Bâtiments accessibles
	----------------------------------------------------------------------------

	harness:add("bâtiments : trois bâtiments accessibles présents dans World.model.json", function()
		local cityBuildings = findDescendant(world, "CityBuildings")
		Assert.isTruthy(cityBuildings, "dossier CityBuildings présent")
		local kinds: { [string]: number } = {}
		for _, building in CityConfig.Buildings.buildings do
			kinds[building.kind] = (kinds[building.kind] or 0) + 1
			local model = findChild(cityBuildings, building.modelName)
			Assert.isTruthy(model, "modèle " .. building.modelName)
			Assert.equals(model.className, "Model", "modèle Rojo")
			local solid = findChild(model, building.removePart)
			Assert.isTruthy(solid, string.format("%s.%s présent", building.modelName, building.removePart))
			local pos, size = solid.properties.CFrame, solid.properties.Size
			Assert.equals(size[1], building.width, building.modelName .. " largeur")
			Assert.equals(size[2], building.height, building.modelName .. " hauteur du rez-de-chaussée")
			Assert.equals(size[3], building.depth, building.modelName .. " profondeur")
			Assert.equals(pos[1], building.centerX, building.modelName .. " centre X")
			Assert.equals(pos[3] - size[3] / 2, building.frontZ, building.modelName .. " façade avant")
			Assert.equals(pos[2] - size[2] / 2, 0, building.modelName .. " posé au sol")
		end
		Assert.equals(kinds.commerce, 1, "un bâtiment commercial")
		Assert.equals(kinds.office, 1, "un bâtiment de bureaux")
		Assert.equals(kinds.residence, 1, "un bâtiment résidentiel")
	end)

	harness:add("bâtiments : entrées/sorties, passages et absence de chevauchement avec les parcelles", function()
		local config = buildingRuleConfig()
		local errors = BuildingRules.validateConfig(config)
		Assert.equals(#errors, 0, "configuration valide : " .. table.concat(errors, " ; "))

		-- Cohérence entre CityConfig.PLOTS et PlotLayout (vraie source des parcelles).
		Assert.equals(CityConfig.PLOTS.plotHalf, PlotLayout.PLOT_SIZE / 2, "demi-parcelle")
		Assert.equals(
			CityConfig.PLOTS.extensionHalfX,
			PlotLayout.PLOT_SIZE / 2 + PlotLayout.EXTENSION_BUFFER_X,
			"marge X"
		)
		Assert.equals(
			CityConfig.PLOTS.extensionHalfZ,
			PlotLayout.PLOT_SIZE / 2 + PlotLayout.EXTENSION_BUFFER_Z,
			"marge Z"
		)
		local slots = PlotLayout.getSlots()
		Assert.equals(#CityConfig.PLOTS.centers, #slots, "8 centres de parcelles")
		for index, info in slots do
			local center = CityConfig.PLOTS.centers[index]
			Assert.equals(center.x, info.x, "centre X de la parcelle")
			Assert.equals(center.z, info.z, "centre Z de la parcelle")
		end

		-- Aucun bâtiment ni passage ne touche une parcelle ou sa marge d'extension.
		local plotRects = BuildingRules.getPlotRects({
			plotHalf = PlotLayout.PLOT_SIZE / 2,
			extensionHalfX = PlotLayout.PLOT_SIZE / 2 + PlotLayout.EXTENSION_BUFFER_X,
			extensionHalfZ = PlotLayout.PLOT_SIZE / 2 + PlotLayout.EXTENSION_BUFFER_Z,
			centers = CityConfig.PLOTS.centers,
		}, config.plotMargin)
		for _, building in config.buildings do
			local footprint = BuildingRules.getFootprint(building)
			local passage = BuildingRules.getPassageRect(building)
			for _, plotRect in plotRects do
				Assert.isFalse(
					BuildingRules.rectOverlap(footprint, plotRect),
					building.id .. " : emprise hors parcelles"
				)
				Assert.isFalse(BuildingRules.rectOverlap(passage, plotRect), building.id .. " : passage hors parcelles")
			end
			-- Point d'entrée, sortie et porte alignés sur le passage.
			Assert.isTrue(
				BuildingRules.contains(config.sidewalk, building.entry.x, building.entry.z),
				"entrée sur trottoir"
			)
			Assert.isTrue(
				BuildingRules.contains(config.sidewalk, building.exitPoint.x, building.exitPoint.z),
				"sortie sur trottoir"
			)
			Assert.isTrue(
				building.entry.z <= passage.minZ and building.entry.z >= config.sidewalk.minZ,
				"entrée juste avant le passage, sur le trottoir"
			)
			Assert.isTrue(BuildingRules.contains(passage, building.door.x, building.door.z), "porte dans le passage")
			local interior = BuildingRules.getInteriorRect(building, config)
			Assert.isTrue(
				BuildingRules.contains(interior, building.interiorSpawn.x, building.interiorSpawn.z),
				"apparition dans l'intérieur"
			)
			-- La porte ouvre bien sur la pièce (pas de mur plein devant).
			Assert.isTrue(interior.minZ > building.frontZ, "mur de façade présent")
			Assert.isTrue(building.door.z < interior.minZ, "porte devant l'intérieur")
		end
	end)

	harness:add("bâtiments : barrière sud réelle et découpage en segments étanches", function()
		local barriers = findDescendant(world, "PerimeterBarriers")
		Assert.isTruthy(barriers, "barrières présentes")
		local south = findChild(barriers, "SouthBarrier")
		Assert.isTruthy(south, "SouthBarrier présent")
		local pos, size = south.properties.CFrame, south.properties.Size
		local barrier = CityConfig.Buildings.barrier
		Assert.equals(pos[1] - size[1] / 2, barrier.minX, "barrière minX")
		Assert.equals(pos[1] + size[1] / 2, barrier.maxX, "barrière maxX")
		Assert.equals(pos[3] - size[3] / 2, barrier.minZ, "barrière minZ")
		Assert.equals(pos[3] + size[3] / 2, barrier.maxZ, "barrière maxZ")
		Assert.equals(size[2], barrier.height, "hauteur de barrière")
		Assert.equals(pos[2], barrier.centerY, "centre Y de barrière")

		local config = buildingRuleConfig()
		local segments = BuildingRules.getBarrierSegments(config)
		local openings = BuildingRules.getOpenings(config)
		Assert.equals(#openings, 3, "trois ouvertures")
		Assert.equals(#segments.main, 4, "quatre segments pleins")
		Assert.equals(#segments.upper, 3, "trois linteaux invisibles anti-saut")

		-- Partition exacte de [-160, 160] : segments + ouvertures, sans trou ni chevauchement.
		local pieces: { any } = {}
		for _, seg in segments.main do
			table.insert(pieces, { minX = seg.minX, maxX = seg.maxX, kind = "wall" })
		end
		for _, opening in openings do
			table.insert(pieces, { minX = opening.minX, maxX = opening.maxX, kind = "opening" })
		end
		table.sort(pieces, function(a: any, b: any)
			return a.minX < b.minX
		end)
		Assert.equals(pieces[1].minX, barrier.minX, "début de barrière couvert")
		Assert.equals(pieces[#pieces].maxX, barrier.maxX, "fin de barrière couverte")
		for i = 1, #pieces - 1 do
			Assert.equals(pieces[i].maxX, pieces[i + 1].minX, "partition sans trou ni chevauchement")
		end
		for _, opening in openings do
			Assert.isTrue(opening.width >= 8, "passage assez large pour un joueur")
		end
		for _, upper in segments.upper do
			Assert.isTrue(upper.yMin >= 7, "linteau au-dessus d'un joueur")
			Assert.isTrue(upper.yMax - upper.yMin >= 100, "linteau anti-saut haut (comme les barrières)")
			Assert.equals(upper.yMax, barrier.height, "linteau jusqu'au sommet de la barrière")
		end
		-- Les particules invisibles gardent les propriétés des barrières (CanQuery désactivé).
		Assert.equals(south.properties.CanQuery, false, "CanQuery désactivé")
		Assert.equals(south.properties.CastShadow, false, "CastShadow désactivé")
		Assert.equals(south.properties.Transparency, 1, "invisible")
	end)

	----------------------------------------------------------------------------
	-- D. Cycle jour/nuit
	----------------------------------------------------------------------------

	harness:add("jour/nuit : durée du cycle (10 min jour, 5 min nuit, 15 min total)", function()
		local config = CityConfig.DayNight
		Assert.equals(config.dayDuration, 600, "jour = 10 minutes")
		Assert.equals(config.nightDuration, 300, "nuit = 5 minutes")
		Assert.equals(config.cycleDuration, 900, "cycle = 15 minutes")
		Assert.equals(config.dayDuration + config.nightDuration, config.cycleDuration, "cohérence des durées")

		-- Périodes : matin, journée, soir, nuit, contiguës et complètes.
		Assert.equals(#config.periods, 4, "quatre périodes")
		Assert.equals(config.periods[1].id, "morning", "matin")
		Assert.equals(config.periods[2].id, "day", "journée")
		Assert.equals(config.periods[3].id, "evening", "soir")
		Assert.equals(config.periods[4].id, "night", "nuit")
		Assert.equals(config.periods[1].from, 0, "début du cycle")
		for i = 1, #config.periods - 1 do
			Assert.equals(config.periods[i].to, config.periods[i + 1].from, "périodes contiguës")
		end
		Assert.equals(config.periods[4].to, config.cycleDuration, "fin du cycle")
		local totalDuration = 0
		for _, period in config.periods do
			totalDuration += period.to - period.from
		end
		Assert.equals(totalDuration, config.cycleDuration, "somme des périodes = cycle")
	end)

	harness:add("jour/nuit : transitions progressives et boucle sans saut", function()
		local config = CityConfig.DayNight
		local frames = config.keyframes
		Assert.equals(frames[1].t, 0, "première image à 0")
		Assert.equals(frames[#frames].t, config.cycleDuration, "dernière image au cycle")
		-- Continuité de boucle : la dernière image égale la première (hors t).
		for _, field in
			{
				"clockTime",
				"brightness",
				"lampLevel",
				"interiorLevel",
				"nightFactor",
				"atmosphereDensity",
				"atmosphereHaze",
			}
		do
			if field == "clockTime" then
				-- L'heure brute boucle de 30 h (fin de nuit) vers 6 h (début de journée) : même heure modulo 24 h.
				Assert.isTrue(
					math.abs((frames[#frames][field] % 24) - frames[1][field]) < 1e-6,
					"boucle continue : clockTime modulo 24 h"
				)
			else
				Assert.equals(frames[#frames][field], frames[1][field], "boucle continue : " .. field)
			end
		end

		-- Balayage du cycle : aucune valeur ne saute d'un pas à l'autre.
		local previous: any = nil
		local maxBrightnessJump = 0
		local maxLampJump = 0
		local lastClockRaw = -1
		local seenPeriods: { [string]: boolean } = {}
		local t = 0
		while t < config.cycleDuration do
			local state = DayNightRules.getState(t, config)
			Assert.isTrue(state.clockTime >= 0 and state.clockTime < 24, "heure normalisée")
			Assert.isTrue(state.nightFactor >= 0 and state.nightFactor <= 1, "facteur nuit borné")
			Assert.isTrue(state.lampLevel >= 0 and state.lampLevel <= 1, "niveau lampadaires borné")
			Assert.isTrue(state.interiorLevel >= 0 and state.interiorLevel <= 1, "niveau intérieur borné")
			seenPeriods[state.period] = true
			if previous then
				maxBrightnessJump = math.max(maxBrightnessJump, math.abs(state.brightness - previous.brightness))
				maxLampJump = math.max(maxLampJump, math.abs(state.lampLevel - previous.lampLevel))
				Assert.isTrue(state.clockRaw >= lastClockRaw - 0.001, "heure qui avance sans reculer")
			end
			previous = state
			lastClockRaw = state.clockRaw
			t += 0.5
		end
		Assert.isTrue(maxBrightnessJump < 0.02, "luminosité sans saut brutal")
		Assert.isTrue(maxLampJump < 0.02, "lampadaires sans allumage brutal")
		Assert.isTrue(
			seenPeriods.morning and seenPeriods.day and seenPeriods.evening and seenPeriods.night,
			"4 périodes traversées"
		)

		-- Classement des périodes aux bornes.
		Assert.equals(DayNightRules.getPeriod(0, config), "morning", "lever = matin")
		Assert.equals(DayNightRules.getPeriod(119, config), "morning", "fin du matin")
		Assert.equals(DayNightRules.getPeriod(120, config), "day", "début de journée")
		Assert.equals(DayNightRules.getPeriod(359, config), "day", "fin de journée")
		Assert.equals(DayNightRules.getPeriod(360, config), "evening", "début du soir")
		Assert.equals(DayNightRules.getPeriod(599, config), "evening", "fin du soir")
		Assert.equals(DayNightRules.getPeriod(600, config), "night", "début de nuit")
		Assert.equals(DayNightRules.getPeriod(899, config), "night", "fin de nuit")
		Assert.equals(DayNightRules.getPeriod(900, config), "morning", "bouclage sur le matin")
	end)

	harness:add("jour/nuit : état des lampadaires et des lumières intérieures", function()
		local config = CityConfig.DayNight
		local midday = DayNightRules.getState(240, config)
		Assert.equals(midday.period, "day", "midi = journée")
		Assert.equals(midday.lampLevel, 0, "lampadaires éteints le jour")
		Assert.isFalse(DayNightRules.isLampOn(midday.lampLevel, config), "isLampOn faux le jour")
		Assert.isTrue(midday.brightness > 2.0, "lumière du jour forte")
		Assert.isTrue(DayNightRules.isInteriorLit(midday.interiorLevel, config), "intérieurs en veilleuse")

		local evening = DayNightRules.getState(480, config)
		Assert.equals(evening.period, "evening", "coucher du soleil = soir")
		Assert.isTrue(evening.lampLevel > config.lampThreshold, "lampadaires allumés le soir")
		Assert.isTrue(DayNightRules.isLampOn(evening.lampLevel, config), "isLampOn vrai le soir")

		local night = DayNightRules.getState(700, config)
		Assert.equals(night.period, "night", "nuit")
		Assert.equals(night.lampLevel, 1, "lampadaires à fond la nuit")
		Assert.isTrue(night.interiorLevel > 0.9, "intérieurs éclairés la nuit")
		local nightStart = DayNightRules.getState(600, config)
		Assert.equals(nightStart.interiorLevel, 1, "intérieurs à fond dès le début de la nuit")
		Assert.isTrue(night.brightness < 0.8, "lumière nocturne faible")
		Assert.isTrue(night.clockTime >= 19.6 or night.clockTime < 6, "heure nocturne")

		-- Transition : à mi-parcours du soir, les lampadaires sont à un niveau intermédiaire.
		local dusk = DayNightRules.getState(420, config)
		Assert.isTrue(dusk.lampLevel > 0 and dusk.lampLevel < 1, "allumage progressif des lampadaires")
		-- Tous les lampadaires existants sont recensés par StreetLight_1..16.
		local furniture = findDescendant(world, "StreetFurniture")
		local lamps = 0
		for _, child in furniture.children do
			if string.sub(child.name, 1, 11) == "StreetLight" then
				local lampPart = findChild(child, "Lamp")
				local light: any = nil
				if lampPart then
					for _, sub in lampPart.children do
						if sub.className == "PointLight" then
							light = sub
							break
						end
					end
				end
				Assert.isTruthy(light, child.name .. " : PointLight présent")
				Assert.isTrue(light.properties.Range ~= nil, "portée définie")
				lamps += 1
			end
		end
		Assert.equals(lamps, 16, "16 lampadaires existants")
	end)

	harness:add("jour/nuit : synchronisation de l'heure et joueur qui rejoint en cours de partie", function()
		local config = CityConfig.DayNight
		local epoch = 5000
		local cycle = config.cycleDuration

		-- Tous les joueurs calculent le même temps écoulé à partir de l'époque partagée.
		local now = epoch + 700
		local elapsedExisting = DayNightRules.getElapsed(now, epoch, cycle)
		Assert.equals(elapsedExisting, 700, "temps écoulé identique pour tous")
		local stateExisting = DayNightRules.getState(elapsedExisting, config)
		-- Un joueur qui rejoint au même instant reçoit exactement le même état.
		local elapsedJoiner = DayNightRules.getElapsed(now, epoch, cycle)
		local stateJoiner = DayNightRules.getState(elapsedJoiner, config)
		Assert.equals(stateJoiner.clockTime, stateExisting.clockTime, "même heure")
		Assert.equals(stateJoiner.period, stateExisting.period, "même période")
		Assert.equals(stateJoiner.lampLevel, stateExisting.lampLevel, "mêmes lampadaires")
		Assert.equals(stateJoiner.interiorLevel, stateExisting.interiorLevel, "mêmes lumières intérieures")
		Assert.equals(stateJoiner.brightness, stateExisting.brightness, "même luminosité")
		Assert.equals(stateJoiner.period, "night", "le joueur rejoint en pleine nuit")
		Assert.equals(stateJoiner.lampLevel, 1, "lampadaires déjà allumés à son arrivée")
		Assert.isTrue(stateJoiner.brightness < 0.7, "éclairage nocturne déjà appliqué")

		-- Bouclage du cycle et temps négatif (horloge avant l'époque).
		Assert.equals(DayNightRules.getElapsed(epoch + cycle + 130, epoch, cycle), 130, "bouclage du cycle")
		Assert.equals(
			DayNightRules.getElapsed(epoch - 100, epoch, cycle),
			cycle - 100,
			"temps négatif ramené dans le cycle"
		)
		Assert.equals(DayNightRules.getElapsed(epoch, epoch, cycle), 0, "début du cycle")
		Assert.equals(
			DayNightRules.signature(DayNightRules.getState(700, config)),
			DayNightRules.signature(stateJoiner),
			"signature stable pour un même instant"
		)
	end)

	harness:add("météo (préparation) : modificateur borné, sans changer l'heure ni la période", function()
		local config = CityConfig.DayNight
		local base = DayNightRules.getState(240, config)
		Assert.isFalse(base.weatherApplied, "aucune météo active par défaut")
		Assert.isFalse(config.weather.enabled, "météo non implémentée dans cette PR")

		local modified = DayNightRules.getState(240, config, {
			brightnessMultiplier = 0.5,
			ambientMultiplier = 0.8,
			colorMultiplier = 0.9,
			atmosphereDensityAdd = 0.2,
			hazeAdd = 0.8,
			lampBoost = 0.3,
		})
		Assert.isTrue(modified.weatherApplied, "modificateur appliqué")
		Assert.equals(modified.clockTime, base.clockTime, "heure inchangée")
		Assert.equals(modified.clockRaw, base.clockRaw, "heure brute inchangée")
		Assert.equals(modified.period, base.period, "période inchangée")
		Assert.equals(modified.elapsed, base.elapsed, "instant inchangé")
		Assert.isTrue(math.abs(modified.brightness - base.brightness * 0.5) < 1e-6, "luminosité multipliée")
		Assert.isTrue(math.abs(modified.atmosphereDensity - (base.atmosphereDensity + 0.2)) < 1e-6, "brume ajoutée")
		Assert.isTrue(math.abs(modified.atmosphereHaze - (base.atmosphereHaze + 0.8)) < 1e-6, "voile ajouté")
		Assert.isTrue(modified.lampLevel >= base.lampLevel, "lampadaires renforcés")
		Assert.isTrue(modified.ambient[1] <= base.ambient[1], "ambiance assombrie")

		-- Valeurs aberrantes bornées par CityConfig.DayNight.weather.
		local extreme = DayNightRules.getState(240, config, {
			brightnessMultiplier = 99,
			ambientMultiplier = -5,
			atmosphereDensityAdd = 50,
			hazeAdd = 999,
			lampBoost = 99,
		})
		Assert.isTrue(
			extreme.brightness <= base.brightness * config.weather.brightnessMax + 1e-6,
			"luminosité bornée"
		)
		Assert.isTrue(extreme.atmosphereDensity <= config.weather.densityMax + 1e-6, "densité bornée")
		Assert.isTrue(extreme.atmosphereHaze <= config.weather.hazeMax + 1e-6, "voile borné")
		Assert.equals(extreme.clockTime, base.clockTime, "heure toujours inchangée")

		-- Modificateur invalide (NaN) : retombe sur les valeurs neutres.
		local neutral = DayNightRules.applyWeatherModifier(base, { brightnessMultiplier = 0 / 0 }, config)
		Assert.isTrue(math.abs(neutral.brightness - base.brightness) < 1e-6, "NaN neutralisé")
		Assert.isTrue(neutral.weatherApplied, "modificateur neutre appliqué")

		-- Retour à une météo neutre (nil) : état de base intact.
		local cleared = DayNightRules.getState(240, config, nil)
		Assert.isFalse(cleared.weatherApplied, "météo effacée")
		Assert.equals(cleared.clockTime, base.clockTime, "heure conservée après effacement")
	end)
end

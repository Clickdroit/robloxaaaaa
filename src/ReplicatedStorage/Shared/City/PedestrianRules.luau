--!strict
--[[
	City.PedestrianRules
	Logique pure des piétons de ville (aucune API Roblox) : horaire déterministe des
	itinéraires (marche + arrêts aux points d'intérêt), pose à un instant donné,
	avancement protégé contre les blocages, validation des chemins et nettoyage.
	Utilisée par PedestrianService (serveur), CityController (client) et les tests Lune.
]]

export type Point = { x: number, z: number, wait: number }
export type Route = {
	id: string,
	waypoints: { Point },
	y: number,
	speed: number,
	startFraction: number,
}
export type Cycle = {
	segments: { any }, -- { a, b, travel, wait, dirX, dirZ, waitDirX, waitDirZ, distance }
	total: number,
	hasWait: boolean,
}
export type Pose = {
	x: number,
	z: number,
	y: number,
	dirX: number,
	dirZ: number,
	mode: string, -- "walk" ou "idle"
	segment: number,
	cycleTime: number,
	phase: number, -- 0..1 dans le cycle
}
export type Walker = {
	routeId: string,
	cycle: Cycle,
	elapsed: number,
	pose: Pose,
	recoveries: number,
}

local PedestrianRules = {}

local EPSILON = 1e-6

local function length2D(dx: number, dz: number): number
	return math.sqrt(dx * dx + dz * dz)
end

-- Construit l'horaire du cycle : trajet a->b puis attente éventuelle au point b.
function PedestrianRules.buildCycle(route: any, defaultSpeed: number): Cycle
	local speed = route.speed or defaultSpeed
	local segments: { any } = {}
	local total = 0
	local hasWait = false
	local waypoints = route.waypoints
	local count = #waypoints
	for i = 1, count do
		local a = waypoints[i]
		local b = waypoints[if i == count then 1 else i + 1]
		local dx, dz = b.x - a.x, b.z - a.z
		local dist = length2D(dx, dz)
		local dirX, dirZ = 0, 1
		if dist > EPSILON then
			dirX, dirZ = dx / dist, dz / dist
		end
		local travel = dist / speed
		local wait = b.wait or 0
		if wait > 0 then
			hasWait = true
		end
		table.insert(segments, {
			a = { x = a.x, z = a.z },
			b = { x = b.x, z = b.z },
			travel = travel,
			wait = wait,
			dirX = dirX,
			dirZ = dirZ,
			waitDirX = dirX,
			waitDirZ = dirZ,
			length = dist,
		})
		total += travel + wait
	end
	return { segments = segments, total = math.max(total, EPSILON), hasWait = hasWait }
end

-- Pose à un instant du cycle (temps écoulé modulo la durée du cycle).
function PedestrianRules.getPose(cycle: Cycle, route: any, elapsed: number): Pose
	local t = elapsed % cycle.total
	if t < 0 or t ~= t then
		t = 0
	end
	local y = route.y or 0.2
	for index, seg in cycle.segments do
		if t < seg.travel then
			local alpha = if seg.travel > EPSILON then t / seg.travel else 0
			return {
				x = seg.a.x + (seg.b.x - seg.a.x) * alpha,
				z = seg.a.z + (seg.b.z - seg.a.z) * alpha,
				y = y,
				dirX = seg.dirX,
				dirZ = seg.dirZ,
				mode = "walk",
				segment = index,
				cycleTime = cycle.total,
				phase = t / cycle.total,
			}
		end
		t -= seg.travel
		if t < seg.wait then
			return {
				x = seg.b.x,
				z = seg.b.z,
				y = y,
				dirX = seg.waitDirX,
				dirZ = seg.waitDirZ,
				mode = "idle",
				segment = index,
				cycleTime = cycle.total,
				phase = (elapsed % cycle.total) / cycle.total,
			}
		end
		t -= seg.wait
	end
	-- Repli (cycle nul ou erreur d'arrondi) : premier point du cycle.
	local first = cycle.segments[1]
	return {
		x = first.b.x,
		z = first.b.z,
		y = y,
		dirX = first.dirX,
		dirZ = first.dirZ,
		mode = "idle",
		segment = #cycle.segments,
		cycleTime = cycle.total,
		phase = 0,
	}
end

-- Temps écoulé partagé (secondes, dans [0, total[) depuis l'époque serveur :
-- un client qui rejoint en cours de partie place chaque piéton exactement
-- là où les autres joueurs le voient au même instant.
function PedestrianRules.getSharedElapsed(serverNow: number, epoch: number, total: number): number
	local elapsed = serverNow - epoch
	if type(elapsed) ~= "number" or elapsed ~= elapsed or elapsed == math.huge or elapsed == -math.huge then
		return 0
	end
	if type(total) ~= "number" or total <= 0 then
		return 0
	end
	elapsed = elapsed % total
	if elapsed < 0 then
		elapsed += total
	end
	return elapsed
end

-- Crée l'état d'un marcheur (déphasage initial pour éviter les départs simultanés).
-- `elapsedOffset` ajoute le temps écoulé depuis l'époque partagée (synchronisation des joueurs).
function PedestrianRules.createWalker(
	route: any,
	defaultSpeed: number,
	startFraction: number?,
	elapsedOffset: number?
): Walker
	local cycle = PedestrianRules.buildCycle(route, defaultSpeed)
	local fraction = startFraction or route.startFraction or 0
	fraction = fraction % 1
	if fraction < 0 then
		fraction += 1
	end
	local offset = elapsedOffset or 0
	if type(offset) ~= "number" or offset ~= offset or offset == math.huge or offset == -math.huge then
		offset = 0
	end
	local elapsed = (fraction * cycle.total + offset) % cycle.total
	local walker: Walker = {
		routeId = route.id,
		cycle = cycle,
		elapsed = elapsed,
		pose = PedestrianRules.getPose(cycle, route, elapsed),
		recoveries = 0,
	}
	return walker
end

-- Avance un marcheur de dt secondes, sans jamais le bloquer ni le téléporter :
-- - dt invalide (NaN, infini, négatif) ou trop grand (retour d'onglet) est neutralisé ;
-- - une pose invalide est réparée en repartant du point de cycle courant.
function PedestrianRules.stepWalker(walker: Walker, route: any, dt: number, maxStepSeconds: number): Pose
	local step = dt
	if type(step) ~= "number" or step ~= step or step == math.huge or step == -math.huge or step < 0 then
		step = 0
	end
	if step > maxStepSeconds then
		step = maxStepSeconds
		walker.recoveries += 1
	end
	local elapsed = (walker.elapsed + step) % walker.cycle.total
	if elapsed ~= elapsed then
		elapsed = 0
		walker.recoveries += 1
	end
	walker.elapsed = elapsed
	local pose = PedestrianRules.getPose(walker.cycle, route, elapsed)
	if pose.x ~= pose.x or pose.z ~= pose.z then
		walker.elapsed = 0
		walker.recoveries += 1
		pose = PedestrianRules.getPose(walker.cycle, route, 0)
	end
	walker.pose = pose
	return pose
end

-- Vrai si le carré d'emprise du PNJ (centre + demi-largeur) tient dans une zone marchable.
function PedestrianRules.isBodyInside(x: number, z: number, half: number, rects: { any }): boolean
	for _, r in rects do
		if x - half >= r.minX and x + half <= r.maxX and z - half >= r.minZ and z + half <= r.maxZ then
			return true
		end
	end
	-- Sinon, on vérifie que les quatre coins sont couverts par l'union des zones.
	for _, corner in { { x - half, z - half }, { x + half, z - half }, { x - half, z + half }, { x + half, z + half } } do
		local inside = false
		for _, r in rects do
			if corner[1] >= r.minX and corner[1] <= r.maxX and corner[2] >= r.minZ and corner[2] <= r.maxZ then
				inside = true
				break
			end
		end
		if not inside then
			return false
		end
	end
	return true
end

-- Vrai si le carré d'emprise touche un rectangle d'obstacle ou de parcelle.
local function squareOverlapsRect(
	x: number,
	z: number,
	half: number,
	minX: number,
	maxX: number,
	minZ: number,
	maxZ: number
): boolean
	return x + half > minX and x - half < maxX and z + half > minZ and z - half < maxZ
end

-- Liste les erreurs d'un itinéraire piéton (vide = valide).
function PedestrianRules.validateRoute(route: any, config: any): { string }
	local errors: { string } = {}
	local waypoints = route.waypoints or {}
	if #waypoints < 3 then
		table.insert(errors, string.format("%s : trop peu de points de passage", tostring(route.id)))
		return errors
	end
	if route.speed ~= nil and (type(route.speed) ~= "number" or route.speed <= 0) then
		table.insert(errors, string.format("%s : vitesse invalide", tostring(route.id)))
	end
	local half = config.bodyHalf or 1.05
	for index, wp in waypoints do
		local wait = wp.wait or 0
		if wait < 0 or wait > config.maxWaitSeconds then
			table.insert(errors, string.format("%s : attente invalide au point %d", tostring(route.id), index))
		end
	end
	local cycle = PedestrianRules.buildCycle(route, config.walkSpeed)
	local count = #waypoints
	for i = 1, count do
		local a = waypoints[i]
		local b = waypoints[if i == count then 1 else i + 1]
		local dx, dz = b.x - a.x, b.z - a.z
		local dist = length2D(dx, dz)
		local steps = math.max(1, math.ceil(dist / 0.5))
		for s = 0, steps do
			local alpha = s / steps
			local x = a.x + dx * alpha
			local z = a.z + dz * alpha
			if not PedestrianRules.isBodyInside(x, z, half, config.walkable) then
				table.insert(
					errors,
					string.format("%s : emprise hors trottoir/trottoir piéton (%.1f, %.1f)", tostring(route.id), x, z)
				)
				return errors
			end
			for _, ob in config.obstacles do
				if squareOverlapsRect(x, z, half, ob[1] - ob[3], ob[1] + ob[3], ob[2] - ob[4], ob[2] + ob[4]) then
					table.insert(
						errors,
						string.format("%s : collision obstacle (%.1f, %.1f)", tostring(route.id), x, z)
					)
					return errors
				end
			end
			local plots = config.plots
			if plots then
				for _, center in plots.centers do
					local halfPlot = plots.plotHalf
					if
						squareOverlapsRect(
							x,
							z,
							half,
							center.x - halfPlot,
							center.x + halfPlot,
							center.z - halfPlot,
							center.z + halfPlot
						)
					then
						table.insert(
							errors,
							string.format("%s : traversée d'une parcelle (%.1f, %.1f)", tostring(route.id), x, z)
						)
						return errors
					end
				end
			end
		end
	end
	-- Attente maximale continue : un arrêt ne dépasse jamais maxWaitSeconds.
	local maxPause = 0
	for _, seg in cycle.segments do
		maxPause = math.max(maxPause, seg.wait)
	end
	if maxPause > config.maxWaitSeconds then
		table.insert(errors, string.format("%s : arrêt trop long", tostring(route.id)))
	end
	return errors
end

-- Plan de peuplement : un PNJ par itinéraire (plafonné par maxPedestrians).
function PedestrianRules.planPedestrians(config: any): { any }
	local planned: { any } = {}
	for index, route in config.routes do
		local count = route.pedestrianCount or 1
		for k = 1, count do
			if #planned >= config.maxPedestrians then
				break
			end
			local fraction = (route.startFraction or 0) + (k - 1) / count
			fraction = fraction % 1
			table.insert(planned, {
				id = string.format("%s_%d", route.id, k),
				routeId = route.id,
				startFraction = fraction,
				routeIndex = index,
			})
		end
	end
	return planned
end

-- Retire les marcheurs dont le modèle a été supprimé (nettoyage client).
function PedestrianRules.pruneWalkers(walkers: { [any]: any }, isAlive: (any) -> boolean): number
	local removed: { any } = {}
	for key, entry in walkers do
		if not isAlive(entry) then
			table.insert(removed, key)
		end
	end
	for _, key in removed do
		walkers[key] = nil
	end
	return #removed
end

-- Assemble la configuration complète attendue par les règles à partir de Config.City.
-- Partagée par PedestrianService et les tests, pour tester exactement ce que le service utilise.
function PedestrianRules.buildConfig(cityConfig: any): any
	local ped = cityConfig.Pedestrians
	return {
		walkSpeed = ped.walkSpeed,
		bodyHalf = ped.bodyHalf,
		maxWaitSeconds = ped.maxWaitSeconds,
		maxStepSeconds = ped.maxStepSeconds,
		walkable = ped.walkable,
		obstacles = ped.obstacles,
		plots = cityConfig.PLOTS,
	}
end

return PedestrianRules

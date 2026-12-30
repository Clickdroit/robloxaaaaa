--!strict
--[[
	City.TrafficRules
	Logique pure de la circulation (aucune API Roblox) : construction des trajectoires
	arrondies, position déterministe d'un véhicule à un instant donné, plan de
	répartition des véhicules, validation des itinéraires et nettoyage.
	Utilisée par TrafficService (serveur), CityController (client) et les tests Lune.
]]

export type Point = { x: number, z: number }
export type Path = {
	points: { Point },
	dirs: { Point }, -- direction unitaire de chaque segment (i -> i+1)
	lengths: { number }, -- longueur de chaque segment
	cumulative: { number }, -- distance cumulée au début de chaque segment
	total: number,
	closed: boolean,
}
export type Window = { x: number, z: number, y: number, active: boolean, alpha: number, dirX: number, dirZ: number }

local TrafficRules = {}

local EPSILON = 1e-6

local function length2D(dx: number, dz: number): number
	return math.sqrt(dx * dx + dz * dz)
end

-- Construit une trajectoire : arrondit chaque virage d'une boucle par une courbe de
-- Bézier quadratique (rayon borné par la moitié des segments adjacents).
function TrafficRules.buildPath(waypoints: { Point }, closed: boolean, cornerRadius: number): Path
	local nodes: { Point } = {}
	for _, wp in waypoints do
		if #nodes == 0 or length2D(wp.x - nodes[#nodes].x, wp.z - nodes[#nodes].z) > EPSILON then
			table.insert(nodes, { x = wp.x, z = wp.z })
		end
	end
	if closed and #nodes > 1 then
		local first = nodes[1]
		local last = nodes[#nodes]
		if length2D(first.x - last.x, first.z - last.z) <= EPSILON then
			table.remove(nodes)
		end
	end

	local result: { Point } = {}
	local count = #nodes
	if closed and count >= 3 and cornerRadius > 0 then
		for i = 1, count do
			local prev = nodes[if i == 1 then count else i - 1]
			local cur = nodes[i]
			local nxt = nodes[if i == count then 1 else i + 1]
			local inLen = length2D(cur.x - prev.x, cur.z - prev.z)
			local outLen = length2D(nxt.x - cur.x, nxt.z - cur.z)
			local inX, inZ = (cur.x - prev.x) / inLen, (cur.z - prev.z) / inLen
			local outX, outZ = (nxt.x - cur.x) / outLen, (nxt.z - cur.z) / outLen
			local cross = inX * outZ - inZ * outX
			if math.abs(cross) < 1e-4 then
				table.insert(result, { x = cur.x, z = cur.z })
			else
				local cut = math.min(cornerRadius, inLen * 0.5, outLen * 0.5)
				local enterX, enterZ = cur.x - inX * cut, cur.z - inZ * cut
				local exitX, exitZ = cur.x + outX * cut, cur.z + outZ * cut
				table.insert(result, { x = enterX, z = enterZ })
				local steps = 5
				for s = 1, steps - 1 do
					local t = s / steps
					local a = (1 - t) * (1 - t)
					local b = 2 * (1 - t) * t
					local c = t * t
					table.insert(result, {
						x = a * enterX + b * cur.x + c * exitX,
						z = a * enterZ + b * cur.z + c * exitZ,
					})
				end
				table.insert(result, { x = exitX, z = exitZ })
			end
		end
	else
		result = nodes
	end

	local dirs: { Point } = {}
	local lengths: { number } = {}
	local cumulative: { number } = {}
	local total = 0
	local segmentCount = if closed then #result else #result - 1
	for i = 1, segmentCount do
		local a = result[i]
		local b = result[if i == #result then 1 else i + 1]
		local dx, dz = b.x - a.x, b.z - a.z
		local len = length2D(dx, dz)
		table.insert(dirs, { x = dx / len, z = dz / len })
		table.insert(lengths, len)
		table.insert(cumulative, total)
		total += len
	end
	return { points = result, dirs = dirs, lengths = lengths, cumulative = cumulative, total = total, closed = closed }
end

-- Position, direction et segment courant à une distance donnée le long du trajet.
function TrafficRules.getPositionAt(path: Path, distance: number): (number, number, number, number, number)
	local d = distance
	if path.closed then
		d = d % path.total
		if d < 0 then
			d += path.total
		end
	else
		d = math.clamp(distance, 0, path.total)
	end
	-- Recherche binaire du segment (tableaux de petite taille mais appelés chaque image).
	local lo, hi = 1, #path.cumulative
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if path.cumulative[mid] <= d then
			lo = mid
		else
			hi = mid - 1
		end
	end
	local index = lo
	local segmentStart = path.cumulative[index]
	local dir = path.dirs[index]
	local offset = d - segmentStart
	return path.points[index].x + dir.x * offset, path.points[index].z + dir.z * offset, dir.x, dir.z, index
end

-- Longueur totale d'un itinéraire brut (sans arrondi) pour les tests de capacité.
function TrafficRules.rawLength(waypoints: { Point }, closed: boolean): number
	local total = 0
	for i = 1, #waypoints - 1 do
		total += length2D(waypoints[i + 1].x - waypoints[i].x, waypoints[i + 1].z - waypoints[i].z)
	end
	if closed and #waypoints > 1 then
		local first, last = waypoints[1], waypoints[#waypoints]
		total += length2D(first.x - last.x, first.z - last.z)
	end
	return total
end

-- Retrouve un itinéraire par son identifiant.
function TrafficRules.getRoute(trafficConfig: any, routeId: string): any?
	for _, route in trafficConfig.routes do
		if route.id == routeId then
			return route
		end
	end
	return nil
end

-- Durées d'un cycle de véhicule : trajet + attente de réapparition.
function TrafficRules.getCycle(route: any, path: Path): { travel: number, respawn: number, total: number }
	local speed = route.speed or 20
	local travel = path.total / speed
	local respawn = if route.kind == "loop" then 0 else (route.respawnDelay or 8)
	return { travel = travel, respawn = respawn, total = travel + respawn }
end

-- État d'un véhicule à l'instant `elapsed` (secondes depuis l'époque partagée).
-- Renvoie x, z, direction, actif (false pendant la réapparition) et opacité (0..1).
function TrafficRules.getVehicleState(
	route: any,
	path: Path,
	startOffset: number,
	elapsed: number,
	fadeDistance: number
): Window
	local speed = route.speed or 20
	local cycle = TrafficRules.getCycle(route, path)
	local t = (startOffset + elapsed) % cycle.total
	if t < 0 then
		t += cycle.total
	end
	if route.kind == "loop" then
		local x, z, dx, dz = TrafficRules.getPositionAt(path, t * speed)
		return { x = x, z = z, y = 0.1, active = true, alpha = 1, dirX = dx, dirZ = dz }
	end
	if t >= cycle.travel then
		return { x = 0, z = 0, y = 0.1, active = false, alpha = 0, dirX = 0, dirZ = 1 }
	end
	local distance = t * speed
	local x, z, dx, dz = TrafficRules.getPositionAt(path, distance)
	local alpha = 1
	if fadeDistance > 0 then
		local edge = math.min(distance, path.total - distance)
		alpha = math.clamp(edge / fadeDistance, 0, 1)
	end
	return { x = x, z = z, y = 0.1, active = true, alpha = alpha, dirX = dx, dirZ = dz }
end

-- Répartit les véhicules sur les itinéraires en respectant le plafond et l'espacement.
-- Renvoie la liste des véhicules : { routeId, startOffset, speed, seed, colorIndex }.
function TrafficRules.planVehicles(trafficConfig: any): { any }
	local planned: { any } = {}
	local colorIndex = 0
	for _, route in trafficConfig.routes do
		local closed = route.kind == "loop"
		local path = TrafficRules.buildPath(route.waypoints, closed, trafficConfig.cornerRadius)
		local speed = route.speed or trafficConfig.defaultSpeed
		local cycle = TrafficRules.getCycle(route, path)
		local maxBySpacing: number
		if closed then
			maxBySpacing = math.max(1, math.floor(path.total / trafficConfig.minGap))
		else
			-- Sur une ligne, deux véhicules actifs se suivent à la vitesse commune :
			-- l'écart minimal vaut minGap, et l'attente de réapparition laisse passer les autres.
			maxBySpacing = math.max(1, math.floor(cycle.total / ((trafficConfig.minGap / speed) + cycle.respawn * 0.5)))
		end
		local count = math.min(route.vehicleCount or 1, maxBySpacing)
		for i = 1, count do
			colorIndex = (colorIndex % #(trafficConfig.colors or { 1 })) + 1
			-- Décalage en secondes dans le cycle (identique aux boucles et aux lignes).
			local offset = (i - 1) * (cycle.total / count)
			table.insert(planned, {
				id = string.format("%s_%d", route.id, i),
				routeId = route.id,
				startOffset = offset,
				speed = speed,
				colorIndex = (route.colorStart or 1) + i - 2,
				seed = colorIndex * 7 + i,
			})
		end
	end
	-- Plafond global : on retire les derniers véhicules planifiés (itinéraires en fin de liste).
	while #planned > trafficConfig.maxVehicles do
		table.remove(planned)
	end
	for i, vehicle in planned do
		vehicle.colorIndex = ((vehicle.colorIndex - 1) % #(trafficConfig.colors or { 1 })) + 1
		vehicle.seed = i * 13 + vehicle.colorIndex
	end
	return planned
end

-- Vrai si le point est dans un rectangle de chaussée (marge comprise).
function TrafficRules.isOnRoad(x: number, z: number, roads: { any }, margin: number?): boolean
	local m = margin or 0
	for _, road in roads do
		if x >= road.minX + m and x <= road.maxX - m and z >= road.minZ + m and z <= road.maxZ - m then
			return true
		end
	end
	return false
end

-- Vrai si le point est dans une parcelle (emprise construite + marge).
function TrafficRules.isInPlot(x: number, z: number, plots: any, margin: number?): boolean
	local m = margin or 0
	for _, center in plots.centers do
		if math.abs(x - center.x) <= plots.plotHalf + m and math.abs(z - center.z) <= plots.plotHalf + m then
			return true
		end
	end
	return false
end

-- Vrai si le point est dans une zone d'intersection.
function TrafficRules.findIntersection(x: number, z: number, intersections: { any }): any?
	for _, zone in intersections do
		if math.abs(x - zone.x) <= zone.halfX and math.abs(z - zone.z) <= zone.halfZ then
			return zone
		end
	end
	return nil
end

-- Liste les erreurs d'un itinéraire (vide = valide).
-- Vérifie : points sur la chaussée, absence de traversée des parcelles, et virages
-- situés dans une intersection déclarée.
function TrafficRules.validateRoute(route: any, trafficConfig: any): { string }
	local errors: { string } = {}
	local closed = route.kind == "loop"
	local waypoints = route.waypoints or {}
	if (closed and #waypoints < 3) or (not closed and #waypoints < 2) then
		table.insert(errors, string.format("%s : trop peu de points de passage", tostring(route.id)))
		return errors
	end
	if route.speed ~= nil and (type(route.speed) ~= "number" or route.speed <= 0) then
		table.insert(errors, string.format("%s : vitesse invalide", tostring(route.id)))
	end
	if route.vehicleCount ~= nil and (type(route.vehicleCount) ~= "number" or route.vehicleCount < 1) then
		table.insert(errors, string.format("%s : nombre de véhicules invalide", tostring(route.id)))
	end
	for index, wp in waypoints do
		if not TrafficRules.isOnRoad(wp.x, wp.z, trafficConfig.roads, 0) then
			table.insert(errors, string.format("%s : point %d hors chaussée", tostring(route.id), index))
		end
		if TrafficRules.isInPlot(wp.x, wp.z, trafficConfig.plots or { centers = {} }, 0) then
			table.insert(errors, string.format("%s : point %d dans une parcelle", tostring(route.id), index))
		end
	end
	-- Virages : chaque point dont la direction change doit être dans une intersection.
	local nodeCount = #waypoints
	for i = 1, nodeCount do
		if closed or (i > 1 and i < nodeCount) then
			local prev = waypoints[if i == 1 then nodeCount else i - 1]
			local cur = waypoints[i]
			local nxt = waypoints[if i == nodeCount then 1 else i + 1]
			local inX, inZ = cur.x - prev.x, cur.z - prev.z
			local outX, outZ = nxt.x - cur.x, nxt.z - cur.z
			local inLen = length2D(inX, inZ)
			local outLen = length2D(outX, outZ)
			if inLen > EPSILON and outLen > EPSILON then
				local cross = (inX / inLen) * (outZ / outLen) - (inZ / inLen) * (outX / outLen)
				if math.abs(cross) > 0.2 then
					if TrafficRules.findIntersection(cur.x, cur.z, trafficConfig.intersections) == nil then
						table.insert(errors, string.format("%s : virage %d hors intersection", tostring(route.id), i))
					end
				end
			end
		end
	end
	-- Échantillonnage de la trajectoire : chaussée, parcelles et sens de circulation.
	local path = TrafficRules.buildPath(waypoints, closed, trafficConfig.cornerRadius)
	local margin = trafficConfig.vehicleHalfWidth or 0.95
	local step = 2
	local d = 0
	while d <= path.total do
		local x, z = TrafficRules.getPositionAt(path, d)
		if not TrafficRules.isOnRoad(x, z, trafficConfig.roads, 0) then
			table.insert(errors, string.format("%s : trajectoire hors chaussée à %.0f studs", tostring(route.id), d))
			break
		end
		local plots = trafficConfig.plots
		if plots and TrafficRules.isInPlot(x, z, plots, margin) then
			table.insert(
				errors,
				string.format("%s : trajectoire dans une parcelle à %.0f studs", tostring(route.id), d)
			)
			break
		end
		d += step
	end
	-- Sens de circulation (conduite à droite) : sur chaque segment droit, la voie est
	-- du côté droit du centre de la chaussée.
	for i = 1, nodeCount do
		local a = waypoints[i]
		local b = waypoints[if i == nodeCount then 1 else i + 1]
		if closed or i < nodeCount then
			local midX, midZ = (a.x + b.x) * 0.5, (a.z + b.z) * 0.5
			local dx, dz = b.x - a.x, b.z - a.z
			for _, road in trafficConfig.roads do
				if midX >= road.minX and midX <= road.maxX and midZ >= road.minZ and midZ <= road.maxZ then
					local cx, cz = (road.minX + road.maxX) * 0.5, (road.minZ + road.maxZ) * 0.5
					if math.abs(dx) > math.abs(dz) then
						-- Segment est-ouest : +X roule au sud (+Z), -X au nord (-Z).
						if (dx > 0 and midZ < cz) or (dx < 0 and midZ > cz) then
							table.insert(
								errors,
								string.format("%s : sens de circulation incorrect (segment %d)", tostring(route.id), i)
							)
						end
					else
						-- Segment nord-sud : +Z roule à l'ouest (-X), -Z à l'est (+X).
						if (dz > 0 and midX > cx) or (dz < 0 and midX < cx) then
							table.insert(
								errors,
								string.format("%s : sens de circulation incorrect (segment %d)", tostring(route.id), i)
							)
						end
					end
					break
				end
			end
		end
	end
	return errors
end

-- Interpole un cap (angle en radians) vers un cap cible sans dépasser maxDelta.
function TrafficRules.smoothHeading(current: number, target: number, maxDelta: number): number
	local diff = (target - current + math.pi) % (2 * math.pi) - math.pi
	if math.abs(diff) <= maxDelta then
		return target
	end
	return current + (if diff > 0 then maxDelta else -maxDelta)
end

-- Retire de la table les entrées dont le modèle n'existe plus (nettoyage client).
function TrafficRules.pruneTracked(tracked: { [any]: any }, isAlive: (any) -> boolean): number
	local removed: { any } = {}
	for key, entry in tracked do
		if not isAlive(entry) then
			table.insert(removed, key)
		end
	end
	for _, key in removed do
		tracked[key] = nil
	end
	return #removed
end

-- Assemble la configuration complète attendue par les règles à partir de Config.City.
-- Partagée par TrafficService et les tests, pour tester exactement ce que le service utilise.
function TrafficRules.buildConfig(cityConfig: any): any
	local traffic = cityConfig.Traffic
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
		plots = cityConfig.PLOTS,
	}
end

return TrafficRules

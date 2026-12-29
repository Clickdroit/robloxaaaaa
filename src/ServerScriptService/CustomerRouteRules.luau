--!strict
--[[
	CustomerRouteRules (module serveur, pur Luau : aucune API Roblox)
	Calcul des points de passage d'un client vers le comptoir :
	- sans porte (restaurant legacy) : entrée → place du comptoir ;
	- avec une porte (restaurant startup ouvert) : entrée → passage de porte → place du
	  comptoir, et l'inverse à la sortie. Le point de porte évite le mur avant qui entoure
	  l'ouverture d'entrée de la salle.

	Les points sont de simples tables { x, y, z } : aucune dépendance à Vector3, donc
	testables hors Studio avec Lune. CustomerService les convertit en Vector3.
]]

export type Point = {
	x: number,
	y: number,
	z: number,
}

export type CounterRoute = {
	approach: { Point },
	exit: { Point },
}

local CustomerRouteRules = {}

-- Distance de l'arche d'entrée devant le centre de la parcelle (axe Z, côté rue).
CustomerRouteRules.GATE_OFFSET_Z = 12.4

local function onGround(source: Point): Point
	return { x = source.x, y = 0, z = source.z }
end

-- Trajet d'un client vers la place du comptoir.
-- center = centre de la parcelle, markerPosition = position du repère du comptoir,
-- doorway = position du passage de porte (nil si aucun mur à traverser).
function CustomerRouteRules.counterRoute(center: Point, markerPosition: Point, doorway: Point?): CounterRoute
	local gateIn: Point = { x = center.x, y = 0, z = center.z + CustomerRouteRules.GATE_OFFSET_Z }
	local target = onGround(markerPosition)
	if doorway ~= nil then
		local door = onGround(doorway)
		return { approach = { gateIn, door, target }, exit = { door, gateIn } }
	end
	return { approach = { gateIn, target }, exit = { gateIn } }
end

return CustomerRouteRules

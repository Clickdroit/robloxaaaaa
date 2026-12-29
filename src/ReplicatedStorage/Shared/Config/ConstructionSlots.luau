--!strict
--[[
	Config.ConstructionSlots
	Emplacements physiques du terrain (refonte tycoon) : un emplacement par construction du
	catalogue. Module pur (aucune API Roblox) : partagé serveur + client et testable avec Lune.

	Chaque emplacement est un disque praticable (centre x/z relatifs au centre de la parcelle
	et rayon de marche). Le joueur marche sur l'emplacement pour demander son déblocage ;
	le serveur valide tout. Les coordonnées sont cohérentes avec les constructeurs
	(PlotBuilder/Constructions) : le four, le comptoir et le présentoir sont sur la dalle,
	les extensions occupent les annexes autour de la salle, les autres emplacements sont
	répartis devant et autour du bâtiment.

	Le module ne dépend ni de Roblox ni de Config : il fixe aussi les noms de modèles et la
	hauteur du sol sous chaque emplacement (dalle ou terre).
]]

export type SlotDef = {
	id: string, -- identifiant du catalogue Config.Constructions
	x: number, -- position relative au centre de la parcelle (studs)
	z: number,
	radius: number, -- rayon de marche sur l'emplacement (studs)
}

local ConstructionSlots = {}

-- Portée horizontale (studs) dans laquelle le client affiche l'hologramme le plus proche.
ConstructionSlots.DETECT_RANGE = 10

-- Tolérance horizontale serveur (studs) au-delà du rayon de l'emplacement : le serveur
-- accepte une demande de déblocage si le personnage est à moins de rayon + tolérance du
-- centre (la hauteur est vérifiée séparément, voir VERTICAL_TOLERANCE).
ConstructionSlots.SERVER_TOLERANCE = 2.5

-- Hauteur typique du HumanoidRootPart au-dessus du sol (studs) : le personnage debout a
-- son root à environ 3 studs du sol (R6 comme R15).
ConstructionSlots.CHARACTER_ROOT_HEIGHT = 3.0

-- Marge verticale acceptée autour de cette hauteur (studs) : un joueur debout sur
-- l'emplacement est accepté, un joueur sur le toit ou en hauteur est refusé. La plage
-- couvre le sol de terre et la dalle (0,3 stud d'écart) ainsi qu'un petit saut.
ConstructionSlots.VERTICAL_TOLERANCE = 2.5

-- Délai anti-spam entre deux déblocages acceptés sur une même parcelle (secondes).
ConstructionSlots.ACTION_COOLDOWN = 0.2

-- Mesures du terrain (identiques à PlotBuilder.Common et Foundation).
ConstructionSlots.PLOT_TOP = 0.4 -- dessus du sol de terre
ConstructionSlots.SLAB_TOP = 0.7 -- dessus de la dalle de fondation
ConstructionSlots.SLAB_HALF_X = 12
ConstructionSlots.SLAB_HALF_Z = 8.5
ConstructionSlots.SLAB_CENTER_Z = -5.5

-- Noms des modèles construits dans la parcelle (dossier racine de la parcelle).
local MODEL_NAMES: { [string]: string } = {
	foundation = "Foundation",
	walls = "Walls",
	windows = "Windows",
	door = "Door",
	roof = "Roof",
	oven = "Oven",
	counter = "Counter",
	display = "Display",
	tables = "Tables",
	lighting = "Lighting",
	decor = "Decor",
	terrace = "Terrace",
	storage = "Storage",
	proKitchen = "ProKitchen",
	diningRoom = "DiningRoom",
}
ConstructionSlots.MODEL_NAMES = MODEL_NAMES

-- Emplacements, dans l'ordre du catalogue. Les disques ne se chevauchent pas et restent
-- dans les limites du terrain (vérifié par les tests).
ConstructionSlots.SLOTS = {
	{ id = "foundation", x = 0, z = 5.8, radius = 2.0 },
	{ id = "walls", x = -5.5, z = 6.5, radius = 1.7 },
	{ id = "windows", x = -9.5, z = 11.0, radius = 1.6 },
	{ id = "door", x = 0, z = 12.5, radius = 1.6 },
	{ id = "roof", x = 5.5, z = 6.5, radius = 1.7 },
	{ id = "oven", x = -4.6, z = -10.0, radius = 2.4 },
	{ id = "counter", x = 5.0, z = -1.0, radius = 2.4 },
	{ id = "display", x = 7.8, z = -6.5, radius = 2.0 },
	{ id = "tables", x = -7.5, z = -2.0, radius = 1.8 },
	{ id = "lighting", x = -4.5, z = 11.0, radius = 1.6 },
	{ id = "decor", x = 13.8, z = 12.5, radius = 1.5 },
	{ id = "terrace", x = 8.0, z = 13.0, radius = 1.7 },
	{ id = "storage", x = 14.0, z = -12.0, radius = 1.6 },
	{ id = "proKitchen", x = 14.0, z = -5.5, radius = 1.6 },
	{ id = "diningRoom", x = -14.0, z = -6.0, radius = 1.6 },
} :: { SlotDef }

local byId: { [string]: SlotDef } = {}
for _, slot in ConstructionSlots.SLOTS do
	byId[slot.id] = slot
end
ConstructionSlots.ById = byId

-- Renvoie l'emplacement d'un identifiant, ou nil s'il est inconnu.
function ConstructionSlots.get(id: string): SlotDef?
	return byId[id]
end

-- Vrai si le point (x, z) relatif au centre est au-dessus de la dalle de fondation.
function ConstructionSlots.isOnSlab(x: number, z: number): boolean
	return math.abs(x) <= ConstructionSlots.SLAB_HALF_X
		and math.abs(z - ConstructionSlots.SLAB_CENTER_Z) <= ConstructionSlots.SLAB_HALF_Z
end

-- Hauteur du sol (relative au centre de la parcelle) sous un point : dalle si la fondation
-- est construite et que le point est dans son emprise, sinon terre du terrain.
function ConstructionSlots.getFloorY(x: number, z: number, foundationBuilt: boolean): number
	if foundationBuilt and ConstructionSlots.isOnSlab(x, z) then
		return ConstructionSlots.SLAB_TOP
	end
	return ConstructionSlots.PLOT_TOP
end

-- Distance horizontale entre un point et un emplacement.
function ConstructionSlots.horizontalDistance(x: number, z: number, slot: SlotDef): number
	local dx = x - slot.x
	local dz = z - slot.z
	return math.sqrt(dx * dx + dz * dz)
end

-- Vrai si le point (x, z) est sur l'emplacement (rayon de marche).
function ConstructionSlots.isOnSlot(x: number, z: number, slot: SlotDef): boolean
	return ConstructionSlots.horizontalDistance(x, z, slot) <= slot.radius
end

-- Vrai si la hauteur du HumanoidRootPart (rootY) correspond à un personnage debout sur le
-- sol d'hauteur floorY : ni sous le terrain, ni sur le toit ou un meuble. La marge couvre
-- la hauteur naturelle du root, l'écart terre/dalle et un petit saut.
function ConstructionSlots.isWithinVerticalTolerance(rootY: number, floorY: number): boolean
	if rootY ~= rootY or floorY ~= floorY then
		return false
	end
	local offset = rootY - floorY
	local minOffset = ConstructionSlots.CHARACTER_ROOT_HEIGHT - ConstructionSlots.VERTICAL_TOLERANCE
	local maxOffset = ConstructionSlots.CHARACTER_ROOT_HEIGHT + ConstructionSlots.VERTICAL_TOLERANCE
	return offset >= minOffset and offset <= maxOffset
end

-- Vrai si le personnage (position monde du HumanoidRootPart) peut débloquer l'emplacement :
-- distance horizontale <= rayon + SERVER_TOLERANCE ET hauteur compatible avec le sol sous
-- l'emplacement (terre ou dalle). Règle pure utilisée par le serveur et vérifiée par les tests.
function ConstructionSlots.isWithinReach(
	x: number,
	y: number,
	z: number,
	slot: SlotDef,
	center: { x: number, y: number, z: number },
	foundationBuilt: boolean
): boolean
	local dx = x - center.x
	local dz = z - center.z
	if ConstructionSlots.horizontalDistance(dx, dz, slot) > slot.radius + ConstructionSlots.SERVER_TOLERANCE then
		return false
	end
	local floorY = center.y + ConstructionSlots.getFloorY(slot.x, slot.z, foundationBuilt)
	return ConstructionSlots.isWithinVerticalTolerance(y, floorY)
end

-- Position monde du centre de l'emplacement (x, y au sol, z).
function ConstructionSlots.getPadPosition(
	slot: SlotDef,
	center: { x: number, y: number, z: number },
	foundationBuilt: boolean
): { x: number, y: number, z: number }
	return {
		x = center.x + slot.x,
		y = center.y + ConstructionSlots.getFloorY(slot.x, slot.z, foundationBuilt),
		z = center.z + slot.z,
	}
end

return ConstructionSlots

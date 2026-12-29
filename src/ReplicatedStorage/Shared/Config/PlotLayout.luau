--!strict
--[[
	Config.PlotLayout
	Dimensions et disposition des 8 parcelles en grille urbaine (2 rangées de 4 terrains).
	Module pur (aucune API Roblox) : partagé serveur + client et testable hors Studio.
	Toutes les parcelles conservent l'orientation +Z (façade et entrée côté +Z, donnant
	chacune sur un trottoir et une avenue dédiée).
]]

export type PlotSlotInfo = {
	slot: number,
	row: number,
	col: number,
	x: number,
	y: number,
	z: number,
	label: string,
	streetName: string,
}

local PlotLayout = {}

-- Nombre de parcelles disponibles sur un serveur (8 joueurs maximum).
PlotLayout.MAX_PLOTS = 8
PlotLayout.GRID_ROWS = 2
PlotLayout.GRID_COLS = 4

-- Espacement entre centres de parcelles (en studs) :
-- - 68 studs en X = 32 (parcelle) + 16 (marge extensions PR #33) + 20 (rue transversale + trottoirs)
-- - 106 studs en Z = 2 rangées séparées par l'avenue principale, la place centrale et les marges arrière
PlotLayout.PLOT_SPACING_X = 68
PlotLayout.PLOT_SPACING_Z = 106
PlotLayout.PLOT_SPACING = PlotLayout.PLOT_SPACING_X

-- Largeur et profondeur d'une parcelle construite (en studs).
PlotLayout.PLOT_SIZE = 32

-- Marge réservée autour de chaque parcelle pour les futures extensions (PR #33).
PlotLayout.EXTENSION_BUFFER_X = 8
PlotLayout.EXTENSION_BUFFER_Z = 10

-- Coordonnées Z des deux rangées (façade orientée vers +Z).
PlotLayout.ROW_Z = { -58, 48 }
PlotLayout.COL_X = { -102, -34, 34, 102 }

-- Point d'apparition central de la ville (place centrale) tant qu'aucun terrain n'est choisi.
PlotLayout.CITY_SPAWN = { x = 0, y = 4, z = 0 }

-- Limites de la zone jouable (périmètre intérieur des barrières invisibles).
PlotLayout.WORLD_BOUNDS = {
	minX = -152,
	maxX = 152,
	minZ = -108,
	maxZ = 102,
}

local STREET_NAMES = {
	[1] = "Avenue Centrale (Nord)",
	[2] = "Boulevard du Sud",
}

-- Renvoie les coordonnées (x, y, z) du centre d'un emplacement (1..MAX_PLOTS).
function PlotLayout.getSlotCoords(slot: number): (number, number, number)
	assert(slot >= 1 and slot <= PlotLayout.MAX_PLOTS and math.floor(slot) == slot, "Emplacement invalide")
	local row = math.floor((slot - 1) / PlotLayout.GRID_COLS) + 1
	local col = ((slot - 1) % PlotLayout.GRID_COLS) + 1
	return PlotLayout.COL_X[col], 0, PlotLayout.ROW_Z[row]
end

-- Renvoie la liste structurée des 8 emplacements de la ville.
function PlotLayout.getSlots(): { PlotSlotInfo }
	local list: { PlotSlotInfo } = {}
	for slot = 1, PlotLayout.MAX_PLOTS do
		local row = math.floor((slot - 1) / PlotLayout.GRID_COLS) + 1
		local col = ((slot - 1) % PlotLayout.GRID_COLS) + 1
		local x, y, z = PlotLayout.getSlotCoords(slot)
		table.insert(list, {
			slot = slot,
			row = row,
			col = col,
			x = x,
			y = y,
			z = z,
			label = string.format("Terrain %d", slot),
			streetName = STREET_NAMES[row] or "Rue de la Ville",
		})
	end
	return list
end

return PlotLayout

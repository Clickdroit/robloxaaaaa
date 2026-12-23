--!strict
--[[
	Config.PlotLayout
	Dimensions et disposition des parcelles (utilisées par le serveur pour construire le décor).
]]

local PlotLayout = {}

-- Nombre de parcelles disponibles sur un serveur.
-- Les joueurs en plus attendent qu'une parcelle se libère.
-- Le sol s'élargit tout seul si tu augmentes ce nombre.
PlotLayout.MAX_PLOTS = 6

-- Distance entre le centre de deux parcelles (en studs).
PlotLayout.PLOT_SPACING = 40

-- Largeur et profondeur d'une parcelle (en studs).
PlotLayout.PLOT_SIZE = 32

return PlotLayout

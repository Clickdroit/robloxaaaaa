--!strict
--[[
	Config.Reviews
	Avis, réputation et classement : limites d'affichage partagées serveur + client.
	Les paramètres et formules de réputation, les délais anti-spam et les formats d'étoiles
	et de pseudo réservés au serveur sont dans ServerConfig.Reviews et ServerConfig.Security.
]]

local Reviews = {}

Reviews.Reviews = {
	cooldownSeconds = 600, -- un seul avis par couple visiteur/pizzeria toutes les 10 min
	maxRatings = 1_000_000, -- plafond du nombre d'avis comptés par pizzeria
}

Reviews.Leaderboard = {
	topCount = 5, -- nombre de pizzerias affichées dans chaque top
}

return Reviews

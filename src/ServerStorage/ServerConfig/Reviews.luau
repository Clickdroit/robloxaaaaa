--!strict
--[[
	ServerConfig.Reviews
	Avis, réputation et classement : paramètres, formules et formats réservés au serveur.
	Le client ne lit que les limites d'affichage dans Config.Reviews et Config.Leaderboard.
]]

local Reviews = {}

-- Paramètres serveur des avis et de la réputation.
Reviews.TIP_BONUS_MAX = 0.25 -- bonus maximal de pourboires (+25 %) pour une note moyenne de 5 étoiles
Reviews.TIP_BASE_STARS = 3 -- en dessous de 3 étoiles de moyenne : aucun bonus
Reviews.MAX_STARS = 5 -- nombre maximal d'étoiles d'une note
Reviews.AMBIANCE_WEIGHT = 2 -- poids de la note d'ambiance (en « avis virtuels ») dans la note globale
-- Bonus de chance VIP selon la note globale (avis + ambiance) :
-- en dessous de 4,0 étoiles : ×1 ; à 4,5 étoiles et plus : ×1,6 (plafonné).
Reviews.VIP_RATING_MIN = 4.0
Reviews.VIP_RATING_MAX = 4.5
Reviews.VIP_RATING_MAX_BONUS = 0.6
Reviews.LEADERBOARD_REFRESH_SECONDS = 10 -- le classement du serveur est recalculé toutes les 10 secondes
Reviews.LEADERBOARD_MAX_NAME_LENGTH = 20 -- longueur maximale d'un pseudo affiché

-- Note moyenne des avis visiteurs d'une pizzeria (0 si aucun avis).
function Reviews.getAverageRating(ratingSum: number, ratingCount: number): number
	if ratingCount <= 0 then
		return 0
	end
	return ratingSum / ratingCount
end

-- Note globale (0 à Reviews.MAX_STARS) : avis des visiteurs + note d'ambiance (propreté, déco, vitesse).
-- Sans avis visiteur, la note globale est simplement la note d'ambiance.
function Reviews.getCombinedRating(ratingSum: number, ratingCount: number, ambianceStars: number): number
	local maxStars = Reviews.MAX_STARS
	local ambiance = math.clamp(ambianceStars, 0, maxStars)
	local count = math.max(0, ratingCount)
	if count <= 0 then
		return ambiance
	end
	local weight = math.max(0, Reviews.AMBIANCE_WEIGHT)
	if weight <= 0 then
		return math.clamp(ratingSum / count, 0, maxStars)
	end
	return math.clamp((ratingSum + ambiance * weight) / (count + weight), 0, maxStars)
end

-- Bonus de pourboires (entre 0 et Reviews.TIP_BONUS_MAX) selon la note moyenne.
-- Reviews.TIP_BASE_STARS étoiles ou moins : aucun bonus ; Reviews.MAX_STARS étoiles : bonus maximal.
function Reviews.getReputationBonus(ratingSum: number, ratingCount: number): number
	if ratingCount <= 0 then
		return 0
	end
	local span = Reviews.MAX_STARS - Reviews.TIP_BASE_STARS
	if span <= 0 then
		return 0
	end
	local average = Reviews.getAverageRating(ratingSum, ratingCount)
	local ratio = math.clamp((average - Reviews.TIP_BASE_STARS) / span, 0, 1)
	return ratio * Reviews.TIP_BONUS_MAX
end

-- Multiplicateur de pourboires dû à la réputation (1 = aucun bonus, 1,25 = +25 %).
function Reviews.getReputationMultiplier(ratingSum: number, ratingCount: number): number
	return 1 + Reviews.getReputationBonus(ratingSum, ratingCount)
end

-- Multiplicateur de chance VIP selon la note globale (1 en dessous de 4,0 étoiles,
-- jusqu'à 1,6 à partir de 4,5 étoiles). Une bonne note attire donc plus de clients VIP.
function Reviews.getRatingVipFactor(combinedRating: number): number
	local span = Reviews.VIP_RATING_MAX - Reviews.VIP_RATING_MIN
	if span <= 0 then
		return 1 + Reviews.VIP_RATING_MAX_BONUS
	end
	local ratio = math.clamp((combinedRating - Reviews.VIP_RATING_MIN) / span, 0, 1)
	return 1 + ratio * Reviews.VIP_RATING_MAX_BONUS
end

-- Étoiles lisibles : 4 -> "★★★★☆".
function Reviews.formatStars(stars: number): string
	local clamped = math.clamp(math.floor(stars), 0, Reviews.MAX_STARS)
	return string.rep("★", clamped) .. string.rep("☆", Reviews.MAX_STARS - clamped)
end

-- Raccourcit un pseudo trop long sans couper un caractère UTF-8.
function Reviews.shortenName(name: string, maxLength: number?): string
	local limit = math.max(2, math.floor(maxLength or Reviews.LEADERBOARD_MAX_NAME_LENGTH))
	local length = utf8.len(name)
	if length == nil then
		if #name <= limit then
			return name
		end
		return string.sub(name, 1, limit - 1) .. "…"
	end
	if length <= limit then
		return name
	end
	local cut = utf8.offset(name, limit)
	if not cut then
		return name
	end
	return string.sub(name, 1, cut - 1) .. "…"
end

return Reviews

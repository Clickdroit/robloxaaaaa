--!strict
--[[
	Config.Ui
	Affichage partagé serveur + client : montants et durées en texte français.
	Les identifiants des sons de l'interface sont dans AudioController.luau (client).
]]

local Ui = {}

-- Formate un temps en dixièmes de seconde (20 -> "2 s", 18 -> "1,8 s", 6 -> "0,6 s").
function Ui.formatInterval(tenths: number): string
	local whole = math.floor(tenths / 10)
	local remainder = tenths % 10
	if remainder == 0 then
		return string.format("%d s", whole)
	end
	return string.format("%d,%d s", whole, remainder)
end

-- Formate un montant entier avec un espace tous les 3 chiffres (ex: 1250 -> "1 250").
function Ui.formatMoney(amount: number): string
	local rounded = math.floor(math.abs(amount) + 0.5)
	local str = tostring(rounded)
	local formatted = str:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
	if amount < 0 then
		return "-" .. formatted
	end
	return formatted
end

return Ui

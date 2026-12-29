--!strict
--[[
	HologramRules (module partagé, pur Luau : aucune API Roblox)
	Règles de la prévisualisation holographique des emplacements de construction :
	- sélection de l'emplacement le plus proche dans la zone de détection (un seul à la fois) ;
	- détection du joueur debout sur un emplacement (demande de déblocage) : rayon de
	  marche horizontal et, si fourni, prédicat de hauteur partagé avec le serveur ;
	- texte de prix sans symbole monétaire (« GRATUIT » si le prix est nul, sinon le montant
	  avec un espace tous les trois chiffres, ex. « 1 500 »).

	Utilisé par le contrôleur client (affichage uniquement) et par le serveur (textes des
	panneaux et notifications) : les tests Lune vérifient qu'un seul hologramme est retenu,
	qu'il s'actualise quand le joueur se déplace et qu'aucun symbole monétaire n'apparaît.
]]

export type Pad = {
	id: string,
	x: number, -- position monde du centre de l'emplacement
	z: number,
	floorY: number?, -- hauteur monde du sol sous l'emplacement (contrôle de hauteur du client)
	radius: number,
	price: number?, -- prix serveur (0 ou nil = gratuit)
	name: string?,
	info: string?,
	plotCenter: any?, -- centre de la parcelle (attribut serveur, utilisé pour poser l'aperçu)
}

export type Evaluation = {
	visible: Pad?, -- emplacement le plus proche dans la zone de détection (un seul)
	unlocking: Pad?, -- emplacement sur lequel le joueur se tient (déblocage à demander)
}

-- Prédicat de hauteur fourni par l'appelant (Config.ConstructionSlots.isWithinVerticalTolerance) :
-- (hauteur du HumanoidRootPart, hauteur du sol sous l'emplacement) -> debout à la bonne hauteur.
export type HeightCheck = (rootY: number, floorY: number) -> boolean

local HologramRules = {}

-- Distance horizontale entre deux points (x, z).
local function horizontalDistance(ax: number, az: number, bx: number, bz: number): number
	local dx = ax - bx
	local dz = az - bz
	return math.sqrt(dx * dx + dz * dz)
end

-- Texte de prix affiché dans l'interface : « GRATUIT » pour un prix nul ou absent, sinon le
-- montant arrondi avec un espace tous les trois chiffres. Aucun symbole monétaire.
function HologramRules.formatPrice(price: number?): string
	if price == nil or price <= 0 then
		return "GRATUIT"
	end
	local rounded = math.floor(math.abs(price) + 0.5)
	local str = tostring(rounded)
	local formatted = str:reverse():gsub("(%d%d%d)", "%1 "):reverse():gsub("^ ", "")
	return formatted
end

-- Emplacement le plus proche du joueur dans la zone de détection, ou nil si aucun.
-- Les distances sont horizontales : l'aperçu reste visible depuis la dalle comme depuis la
-- terre. Le contrôle de hauteur ne s'applique qu'au déblocage effectif, via le prédicat
-- HeightCheck fourni à isOnPad/evaluate.
function HologramRules.findNearest(x: number, z: number, pads: { Pad }, detectRange: number): Pad?
	local best: Pad? = nil
	local bestDistance = detectRange
	for _, pad in pads do
		local distance = horizontalDistance(x, z, pad.x, pad.z)
		if distance <= bestDistance then
			bestDistance = distance
			best = pad
		end
	end
	return best
end

-- Vrai si le joueur est sur l'emplacement : dans le rayon de marche horizontal et, si la
-- hauteur du root (rootY), le prédicat de hauteur et la hauteur du sol (pad.floorY) sont
-- fournis, à la bonne hauteur (debout sur le sol, pas sur le toit). Sans ces arguments,
-- seul le critère horizontal est contrôlé.
function HologramRules.isOnPad(x: number, z: number, pad: Pad, rootY: number?, isAtHeight: HeightCheck?): boolean
	if horizontalDistance(x, z, pad.x, pad.z) > pad.radius then
		return false
	end
	if rootY ~= nil and isAtHeight ~= nil and pad.floorY ~= nil then
		return isAtHeight(rootY, pad.floorY)
	end
	return true
end

-- Évalue l'état d'affichage : un seul hologramme visible (l'emplacement le plus proche dans
-- la zone de détection) et l'emplacement à débloquer si le joueur marche dessus (et, si
-- fournis, est à la bonne hauteur).
function HologramRules.evaluate(
	x: number,
	z: number,
	pads: { Pad },
	detectRange: number,
	rootY: number?,
	isAtHeight: HeightCheck?
): Evaluation
	local visible = HologramRules.findNearest(x, z, pads, detectRange)
	local unlocking: Pad? = nil
	if visible ~= nil and HologramRules.isOnPad(x, z, visible, rootY, isAtHeight) then
		unlocking = visible
	end
	return { visible = visible, unlocking = unlocking }
end

return HologramRules

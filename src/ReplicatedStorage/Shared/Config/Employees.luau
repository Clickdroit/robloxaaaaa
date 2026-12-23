--!strict
--[[
	Config.Employees
	Employés PNJ (Chef et Serveur) et améliorations du restaurant, partagés serveur + client :
	le client affiche les coûts et les délais, le serveur recalcule tout avant d'accepter.
]]

local Employees = {}

export type EmployeeKind = "chef" | "serveur"

-- Type d'employé recrutable (Chef ou Serveur).
export type EmployeeDef = {
	id: EmployeeKind,
	name: string,
	description: string,
	maxLevel: number,
	hireCost: number, -- coût de recrutement (niveau 1)
	costGrowth: number, -- multiplicateur du coût du niveau suivant
	baseCooldown: number, -- délai entre deux actions au niveau 1 (secondes)
	cooldownStep: number, -- réduction du délai par niveau (secondes)
	minCooldown: number, -- délai minimal, même au niveau maximal
	baseSpeed: number, -- vitesse de déplacement au niveau 1 (studs par seconde)
	speedStep: number, -- gain de vitesse par niveau
}

export type UpgradeId = "ovenSpeed" | "terrace" | "tips"

-- Amélioration du restaurant (en plus des trois améliorations historiques).
export type UpgradeDef = {
	id: UpgradeId,
	name: string,
	description: string,
	maxLevel: number,
	baseCost: number, -- prix du premier achat (niveau 1 -> 2)
	costGrowth: number, -- multiplicateur du prix par niveau
}

------------------------------------------------------------------------------
-- Employés PNJ (Chef et Serveur)
------------------------------------------------------------------------------

-- Les deux employés recrutables sur une parcelle. Le niveau 0 veut dire « pas encore recruté ».
-- - Chef : cuit tout seul les commandes en attente au four.
-- - Serveur : prend une pizza prête et la porte au client correspondant.
Employees.Employees = {
	chef = {
		id = "chef",
		name = "Chef",
		description = "Cuit tout seul les commandes en attente au four.",
		maxLevel = 5,
		hireCost = 120, -- recrutement rapide : le premier employé arrive dès les premières minutes
		costGrowth = 1.9,
		baseCooldown = 5, -- secondes entre deux cuissons lancées au niveau 1
		cooldownStep = 0.6,
		minCooldown = 2.5,
		baseSpeed = 8,
		speedStep = 0.5,
	},
	serveur = {
		id = "serveur",
		name = "Serveur",
		description = "Porte les pizzas prêtes jusqu'aux clients qui les attendent.",
		maxLevel = 5,
		hireCost = 320,
		costGrowth = 2.0,
		baseCooldown = 2.5, -- secondes de pause entre deux livraisons au niveau 1
		cooldownStep = 0.4,
		minCooldown = 1,
		baseSpeed = 9, -- studs par seconde au niveau 1
		speedStep = 1.5,
	},
} :: { [EmployeeKind]: EmployeeDef }

-- Renvoie la définition d'un employé, ou nil si l'identifiant est inconnu.
function Employees.getEmployee(kind: string): EmployeeDef?
	if kind == "chef" then
		return Employees.Employees.chef
	elseif kind == "serveur" then
		return Employees.Employees.serveur
	end
	return nil
end

-- Prix pour recruter (currentLevel = 0) ou pour passer au niveau suivant.
-- Renvoie math.huge si l'employé est inconnu ou déjà au niveau maximal.
function Employees.getEmployeeUpgradeCost(kind: string, currentLevel: number): number
	local def = Employees.getEmployee(kind)
	if not def or currentLevel < 0 or currentLevel >= def.maxLevel then
		return math.huge
	end
	return math.floor(def.hireCost * def.costGrowth ^ currentLevel + 0.5)
end

-- Délai entre deux actions d'un employé (secondes) pour un niveau donné.
function Employees.getEmployeeCooldown(kind: string, level: number): number
	local def = Employees.getEmployee(kind)
	if not def or level < 1 then
		return math.huge
	end
	return math.max(def.minCooldown, def.baseCooldown - def.cooldownStep * (level - 1))
end

-- Vitesse de déplacement d'un employé (studs par seconde) pour un niveau donné.
function Employees.getEmployeeSpeed(kind: string, level: number): number
	local def = Employees.getEmployee(kind)
	if not def or level < 1 then
		return 0
	end
	return def.baseSpeed + def.speedStep * (level - 1)
end

------------------------------------------------------------------------------
-- Améliorations du restaurant (en plus de four, comptoir, présentoir)
------------------------------------------------------------------------------

Employees.Upgrades = {
	ovenSpeed = {
		id = "ovenSpeed",
		name = "Four rapide",
		description = "Réduit le temps de cuisson de toutes les commandes.",
		maxLevel = 5,
		baseCost = 300,
		costGrowth = 3.0,
	},
	terrace = {
		id = "terrace",
		name = "Terrasse",
		description = "Ajoute une table et une place de plus pour les clients.",
		maxLevel = 3, -- niveau 1 = 2 tables, niveau 2 = 3 tables, niveau 3 = 4 tables
		baseCost = 450,
		costGrowth = 3.6,
	},
	tips = {
		id = "tips",
		name = "Pourboires",
		description = "Augmente le pourboire de chaque client.",
		maxLevel = 5,
		baseCost = 400,
		costGrowth = 2.8,
	},
} :: { ovenSpeed: UpgradeDef, terrace: UpgradeDef, tips: UpgradeDef }

Employees.UPGRADE_IDS = { "ovenSpeed", "terrace", "tips" } :: { string }

-- Réduction du temps de cuisson par niveau de « Four rapide » (8 % par niveau au-dessus de 1).
Employees.OVEN_SPEED_STEP = 0.08

-- Gain de multiplicateur de pourboire par niveau de « Pourboires » (+25 % par niveau au-dessus de 1).
Employees.TIP_MULTIPLIER_STEP = 0.25

-- Nombre de tables de terrasse au niveau 1 (le niveau maximal en ajoute une par niveau).
Employees.BASE_TERRACE_TABLES = 2

-- Renvoie la définition d'une amélioration du restaurant, ou nil si inconnue.
function Employees.getUpgrade(id: string): UpgradeDef?
	if id == "ovenSpeed" then
		return Employees.Upgrades.ovenSpeed
	elseif id == "terrace" then
		return Employees.Upgrades.terrace
	elseif id == "tips" then
		return Employees.Upgrades.tips
	end
	return nil
end

-- Prix pour passer au niveau suivant d'une amélioration du restaurant.
-- Renvoie math.huge si l'amélioration est inconnue ou déjà au niveau maximal.
function Employees.getUpgradeCost(id: string, currentLevel: number): number
	local def = Employees.getUpgrade(id)
	if not def or currentLevel < 1 or currentLevel >= def.maxLevel then
		return math.huge
	end
	return math.floor(def.baseCost * def.costGrowth ^ (currentLevel - 1) + 0.5)
end

-- Multiplicateur de temps de cuisson du « Four rapide » (niveau 1 = 1, niveau 5 = 0,68).
function Employees.getOvenSpeedFactor(level: number): number
	local def = Employees.Upgrades.ovenSpeed
	local clamped = math.clamp(level, 1, def.maxLevel)
	return 1 - Employees.OVEN_SPEED_STEP * (clamped - 1)
end

-- Multiplicateur de pourboire de l'amélioration « Pourboires » (niveau 1 = 1, niveau 5 = 2).
function Employees.getTipMultiplier(level: number): number
	local def = Employees.Upgrades.tips
	local clamped = math.clamp(level, 1, def.maxLevel)
	return 1 + Employees.TIP_MULTIPLIER_STEP * (clamped - 1)
end

-- Nombre de tables de la terrasse pour un niveau donné (2 au niveau 1, 4 au niveau 3).
function Employees.getTerraceTables(level: number): number
	local def = Employees.Upgrades.terrace
	local clamped = math.clamp(level, 1, def.maxLevel)
	return Employees.BASE_TERRACE_TABLES + (clamped - 1)
end

return Employees

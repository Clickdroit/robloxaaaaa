--!strict
--[[
	ServerConfig.Monetization
	Gamepasses, Developer Products et Rush Hour acheté en boutique.
	Réservé au serveur : seuls les identifiants et les multiplicateurs sont utilisés côté serveur.
]]

local Monetization = {}

export type GamepassConfig = {
	id: number,
	label: string,
	cashMultiplier: number?,
	cookTimeMultiplier: number?,
}

export type DeveloperProductKind = "cash" | "rushHour"

export type DeveloperProductConfig = {
	id: number,
	label: string,
	kind: DeveloperProductKind,
	amount: number?,
}

Monetization.PLACEHOLDER_ID = 0

Monetization.GAMEPASSES = {
	CASH_X2 = { id = Monetization.PLACEHOLDER_ID, label = "Argent x2", cashMultiplier = 2 },
	FAST_COOKING = { id = Monetization.PLACEHOLDER_ID, label = "Cuisson rapide", cookTimeMultiplier = 0.75 },
	VIP = { id = Monetization.PLACEHOLDER_ID, label = "VIP", cashMultiplier = 1.5 },
} :: { [string]: GamepassConfig }

Monetization.DEVELOPER_PRODUCTS = {
	CASH_PACK_SMALL = { id = Monetization.PLACEHOLDER_ID, label = "Petit sac d'argent", kind = "cash", amount = 1000 },
	CASH_PACK_MEDIUM = { id = Monetization.PLACEHOLDER_ID, label = "Sac d'argent moyen", kind = "cash", amount = 10000 },
	CASH_PACK_LARGE = { id = Monetization.PLACEHOLDER_ID, label = "Coffre d'argent", kind = "cash", amount = 100000 },
	RUSH_HOUR = { id = Monetization.PLACEHOLDER_ID, label = "Rush Hour", kind = "rushHour" },
} :: { [string]: DeveloperProductConfig }

Monetization.RUSH_HOUR = {
	DURATION_SECONDS = 120,
	COOK_TIME_MULTIPLIER = 0.5,
	CASH_MULTIPLIER = 2,
}

return Monetization

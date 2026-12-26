--!strict
--[[
	PrestigeService (module serveur)
	Prestige / Rebirth : « Ouvrir une nouvelle franchise » et perks permanents.
	- RequestPrestige : validations complètes côté serveur (ReBirths max, prérequis, argent,
	  distance, cooldown), remise à zéro de la pizzeria, reconstruction de la parcelle et
	  sauvegarde immédiate ; en cas d'échec de la reconstruction, l'état d'avant est restauré.
	- RequestPrestigePerk : achat d'un perk avec les Jetons Étoile (prix et niveau recalculés).

	Les deux handlers passent par NetworkRouter : validation stricte des arguments, anti-spam et
	verrou « economy » partagé avec EconomyService. Pendant toute la durée du Prestige (y compris
	l'attente du DataStore), aucun autre achat du joueur n'est exécuté.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

-- Tous les require() sont regroupés ici, avant les RemoteEvents.
local Config = require(Shared:WaitForChild("Config"))
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local EmployeeService = require(script.Parent:WaitForChild("EmployeeService"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local NetworkRouter = require(script.Parent:WaitForChild("NetworkRouter"))
local SaveService = require(script.Parent:WaitForChild("SaveService"))
local EconomyService = require(script.Parent:WaitForChild("EconomyService"))
local PlotService = require(script.Parent:WaitForChild("PlotService"))
local OvenService = require(script.Parent:WaitForChild("OvenService"))
local AmbianceService = require(script.Parent:WaitForChild("AmbianceService"))

-- Prestige / Rebirth : demande d'ouverture d'une nouvelle franchise et achat d'un perk.
local RequestPrestige = Remotes:WaitForChild("RequestPrestige") :: RemoteEvent
local RequestPrestigePerk = Remotes:WaitForChild("RequestPrestigePerk") :: RemoteEvent
-- État complet du prestige et célébration (serveur -> client).
local PrestigeUpdate = Remotes:WaitForChild("PrestigeUpdate") :: RemoteEvent
local PrestigeCelebration = Remotes:WaitForChild("PrestigeCelebration") :: RemoteEvent

local PrestigeService = {}

-- Anti-spam minimal du remote RequestPrestige (le cooldown métier de ServerConfig.PRESTIGE_COOLDOWN_SECONDS
-- reste vérifié dans performPrestige pour pouvoir répondre « Patiente un instant »).
local PRESTIGE_ANTI_SPAM_COOLDOWN = 0.25

-- Prérequis de prestige, dans l'ordre d'affichage du panneau client.
local PRESTIGE_REQUIREMENT_LIST: { { id: string, label: string, target: number } } = {
	{ id = "oven", label = "Four", target = Config.Prestige.REQUIREMENTS.oven },
	{ id = "counter", label = "Comptoir", target = Config.Prestige.REQUIREMENTS.counter },
	{ id = "display", label = "Présentoir", target = Config.Prestige.REQUIREMENTS.display },
	{ id = "ovenSpeed", label = "Vitesse de cuisson", target = Config.Prestige.REQUIREMENTS.ovenSpeed },
	{ id = "terrace", label = "Terrasse", target = Config.Prestige.REQUIREMENTS.terrace },
	{ id = "tips", label = "Pourboires", target = Config.Prestige.REQUIREMENTS.tips },
}

-- Anti-spam et verrou des demandes de Prestige.
local lastPrestigeRequest: { [Player]: number } = {}
local prestigeBusy: { [Player]: boolean } = {}
local started = false

-- Toutes les améliorations clés sont-elles au niveau requis ?
local function upgradesReadyForPrestige(player: Player): boolean
	local upgrades = GameState.getUpgrades(player)
	for _, req in PRESTIGE_REQUIREMENT_LIST do
		if GameState.getUpgradeLevel(upgrades, req.id) < req.target then
			return false
		end
	end
	return true
end

-- Envoie au client l'état essentiel du prestige. Le client recalcule l'affichage des
-- prérequis à partir de ses attributs (toujours à jour) ; le serveur reste seul juge.
function PrestigeService.sendPrestigeState(player: Player)
	local money = GameState.moneyByPlayer[player]
	if not money then
		return
	end
	local prestige = GameState.getPrestige(player)
	local rebirths = prestige.rebirths
	local maxed = rebirths >= Config.Prestige.MAX_REBIRTHS
	local cost = Config.getPrestigeCost(rebirths)
	PrestigeUpdate:FireClient(player, {
		ok = true,
		rebirths = rebirths,
		stars = prestige.stars,
		maxRebirths = Config.Prestige.MAX_REBIRTHS,
		cost = cost,
		canPrestige = not maxed and upgradesReadyForPrestige(player) and money.Value >= cost,
		maxed = maxed,
	})
end

-- Refuse une demande de prestige et prévient le client (le panneau se débloque).
local function refusePrestige(player: Player, reason: string): boolean
	PrestigeUpdate:FireClient(player, { ok = false, reason = reason })
	return false
end

-- Ouvre une nouvelle franchise : validation complète côté serveur, remise à zéro de la
-- pizzeria, conservation du prestige, reconstruction par PlotBuilder et sauvegarde immédiate.
-- En cas d'échec de la reconstruction, l'état d'avant est restauré (aucun Rebirth perdu).
local function performPrestige(player: Player, data: GameState.PlotData): boolean
	if prestigeBusy[player] then
		return false
	end
	local money = GameState.moneyByPlayer[player]
	if not money then
		return false
	end
	-- Le Prestige de l'ancien jeu est réservé aux parcelles legacy : un chantier en cours n'a
	-- pas encore de restaurant (le nouveau système de Prestige viendra dans une étape ultérieure).
	if data.plotKind ~= "legacy" then
		return refusePrestige(player, "Termine d'abord le chantier de ta pizzeria.")
	end
	local prestige = GameState.getPrestige(player)
	local rebirths = prestige.rebirths
	if rebirths >= Config.Prestige.MAX_REBIRTHS then
		return refusePrestige(player, "Prestige maximum atteint : ta franchise est au sommet !")
	end
	if not upgradesReadyForPrestige(player) then
		return refusePrestige(player, "Toutes les améliorations clés doivent être au niveau maximum.")
	end
	local cost = Config.getPrestigeCost(rebirths)
	if money.Value < cost then
		return refusePrestige(
			player,
			string.format(
				"Il manque %s € pour ouvrir une nouvelle franchise.",
				Config.formatMoney(cost - money.Value)
			)
		)
	end
	if not GameState.isPlayerNear(player, data.center, ServerConfig.PRESTIGE_REQUEST_DISTANCE) then
		return refusePrestige(player, "Reste près de ta pizzeria pour ouvrir une nouvelle franchise.")
	end
	-- La parcelle doit toujours appartenir au joueur (aucun reset pendant une attente).
	if GameState.plotsByPlayer[player] ~= data then
		return refusePrestige(player, "Attends d'avoir ta pizzeria pour ouvrir une franchise.")
	end
	local now = os.clock()
	local last = lastPrestigeRequest[player]
	if last and now - last < ServerConfig.PRESTIGE_COOLDOWN_SECONDS then
		return refusePrestige(player, "Patiente un instant avant de réessayer.")
	end
	prestigeBusy[player] = true
	lastPrestigeRequest[player] = now

	-- 0. On garde l'état d'avant pour pouvoir tout remettre en place si la reconstruction échoue.
	local oldMoney = money.Value
	local oldUpgrades = GameState.getUpgrades(player)
	local oldEmployees = GameState.getEmployees(player)
	local oldRecipes = GameState.getRecipes(player)
	local oldStars = prestige.stars
	local starsEarned = Config.getPrestigeStarsReward(rebirths)

	-- 1. Récompenses permanentes : Rebirth +1 et Jetons Étoile.
	prestige.rebirths = rebirths + 1
	prestige.stars = math.min(ServerConfig.PRESTIGE_MAX_STARS, oldStars + starsEarned)

	-- 2. Réinitialisation de la pizzeria actuelle : cash, améliorations, recettes, employés.
	money.Value = math.min(Config.MAX_MONEY, Config.getPrestigeStartCash(prestige.perks))
	GameState.upgradesByPlayer[player] = { oven = 1, counter = 1, display = 1, ovenSpeed = 1, terrace = 1, tips = 1 }
	GameState.employeesByPlayer[player] = { chef = 0, serveur = 0 }
	GameState.recipesByPlayer[player] = GameState.makeDefaultRecipes()

	-- 3. On retire les pizzas tenues en main, on détruit l'ancienne parcelle et on reconstruit tout
	--    (destroyPlotRuntime déconnecte toutes les connexions de l'ancienne parcelle via Lifecycle).
	local slot = data.slot
	local ok, err = pcall(function()
		OvenService.removeAllPizzaTools(player)
		GameState.plotsByPlayer[player] = nil
		PlotService.destroyPlotRuntime(data)
		PlotService.givePlot(player, slot)
	end)

	if not ok then
		warn(string.format("Erreur pendant le prestige de %s : %s", player.Name, tostring(err)))
		-- Retour à l'état d'avant : aucun Rebirth, Jeton ou achat n'est perdu.
		prestige.rebirths = rebirths
		prestige.stars = oldStars
		money.Value = oldMoney
		GameState.upgradesByPlayer[player] = oldUpgrades
		GameState.employeesByPlayer[player] = oldEmployees
		GameState.recipesByPlayer[player] = oldRecipes
		if GameState.plotsByPlayer[player] == nil then
			local retryOk = pcall(PlotService.givePlot, player, slot)
			if not retryOk then
				GameState.usedSlots[slot] = nil
			end
		end
		prestigeBusy[player] = nil
		PrestigeService.sendPrestigeState(player)
		return refusePrestige(
			player,
			"L'ouverture de la franchise a échoué. Ta pizzeria est conservée, réessaie dans un instant."
		)
	end

	prestigeBusy[player] = nil
	local newData = GameState.plotsByPlayer[player]

	-- 4. Célébration côté client + état du panneau Prestige.
	PrestigeService.sendPrestigeState(player)
	PrestigeCelebration:FireClient(player, {
		rebirths = prestige.rebirths,
		stars = prestige.stars,
		starsEarned = starsEarned,
		multiplier = Config.getPrestigeRevenueMultiplier(prestige.rebirths),
		startCash = money.Value,
		plotCenter = if newData then newData.center else data.center,
	})

	-- 5. Sauvegarde immédiate dans le DataStore (le verrou « economy » protège cet appel qui cède le pas).
	if GameState.saveEnabledByPlayer[player] == true then
		if not SaveService.savePlayerNow(player) then
			warn(string.format("Prestige de %s non sauvegardé tout de suite", player.Name))
		end
	end
	return true
end

-- Achète un perk permanent avec les Jetons Étoile (validation serveur complète).
local function buyPrestigePerk(player: Player, perkId: string): boolean
	local prestige = GameState.getPrestige(player)
	local def = Config.getPrestigePerk(perkId)
	if not def then
		return false
	end
	local level = Config.getPrestigePerkLevel(prestige.perks, perkId)
	if level >= def.maxLevel then
		return false
	end
	local cost = Config.getPrestigePerkCost(perkId, level)
	if cost == math.huge or prestige.stars < cost then
		return false
	end
	prestige.stars -= cost
	prestige.perks[perkId] = level + 1

	-- Effets immédiats : vitesse des employés, skin d'enseigne, ambiance (déco).
	local data = GameState.plotsByPlayer[player]
	if data then
		EmployeeService.setSpeedMultiplier(
			data.employeeSession,
			Config.getPrestigeEmployeeSpeedMultiplier(prestige.perks)
		)
	end
	EconomyService.refreshPlayer(player)
	if data then
		AmbianceService.applyAmbiance(data, true)
	end
	PrestigeService.sendPrestigeState(player)
	if GameState.saveEnabledByPlayer[player] == true then
		SaveService.savePlayerNow(player)
	end
	return true
end

-- RequestPrestige : aucune donnée client n'est acceptée (le serveur lit tout dans son état).
local function handlePrestigeRequest(player: Player)
	if prestigeBusy[player] then
		return
	end
	local data = GameState.plotsByPlayer[player]
	if not data then
		refusePrestige(player, "Attends d'avoir ta pizzeria pour ouvrir une franchise.")
		return
	end
	performPrestige(player, data)
end

-- RequestPrestigePerk : l'identifiant du perk a déjà été validé par NetworkRouter.
local function handlePrestigePerkRequest(player: Player, perkId: string)
	if not GameState.moneyByPlayer[player] then
		return
	end
	local bought = false
	local ok, err = pcall(function()
		bought = buyPrestigePerk(player, perkId)
	end)
	if not ok then
		warn(string.format("Achat de perk impossible pour %s : %s", player.Name, tostring(err)))
	end
	if not ok or not bought then
		PrestigeUpdate:FireClient(player, {
			ok = false,
			reason = "Achat de perk impossible : vérifie tes Jetons Étoile et le niveau du perk.",
		})
	end
end

-- Libère l'état anti-spam / verrou d'un joueur qui part (appelé par PlayerService).
function PrestigeService.releasePlayer(player: Player)
	lastPrestigeRequest[player] = nil
	prestigeBusy[player] = nil
end

-- Enregistre RequestPrestige et RequestPrestigePerk via NetworkRouter (une seule fois).
function PrestigeService.init()
	if started then
		return
	end
	started = true

	NetworkRouter.register({
		name = "RequestPrestige",
		remote = RequestPrestige,
		cooldown = PRESTIGE_ANTI_SPAM_COOLDOWN,
		lock = "economy",
		validate = NetworkRouter.expectNoArgs,
		handler = handlePrestigeRequest,
	})

	NetworkRouter.register({
		name = "RequestPrestigePerk",
		remote = RequestPrestigePerk,
		cooldown = Config.Prestige.PERK_COOLDOWN_SECONDS,
		lock = "economy",
		validate = function(_player: Player, args: NetworkRouter.Args): { any }?
			local perkId = NetworkRouter.singleStringArg(args)
			if perkId == nil or Config.getPrestigePerk(perkId) == nil then
				return nil
			end
			return { perkId }
		end,
		handler = function(player: Player, perkId: any)
			handlePrestigePerkRequest(player, perkId :: string)
		end,
	})
end

return PrestigeService

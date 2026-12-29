--!strict
--[[
	ConstructionService (module serveur)
	Déblocage des emplacements de construction d'une parcelle « startup » (refonte
	holographique) : le joueur marche sur un emplacement, le client demande son déblocage
	(RequestSlotUnlock) et le serveur valide tout. Le client n'envoie qu'un identifiant
	d'emplacement : ni prix, ni argent, ni état.

	Chaque demande est validée côté serveur, dans cet ordre :
	- gardes : propriétaire de la parcelle, parcelle « startup », joueur non legacy, distance
	  serveur (rayon + tolérance horizontale et hauteur compatible avec le sol, calculée par
	  ConstructionSlotService) et anti-spam ;
	- règles pures ConstructionSlotRules : construction du catalogue, achat unique (jamais
	  deux fois), prérequis remplis, Prestige minimal, prix lu dans le catalogue serveur et
	  solde suffisant (un déblocage gratuit ne débite rien) ;
	- construction réelle (ConstructionBuilder) d'abord : en cas d'échec, ni argent ni
	  possession ne changent.

	L'état (construction, zone, argent) est modifié dans un même bloc synchrone, sans céder le
	pas : impossible de débiter deux fois ou de débloquer deux fois le même emplacement.
	HUD, emplacements et restaurant sont rafraîchis, le joueur est prévenu (sans symbole
	monétaire) et l'achat est sauvegardé immédiatement. À la reconnexion, les éléments
	possédés absents de la parcelle sont reconstruits sans jamais recréer un élément déjà
	présent (ensureOwned).

	Construction progressive : le modèle final d'un emplacement débloqué est construit, préparé
	pièces masquées (ConstructionAnimator.prepare) puis posé sur la parcelle. La possession, la
	sauvegarde immédiate et l'ouverture du service sont validées avant le démarrage de
	l'animation ; ConstructionAnimator révèle ensuite les pièces étape par étape (fondu court,
	purement visuel et non bloquant). Une animation interrompue ou en échec ne retire jamais un
	emplacement débloqué ; la reconstruction après reconnexion pose directement l'état final.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

local Config = require(Shared:WaitForChild("Config"))
local HologramRules = require(Shared:WaitForChild("HologramRules"))
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local EconomyService = require(script.Parent:WaitForChild("EconomyService"))
local SaveService = require(script.Parent:WaitForChild("SaveService"))
local ConstructionBuilder = require(script.Parent:WaitForChild("ConstructionBuilder"))
local ConstructionSlotRules = require(script.Parent:WaitForChild("ConstructionSlotRules"))
local ConstructionAnimator = require(script.Parent:WaitForChild("ConstructionAnimator"))

-- Bannière/son éphémères (payload < 450 octets) : l'état réel (argent, construction, zone)
-- vient du serveur.
local RetentionNotice = Remotes:WaitForChild("RetentionNotice") :: UnreliableRemoteEvent

local ConstructionService = {}

-- Rappel fourni par TycoonServer pour éviter les dépendances circulaires : rafraîchit les
-- emplacements restants (SlotPads) et l'ouverture du restaurant après un déblocage.
export type Hooks = {
	onUnlocked: (data: GameState.PlotData, id: string) -> (),
}

local hooks: Hooks = {
	onUnlocked = function(_data: GameState.PlotData, _id: string) end,
}
local started = false

-- Enregistre le rappel du bootstrap (appelé une fois par TycoonServer).
function ConstructionService.init(newHooks: Hooks)
	if started then
		return
	end
	started = true
	hooks = newHooks
end

local function notifyPurchase(player: Player, def: ConstructionSlotRules.ConstructionDef, price: number)
	local message = if price > 0
		then string.format("−%s", HologramRules.formatPrice(price))
		else "Installation gratuite"
	RetentionNotice:FireClient(player, "build", def.name, message)
end

-- Prévient le joueur qu'un déblocage est refusé (jamais de débit dans ce cas).
local function notifyRefusal(player: Player, id: string, reason: string)
	local def = Config.Constructions.ById[id]
	local name = if def then def.name else "Construction"
	if reason == "money" and def then
		local money = GameState.moneyByPlayer[player]
		local missing = math.max(0, def.price - (if money then money.Value else 0))
		RetentionNotice:FireClient(
			player,
			"build",
			name .. " : fonds insuffisants",
			string.format("Il manque %s", HologramRules.formatPrice(missing))
		)
	elseif reason == "prerequisites" and def then
		local missing: { string } = {}
		local owned = GameState.getConstructions(player)
		for _, prerequisite in def.prerequisites do
			if owned[prerequisite] ~= true then
				local prerequisiteDef = Config.Constructions.ById[prerequisite]
				table.insert(missing, if prerequisiteDef then prerequisiteDef.name else prerequisite)
			end
		end
		RetentionNotice:FireClient(player, "build", name .. " : prérequis manquants", table.concat(missing, ", "))
	elseif reason == "prestige" and def then
		RetentionNotice:FireClient(
			player,
			"build",
			name .. " : Prestige requis",
			string.format("Prestige %d minimum", def.minPrestige)
		)
	end
end

-- Sauvegarde immédiate d'un déblocage (jamais pour un joueur non sauvegardable).
local function saveNow(player: Player, context: string)
	if GameState.saveEnabledByPlayer[player] ~= true then
		return
	end
	if not SaveService.savePlayerNow(player) then
		warn(string.format("%s de %s non sauvegardé tout de suite", context, player.Name))
	end
end

-- Construit le modèle final d'une construction sans le laisser sur la parcelle : le modèle
-- est détaché pour que l'appelant choisisse de le poser directement (reconstruction) ou de
-- préparer d'abord son animation progressive. Ne modifie ni l'argent ni la possession.
local function buildModel(data: GameState.PlotData, id: string): Model?
	local context: ConstructionBuilder.BuildContext = {
		plot = data.model,
		center = data.center,
		plotName = data.model.Name,
		ownerName = data.owner.DisplayName,
	}
	local ok, built, reason = pcall(ConstructionBuilder.build, id, context)
	if not ok then
		warn(string.format("Construction %s impossible pour %s : %s", id, data.owner.Name, tostring(built)))
		return nil
	end
	if built == nil or built.instance == nil then
		warn(string.format("Constructeur de %s indisponible pour %s : %s", id, data.owner.Name, tostring(reason)))
		return nil
	end
	-- Les constructeurs parentent le modèle à la parcelle : on le détache jusqu'à ce que
	-- l'appelant décide (animation préparée pièces masquées, ou pose directe).
	if built.instance.Parent ~= nil then
		built.instance.Parent = nil
	end
	return built.instance :: Model
end

-- Construit l'élément s'il est absent de la parcelle, directement dans son état final
-- (idempotent : un élément déjà présent n'est jamais recréé, donc aucun doublon après une
-- reconnexion ou un double appel). Utilisé à la reconnexion : aucune animation n'est rejouée.
-- Ne modifie ni l'argent ni la possession : l'appelant décide.
function ConstructionService.ensureBuilt(data: GameState.PlotData, id: string): boolean
	local name = Config.ConstructionSlots.MODEL_NAMES[id]
	if name == nil then
		warn(string.format("Construction %s sans nom de modèle", id))
		return false
	end
	if data.model:FindFirstChild(name) ~= nil then
		return true
	end
	local model = buildModel(data, id)
	if model == nil then
		return false
	end
	model.Parent = data.model
	return true
end

-- Reconstruit tous les éléments possédés mais absents de la parcelle (reconnexion, réparation),
-- dans l'ordre du catalogue, directement dans leur état final (aucune animation rejouée), sans
-- jamais recréer un élément déjà présent. Les constructions déjà possédées ne sont jamais
-- écrasées ni supprimées.
function ConstructionService.ensureOwned(data: GameState.PlotData)
	local owned = GameState.getConstructions(data.owner)
	local present: { [string]: boolean } = {}
	for _, def in Config.Constructions.LIST do
		local name = Config.ConstructionSlots.MODEL_NAMES[def.id]
		if name ~= nil and data.model:FindFirstChild(name) ~= nil then
			present[def.id] = true
		end
	end
	for _, id in ConstructionSlotRules.getMissingConstructions(Config.Constructions, owned, present) do
		ConstructionService.ensureBuilt(data, id)
	end
end

-- Libère les animations de construction d'une parcelle condamnée (départ du joueur,
-- Prestige) : les tâches en attente s'arrêtent sans toucher au modèle qui va être détruit.
-- La possession et la sauvegarde ne dépendent jamais de l'animation.
function ConstructionService.releasePlot(data: GameState.PlotData)
	ConstructionAnimator.cancelPlot(data, false)
end

-- Déblocage d'un emplacement de construction (demandé par le client après avoir marché sur
-- l'emplacement). L'identifiant est validé par ConstructionSlotService ; nearEnough est la
-- vérification de distance serveur (position du personnage par rapport à l'emplacement).
-- Renvoie true si l'emplacement est débloqué (ou déjà possédé), false sinon.
function ConstructionService.unlockSlot(
	data: GameState.PlotData,
	constructionId: string,
	who: Player,
	nearEnough: boolean
): boolean
	-- 1. Gardes d'interaction : propriétaire, parcelle startup, non legacy, distance, anti-spam.
	local now = os.clock()
	local startup = GameState.getStartup(who)
	local guardReason = ConstructionSlotRules.checkInteraction({
		ownerMatches = GameState.plotsByPlayer[who] == data,
		plotKind = data.plotKind,
		nearEnough = nearEnough,
		cooldownReady = now - data.lastConstructionAction >= ServerConfig.CONSTRUCTION_ACTION_COOLDOWN,
		legacy = startup.legacy == true,
	})
	if guardReason ~= nil then
		return false
	end

	-- 2. Règles pures : catalogue, achat unique, prérequis, Prestige, prix serveur, argent.
	local money = GameState.moneyByPlayer[who]
	if money == nil then
		return false
	end
	local owned = GameState.getConstructions(who)
	local prestige = GameState.getPrestige(who)
	local reason =
		ConstructionSlotRules.checkUnlock(Config.Constructions, constructionId, owned, money.Value, prestige.rebirths)
	if reason ~= nil then
		if reason ~= "owned" and reason ~= "unknown" then
			notifyRefusal(who, constructionId, reason)
		end
		return false
	end

	-- Le prix vient uniquement du catalogue serveur (jamais du client) ; 0 ne débite rien.
	local price = ConstructionSlotRules.getPrice(Config.Constructions, constructionId) or 0
	local def = Config.Constructions.ById[constructionId]
	local modelName = Config.ConstructionSlots.MODEL_NAMES[constructionId]
	if modelName == nil then
		warn(string.format("Construction %s sans nom de modèle", constructionId))
		return false
	end

	-- 3. Modèle final d'abord : en cas d'échec, ni argent ni possession ne changent.
	--    Un modèle déjà présent n'est jamais recréé (aucun doublon, aucune animation rejouée).
	local animate = false
	if data.model:FindFirstChild(modelName) == nil then
		local model = buildModel(data, constructionId)
		if model == nil then
			return false
		end
		-- Animation préparée avant de poser le modèle : les pièces des étapes futures sont déjà
		-- masquées quand la construction devient visible sur la parcelle (aucun flash).
		animate = ConstructionAnimator.prepare(data, constructionId, model)
		model.Parent = data.model
	end
	data.lastConstructionAction = now

	-- 4. Débit, possession et zone dans le même bloc synchrone (aucun doublon possible).
	--    La possession est enregistrée avant l'animation : un emplacement débloqué le reste
	--    même si l'animation est interrompue (déconnexion, erreur, rafraîchissement).
	if price > 0 then
		money.Value = math.max(0, money.Value - price)
	end
	owned[constructionId] = true
	if def ~= nil and def.unlocksZone ~= nil then
		local zones = GameState.getZones(who)
		zones[def.unlocksZone] = true
	end

	-- 5. Emplacements, restaurant, HUD et notification : étapes d'affichage protégées pour
	--    qu'une erreur d'affichage n'empêche ni la sauvegarde ni le démarrage de l'animation.
	local uiOk, uiErr = pcall(function()
		hooks.onUnlocked(data, constructionId)
		EconomyService.refreshPlayer(who)
		if def ~= nil then
			notifyPurchase(who, def, price)
		end
	end)
	if not uiOk then
		warn(
			string.format("Déblocage %s : affichage en échec pour %s : %s", constructionId, who.Name, tostring(uiErr))
		)
	end

	-- 6. Sauvegarde immédiate du déblocage (l'état sauvegardé est déjà l'état final), terminée
	--    avant le démarrage de l'animation. Une sauvegarde qui échoue est signalée sans
	--    empêcher l'animation.
	local saveOk, saveErr = pcall(saveNow, who, "Déblocage " .. constructionId)
	if not saveOk then
		warn(
			string.format(
				"Déblocage %s : sauvegarde immédiate en échec pour %s : %s",
				constructionId,
				who.Name,
				tostring(saveErr)
			)
		)
	end

	-- 7. Construction progressive (visuelle, non bloquante) : elle démarre après la sauvegarde
	--    immédiate, une fois le déblocage validé. Une animation interrompue ou en échec ne
	--    retire jamais l'emplacement débloqué.
	if animate then
		ConstructionAnimator.start(data, constructionId)
	end
	return true
end

return ConstructionService

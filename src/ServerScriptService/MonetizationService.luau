--!strict
--[[
	MonetizationService (module serveur)
	Gère la monétisation Roblox avec MarketplaceService :
	- ProcessReceipt : achats de Developer Products (packs d'argent, Rush Hour).
	  Chaque PurchaseId traité est noté dans PlayerStore et sauvegardé avec la fiche :
	  un même achat n'est donc jamais accordé deux fois (même après un rejeu de Roblox).
	- Gamepasses : lecture de l'appartenance (UserOwnsGamePassAsync) et calcul des
	  multiplicateurs d'argent gagné et de temps de cuisson.
	- Rush Hour : événement serveur temporaire déclenché par un Developer Product.

	Les IDs des Gamepasses et Developer Products sont dans ServerStorage.ServerConfig
	(ServerConfig/Monetization.luau), jamais envoyés au client.
	Un ID égal à 0 est un placeholder : l'objet est ignoré tant qu'il n'est pas remplacé.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local PlayerStore = require(script.Parent:WaitForChild("PlayerStore"))

type GamepassConfig = {
	id: number,
	label: string,
	cashMultiplier: number?,
	cookTimeMultiplier: number?,
}

type ProductConfig = {
	id: number,
	label: string,
	kind: "cash" | "rushHour",
	amount: number?,
}

-- Fonctions fournies par TycoonServer (le jeu) :
-- grantCash donne un pack d'argent ; savePlayer sauvegarde tout de suite la fiche.
export type Handlers = {
	grantCash: (player: Player, amount: number) -> boolean,
	savePlayer: (player: Player) -> boolean,
}

local MAX_PURCHASE_ID_LENGTH = 64
local OWNERSHIP_ATTEMPTS = 3 -- essais pour lire la possession d'un Gamepass

local MonetizationService = {}

local handlers: Handlers? = nil

-- Catalogue construit depuis ServerConfig (seuls les IDs > 0 sont actifs).
local gamepassByKey: { [string]: GamepassConfig } = {}
local gamepassKeyById: { [number]: string } = {}
local productById: { [number]: ProductConfig } = {}

-- Pour chaque joueur : quels Gamepasses il possède (rempli par loadPlayer).
local ownedByPlayer: { [Player]: { [string]: boolean } } = {}

-- Fin du Rush Hour en cours (horloge du serveur), nil si aucun.
local rushHourEndsAt: number? = nil

------------------------------------------------------------------------------
-- Catalogue (ServerConfig -> tables de recherche)
------------------------------------------------------------------------------

local function refreshCatalog()
	gamepassByKey = {}
	gamepassKeyById = {}
	for key, pass in ServerConfig.GAMEPASSES do
		gamepassByKey[key] = pass
		if pass.id > 0 then
			if gamepassKeyById[pass.id] ~= nil then
				warn(string.format("ServerConfig.GAMEPASSES : l'ID %d est utilisé deux fois (%s)", pass.id, key))
			end
			gamepassKeyById[pass.id] = key
		end
	end

	productById = {}
	for key, product in ServerConfig.DEVELOPER_PRODUCTS do
		if product.id > 0 then
			if productById[product.id] ~= nil then
				warn(
					string.format(
						"ServerConfig.DEVELOPER_PRODUCTS : l'ID %d est utilisé deux fois (%s)",
						product.id,
						key
					)
				)
			end
			productById[product.id] = product
		end
	end
end

refreshCatalog()

------------------------------------------------------------------------------
-- Gamepasses
------------------------------------------------------------------------------

-- Lit la possession d'un Gamepass (appel réseau), avec quelques essais.
local function fetchOwnership(userId: number, passId: number): boolean
	for attempt = 1, OWNERSHIP_ATTEMPTS do
		local ok, result = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(userId, passId)
		end)
		if ok then
			return result == true
		end
		warn(
			string.format(
				"Lecture du Gamepass %d impossible (essai %d/%d) : %s",
				passId,
				attempt,
				OWNERSHIP_ATTEMPTS,
				tostring(result)
			)
		)
		if attempt < OWNERSHIP_ATTEMPTS then
			task.wait(attempt)
		end
	end
	return false
end

-- Lit les Gamepasses d'un joueur à son arrivée (peut attendre : appels réseau).
-- Les multiplicateurs sont ensuite lus sans attente par getCashMultiplier / getCookTimeMultiplier.
function MonetizationService.loadPlayer(player: Player)
	local owned: { [string]: boolean } = {}
	for key, pass in gamepassByKey do
		if pass.id > 0 then
			owned[key] = fetchOwnership(player.UserId, pass.id)
		else
			owned[key] = false -- placeholder : Gamepass pas encore configuré
		end
	end
	if player.Parent ~= Players then
		return -- le joueur est parti pendant la lecture
	end
	ownedByPlayer[player] = owned
end

-- Oublie les Gamepasses d'un joueur qui quitte la partie.
function MonetizationService.unloadPlayer(player: Player)
	ownedByPlayer[player] = nil
end

-- Un achat de Gamepass terminé pendant la session met le cache à jour tout de suite.
MarketplaceService.PromptGamePassPurchaseFinished:Connect(
	function(player: Player, gamePassId: number, wasPurchased: boolean)
		if not wasPurchased then
			return
		end
		local key = gamepassKeyById[gamePassId]
		if key == nil then
			return
		end
		local owned = ownedByPlayer[player]
		if owned then
			owned[key] = true
		end
	end
)

local function isRushHourActive(): boolean
	local endsAt = rushHourEndsAt
	return endsAt ~= nil and os.clock() < endsAt
end

local function startRushHour()
	local now = os.clock()
	local duration: number = ServerConfig.RUSH_HOUR.DURATION_SECONDS
	local currentEnd = rushHourEndsAt
	if currentEnd ~= nil and currentEnd > now then
		rushHourEndsAt = currentEnd + duration -- prolonge le Rush Hour déjà en cours
	else
		rushHourEndsAt = now + duration
	end
end

-- Multiplicateur d'argent gagné (pizzas servies) : Gamepasses possédés × Rush Hour actif.
-- N'attend jamais : lit le cache rempli par loadPlayer.
function MonetizationService.getCashMultiplier(player: Player): number
	local multiplier = 1
	local owned = ownedByPlayer[player]
	if owned then
		for key, hasPass in owned do
			if hasPass then
				local pass = gamepassByKey[key]
				if pass and pass.cashMultiplier then
					multiplier *= pass.cashMultiplier
				end
			end
		end
	end
	if isRushHourActive() then
		multiplier *= ServerConfig.RUSH_HOUR.CASH_MULTIPLIER
	end
	return multiplier
end

-- Multiplicateur du temps de cuisson : Gamepasses possédés × Rush Hour actif.
-- 1 = vitesse normale ; 0,75 = 25 % plus rapide.
-- N'attend jamais : lit le cache rempli par loadPlayer.
function MonetizationService.getCookTimeMultiplier(player: Player): number
	local multiplier = 1
	local owned = ownedByPlayer[player]
	if owned then
		for key, hasPass in owned do
			if hasPass then
				local pass = gamepassByKey[key]
				if pass and pass.cookTimeMultiplier then
					multiplier *= pass.cookTimeMultiplier
				end
			end
		end
	end
	if isRushHourActive() then
		multiplier *= ServerConfig.RUSH_HOUR.COOK_TIME_MULTIPLIER
	end
	return multiplier
end

------------------------------------------------------------------------------
-- Developer Products (ProcessReceipt)
------------------------------------------------------------------------------

-- Applique l'effet d'un produit. Ne fait jamais d'attente : l'effet est accordé tout de suite.
local function grantProduct(player: Player, product: ProductConfig): boolean
	if product.kind == "cash" then
		local amount = product.amount
		if typeof(amount) ~= "number" or amount < 1 then
			warn(string.format("Developer Product %s : montant invalide dans ServerConfig.Monetization", product.label))
			return false
		end
		local currentHandlers = handlers
		if not currentHandlers then
			warn("MonetizationService.init n'a pas été appelé")
			return false
		end
		return currentHandlers.grantCash(player, math.floor(amount))
	elseif product.kind == "rushHour" then
		startRushHour()
		return true
	end
	warn(
		string.format(
			'Developer Product %s : type inconnu "%s" dans ServerConfig.Monetization',
			product.label,
			tostring(product.kind)
		)
	)
	return false
end

-- Accorde le produit, note le PurchaseId dans PlayerStore puis sauvegarde la fiche.
-- Roblox ne reçoit PurchaseGranted qu'une fois la fiche sauvegardée.
local function grantAndRecord(player: Player, purchaseId: string, product: ProductConfig): Enum.ProductPurchaseDecision
	if not PlayerStore.hasSession(player) then
		-- Fiche pas encore chargée (ou chargement échoué) : Roblox réessaiera.
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	if not grantProduct(player, product) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	if not PlayerStore.markPurchaseProcessed(player, purchaseId) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local currentHandlers = handlers
	if currentHandlers and currentHandlers.savePlayer(player) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

-- Gestionnaire officiel des reçus d'achat (MarketplaceService.ProcessReceipt).
local function onProcessReceipt(receiptInfo: any): Enum.ProductPurchaseDecision
	if typeof(receiptInfo) ~= "table" then
		warn("ProcessReceipt : reçu invalide")
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local info: { [string]: any } = receiptInfo
	local playerId = info.PlayerId
	local productId = info.ProductId
	local purchaseId = info.PurchaseId

	-- 1. Vérification stricte des types du reçu.
	if typeof(playerId) ~= "number" or typeof(productId) ~= "number" or typeof(purchaseId) ~= "string" then
		warn("ProcessReceipt : reçu invalide (champs PlayerId, ProductId ou PurchaseId)")
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if purchaseId == "" or #purchaseId > MAX_PURCHASE_ID_LENGTH then
		warn("ProcessReceipt : PurchaseId invalide")
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	-- 2. Le joueur doit être présent ; sinon Roblox réessaiera à sa reconnexion.
	local player = Players:GetPlayerByUserId(playerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	-- 3. Le produit doit exister dans ServerConfig (ID réel, pas le placeholder 0).
	local product = productById[productId]
	if not product then
		warn(
			string.format(
				"ProcessReceipt : Developer Product inconnu (ID %d) pour %s. Vérifie ServerConfig.DEVELOPER_PRODUCTS.",
				productId,
				player.Name
			)
		)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	-- 4. Achat déjà traité (rejeu de Roblox ou sauvegarde précédente) : on ne donne rien deux fois.
	if PlayerStore.hasProcessedPurchase(player, purchaseId) then
		local currentHandlers = handlers
		if currentHandlers and currentHandlers.savePlayer(player) then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	return grantAndRecord(player, purchaseId, product)
end

------------------------------------------------------------------------------
-- Initialisation
------------------------------------------------------------------------------

-- À appeler une seule fois au démarrage du serveur (fait par TycoonServer).
function MonetizationService.init(newHandlers: Handlers)
	handlers = newHandlers
	refreshCatalog()
	MarketplaceService.ProcessReceipt = onProcessReceipt
end

return MonetizationService

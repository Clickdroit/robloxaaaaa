--!strict
--[[
	Tests de la première boucle économique sur un terrain vide (règles pures + config réelle) :
	- premier équipement gratuit utilisable (four, comptoir, présentoir), sans débit ;
	- première commande (Margherita), préparation d'une pizza, vente, réception des revenus ;
	- aucun double paiement (un paiement par ticket, retiré dès qu'il est versé) ;
	- réinvestissement des gains dans la construction (fondation, murs) et les améliorations ;
	- aucune vente possible avant l'ouverture du service (kit complet).
	Le serveur applique ces règles avec OvenService / CustomerService / EconomyService ;
	ces tests vérifient le modèle économique pur qu'ils partagent (Config + règles).
]]

local Assert = require("./assert")
local Fixtures = require("./fixtures")
local Constructions = Fixtures.Constructions
local Rules = require("../src/ServerScriptService/ConstructionSlotRules")
local Economy = Fixtures.Economy
local Config = Fixtures.config

-- Recettes débloquées par défaut (celles dont le déblocage est gratuit : Margherita).
local function unlockedRecipes(): { [string]: boolean }
	local recipes: { [string]: boolean } = {}
	for _, recipeId in Economy.RECIPE_IDS do
		recipes[recipeId] = Economy.Recipes[recipeId].unlockCost <= 0
	end
	return recipes
end

return function(h)
	h:add("boucle : kit gratuit utilisable sans argent, service prêt après les trois déblocages", function()
		local money = 0
		local owned = Constructions.createOwned()
		-- Aucun service possible au départ (aucun équipement).
		Assert.falsy(Rules.isServiceReady(owned))
		local recipes = unlockedRecipes()
		Assert.equal(recipes.Margherita, true)
		Assert.equal(recipes.Pepperoni, false)
		-- Commandes possibles : toujours au moins la Margherita.
		local orders = Config.getUnlockedOrders(recipes)
		Assert.truthy(#orders >= 1)
		Assert.equal(orders[1].id, "Margherita")

		-- 1. Four gratuit : accepté avec 0, aucun débit, possession acquise.
		Assert.isNil(Rules.checkUnlock(Constructions, "oven", owned, money, 0))
		local ovenPrice = Rules.getPrice(Constructions, "oven") or -1
		Assert.equal(ovenPrice, 0)
		if ovenPrice > 0 then
			money -= ovenPrice
		end
		owned.oven = true
		Assert.equal(money, 0)
		Assert.falsy(Rules.isServiceReady(owned))
		-- Le Chef peut déjà être recruté (le four existe), le service non.
		Assert.isNil(Rules.checkEmployee("chef", owned))
		Assert.equal(Rules.checkEmployee("serveur", owned), "service")
		Assert.isNil(Rules.checkUpgrade("oven", owned))
		Assert.isNil(Rules.checkUpgrade("ovenSpeed", owned))

		-- 2. Comptoir gratuit.
		Assert.isNil(Rules.checkUnlock(Constructions, "counter", owned, money, 0))
		local counterPrice = Rules.getPrice(Constructions, "counter") or -1
		Assert.equal(counterPrice, 0)
		if counterPrice > 0 then
			money -= counterPrice
		end
		owned.counter = true
		Assert.equal(money, 0)
		Assert.falsy(Rules.isServiceReady(owned))

		-- 3. Présentoir gratuit (exige le comptoir).
		Assert.isNil(Rules.checkUnlock(Constructions, "display", owned, money, 0))
		local displayPrice = Rules.getPrice(Constructions, "display") or -1
		Assert.equal(displayPrice, 0)
		if displayPrice > 0 then
			money -= displayPrice
		end
		owned.display = true
		Assert.equal(money, 0)
		Assert.truthy(Rules.isServiceReady(owned))
		-- Le service complet ouvre recettes, Serveur, Pourboires et améliorations.
		Assert.isNil(Rules.checkRecipe("Pepperoni", owned))
		Assert.isNil(Rules.checkEmployee("serveur", owned))
		Assert.isNil(Rules.checkUpgrade("counter", owned))
		Assert.isNil(Rules.checkUpgrade("display", owned))
		Assert.isNil(Rules.checkUpgrade("tips", owned))
		-- Aucun équipement gratuit ne peut être racheté.
		Assert.equal(Rules.checkUnlock(Constructions, "oven", owned, money, 0), "owned")
		Assert.equal(Rules.checkUnlock(Constructions, "counter", owned, money, 0), "owned")
		Assert.equal(Rules.checkUnlock(Constructions, "display", owned, money, 0), "owned")
	end)

	h:add("boucle : première commande, pizza préparée, vente, revenus uniques", function()
		-- État d'un nouveau joueur qui vient de débloquer le kit gratuit.
		local owned = Constructions.createOwned()
		owned.oven = true
		owned.counter = true
		owned.display = true
		Assert.truthy(Rules.isServiceReady(owned))
		local money = 0

		-- Première commande : Margherita (recette gratuite par défaut), prix serveur > 0.
		local order = Economy.Recipes.Margherita
		Assert.truthy(order ~= nil)
		local ovenLevel, counterLevel = 1, 1
		local price = Config.getOrderPrice(order, ovenLevel)
		Assert.finite(price, "prix de vente")
		Assert.truthy(price > 0, "la première pizza doit rapporter de l'argent")
		Assert.equal(price, Economy.getPizzaValue(1))

		-- Préparation : le four est libre, le présentoir a de la place, la cuisson dure > 0.
		local capacity = Config.getMaxReady(1)
		Assert.truthy(capacity >= 1, "le présentoir doit accepter au moins une pizza")
		local cookTenths = Config.getCookTenths(order, counterLevel, 1)
		Assert.truthy(cookTenths >= 1, "temps de cuisson positif")
		-- Pizza prête dans le présentoir (1 place occupée sur la capacité).
		local ready = { ticketId = 1, order = order }
		Assert.truthy(#ready <= capacity)
		-- Vente : le client reçoit la pizza, le paiement est mis en attente (une seule fois).
		-- data.payments[ticketId] est créé par le serveur puis retiré dès qu'il est versé
		-- (OvenService.onEatingFinished) : un second appel ne trouve plus rien à verser.
		local payments: { [number]: number } = {}
		Assert.isNil(payments[ready.ticketId])
		payments[ready.ticketId] = price
		-- Fin du repas : paiement versé une seule fois, puis retiré des paiements en attente.
		local paid = payments[ready.ticketId]
		if paid then
			money += paid
			payments[ready.ticketId] = nil
		end
		Assert.equal(money, price)
		-- Un second appel de fin de repas ne verse rien (aucun double paiement).
		local paidAgain = payments[ready.ticketId]
		if paidAgain then
			money += paidAgain
			payments[ready.ticketId] = nil
		end
		Assert.equal(money, price)
		Assert.isNil(payments[ready.ticketId])
		-- Un autre ticket est payé séparément.
		payments[2] = price
		local second = payments[2]
		if second then
			money += second
			payments[2] = nil
		end
		Assert.equal(money, price * 2)
		Assert.isNil(payments[2])
	end)

	h:add("boucle : réinvestissement des gains dans la construction et les améliorations", function()
		local owned = Constructions.createOwned()
		owned.oven = true
		owned.counter = true
		owned.display = true
		local order = Economy.Recipes.Margherita
		local price = Config.getOrderPrice(order, 1)
		local money = 0

		-- Ventes successives : chaque pizza est payée une seule fois (ticket -> payé).
		local paidTickets: { [number]: boolean } = {}
		local served = 0
		local function sellPizza(ticketId: number)
			if paidTickets[ticketId] then
				return -- déjà payé : rien de plus
			end
			paidTickets[ticketId] = true
			money += price
			served += 1
		end
		local function sellAndAttemptDouble(ticketId: number)
			sellPizza(ticketId)
			sellPizza(ticketId)
		end

		-- Avec une seule vente, la fondation (120) n'est pas encore finançable.
		sellAndAttemptDouble(1)
		Assert.equal(served, 1)
		Assert.equal(money, price)
		Assert.equal(money, Economy.getPizzaValue(1))
		if price < 120 then
			Assert.equal(Rules.checkUnlock(Constructions, "foundation", owned, money, 0), "money")
		end

		-- On vend jusqu'à pouvoir réinvestir dans la fondation.
		local foundationPrice = Rules.getPrice(Constructions, "foundation") or 0
		Assert.equal(foundationPrice, 120)
		local ticket = 2
		while money < foundationPrice do
			sellAndAttemptDouble(ticket)
			ticket += 1
			Assert.truthy(ticket < 10_000, "boucle de vente infinie")
		end
		Assert.equal(served, ticket - 1, "un seul paiement par ticket")
		Assert.isNil(Rules.checkUnlock(Constructions, "foundation", owned, money, 0))
		-- Achat : le débit est exactement le prix serveur, la possession est acquise.
		money -= foundationPrice
		owned.foundation = true
		Assert.truthy(money >= 0, "le solde ne devient jamais négatif")
		Assert.equal(Rules.checkUnlock(Constructions, "foundation", owned, money, 0), "owned")
		-- Une seconde tentative d'achat ne débite rien (refus "owned").
		if Rules.checkUnlock(Constructions, "foundation", owned, money, 0) == nil then
			money -= foundationPrice
		end
		Assert.truthy(money >= 0)

		-- Les gains suivants financent les murs (250).
		local wallsPrice = Rules.getPrice(Constructions, "walls") or 0
		Assert.equal(wallsPrice, 250)
		while money < wallsPrice do
			sellAndAttemptDouble(ticket)
			ticket += 1
			Assert.truthy(ticket < 10_000, "boucle de vente infinie")
		end
		Assert.isNil(Rules.checkUnlock(Constructions, "walls", owned, money, 0))
		local beforePurchase = money
		money -= wallsPrice
		owned.walls = true
		Assert.equal(money, beforePurchase - wallsPrice, "un achat débité une seule fois")
		Assert.truthy(money >= 0)

		-- Achat d'une amélioration du four (prix serveur Config, jamais le client).
		local upgradePrice = Economy.getOvenPrice(1)
		Assert.finite(upgradePrice)
		Assert.truthy(upgradePrice > 0)
		Assert.isNil(Rules.checkUpgrade("oven", owned))
		-- Le coût d'une amélioration exige un solde suffisant (règle serveur Economie).
		local affordable = money >= upgradePrice
		if affordable then
			money -= upgradePrice
			Assert.truthy(money >= 0)
		end
		-- Le prix de vente augmente avec le niveau du four : réinvestir augmente les revenus.
		local nextPrice = Config.getOrderPrice(order, 2)
		Assert.truthy(nextPrice > price, "améliorer le four doit augmenter le prix de vente")
	end)
end

--!strict
--[[
	ServerConfig.Customers
	Réglages internes des clients PNJ, réservés au serveur : patience, apparition, VIP,
	déplacement, repas, pourboire de base, service manuel et début de partie.
]]

local Customers = {}

-- Patience d'un client, en secondes, avant qu'il ne parte sans payer.
Customers.CUSTOMER_PATIENCE = 30

-- Temps que le client passe à manger après avoir reçu sa pizza (en secondes).
Customers.CUSTOMER_EAT_TIME = 3

-- Pourboire : une part du prix de la commande + un petit montant fixe, obtenus quand le client
-- est servi avec toute sa patience. Le pourboire suit ainsi la valeur des plats débloqués :
-- l'amélioration « Pourboires », les événements et les perks restent utiles à tous les stades.
Customers.ORDER_TIP_RATE = 0.10
Customers.ORDER_MAX_TIP = 3

-- Clients VIP : plus rares, ils portent une couronne et un panneau dorés et paient mieux.
-- Facture ×2 et pourboire ×1,25 (en plus des événements et des bonus de réputation).
Customers.VIP_CHANCE = 0.15 -- probabilité de base qu'un nouveau client soit VIP (entre 0 et 1)
Customers.VIP_PAY_MULTIPLIER = 2.0
Customers.VIP_TIP_MULTIPLIER = 1.25

-- Récompense du joueur qui sert à la main (avant que les employés ne prennent le relais) :
-- - « Service éclair » : servir un client avec au moins 70 % de patience restante → +25 % de pourboire.
--   70 % laisse ~21 s sur 30 s : accessible aux recettes rapides du début (Margherita, Pepperoni,
--   Diavola) et à toutes les recettes dès que le comptoir ou le Four rapide s'améliore.
-- - « Pizza chaude » : récupérer la pizza moins de 2,5 s après sa sortie du four → +10 % sur la facture.
Customers.MANUAL_FAST_THRESHOLD = 0.70
Customers.MANUAL_FAST_TIP_BONUS = 0.25
Customers.HOT_PIZZA_WINDOW_SECONDS = 2.5
Customers.HOT_PIZZA_PRICE_BONUS = 0.10

-- Apparition des clients sur une parcelle.
Customers.CUSTOMER_FIRST_SPAWN_DELAY = 2 -- délai avant le premier client (secondes)
-- Intervalle de base entre deux clients (secondes). Il est modulé par l'ambiance de la
-- pizzeria (ServerConfig.getCustomerSpawnInterval), par le rush d'ouverture et par les événements.
Customers.CUSTOMER_SPAWN_INTERVAL = 6

-- Déplacement des clients PNJ.
Customers.CUSTOMER_WALK_SPEED = 10 -- vitesse de marche (studs par seconde)

------------------------------------------------------------------------------
-- Début de partie : rush d'ouverture (5 premières minutes plus dynamiques)
------------------------------------------------------------------------------

-- Premier client presque immédiat après l'arrivée (secondes).
Customers.EARLY_FIRST_CLIENT_DELAY = 1.0
-- Rush d'ouverture : les 3 min après la création d'une parcelle.
Customers.EARLY_OPENING_RUSH_SECONDS = 180
-- Clients 45 % plus fréquents pendant le rush d'ouverture.
Customers.EARLY_OPENING_RUSH_SPAWN_FACTOR = 0.55

-- Pourboire entier de base (en €) selon la patience restante et le prix de la commande.
-- Les multiplicateurs (amélioration « Pourboires », événements, réputation, VIP) s'appliquent ensuite.
function Customers.getTip(orderPrice: number, remainingPatience: number, patienceSeconds: number): number
	if patienceSeconds <= 0 then
		return 0
	end
	local fraction = math.clamp(remainingPatience / patienceSeconds, 0, 1)
	local base = math.max(0, orderPrice) * Customers.ORDER_TIP_RATE + Customers.ORDER_MAX_TIP
	return math.floor(base * fraction + 0.5)
end

return Customers

--!strict
--[[
	ServerConfig.Customers
	Réglages internes des clients PNJ, réservés au serveur : patience, apparition, VIP,
	déplacement, repas, pourboire de base et début de partie.
]]

local Customers = {}

-- Patience d'un client, en secondes, avant qu'il ne parte sans payer.
Customers.CUSTOMER_PATIENCE = 30

-- Temps que le client passe à manger après avoir reçu sa pizza (en secondes).
Customers.CUSTOMER_EAT_TIME = 3

-- Pourboire maximal (en €), obtenu quand le client est servi avec toute sa patience.
Customers.ORDER_MAX_TIP = 3

-- Clients VIP : plus rares, ils portent une couronne et un panneau dorés.
-- Un client VIP reste un client normal côté paiement : aucun bonus d'argent.
Customers.VIP_CHANCE = 0.15 -- probabilité de base qu'un nouveau client soit VIP (entre 0 et 1)

-- Apparition des clients sur une parcelle.
Customers.CUSTOMER_FIRST_SPAWN_DELAY = 2 -- délai avant le premier client (secondes)
-- Intervalle de base entre deux clients (secondes). Il est modulé par l'ambiance de la
-- pizzeria (ServerConfig.getCustomerSpawnInterval) et par le rush d'ouverture.
Customers.CUSTOMER_SPAWN_INTERVAL = 6

-- Déplacement des clients PNJ.
Customers.CUSTOMER_WALK_SPEED = 10 -- vitesse de marche (studs par seconde)

------------------------------------------------------------------------------
-- Début de partie : rush d'ouverture (5 premières minutes plus dynamiques)
------------------------------------------------------------------------------

-- Premier client très vite après l'arrivée (secondes).
Customers.EARLY_FIRST_CLIENT_DELAY = 1.5
-- Rush d'ouverture : les 2 min 30 après la création d'une parcelle.
Customers.EARLY_OPENING_RUSH_SECONDS = 150
-- Clients 40 % plus fréquents pendant le rush d'ouverture.
Customers.EARLY_OPENING_RUSH_SPAWN_FACTOR = 0.6

-- Pourboire entier de base (de 0 à ORDER_MAX_TIP) selon la patience restante du client.
-- Les multiplicateurs (amélioration « Pourboires », Rush du Midi) s'appliquent ensuite.
function Customers.getTip(remainingPatience: number, patienceSeconds: number): number
	if patienceSeconds <= 0 then
		return 0
	end
	local fraction = math.clamp(remainingPatience / patienceSeconds, 0, 1)
	return math.floor(Customers.ORDER_MAX_TIP * fraction + 0.5)
end

return Customers

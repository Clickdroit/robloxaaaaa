--!strict
--[[
	OvenService (module serveur)
	Four, présentoir, pizzas en main et service des clients :
	- suit la cuisson (une seule pizza à la fois par four), les pizzas prêtes et les tickets pris ;
	- met à jour le présentoir, les invitations du four et le bandeau d'état (refreshOven) ;
	- valide les interactions du propriétaire : cuisiner, récupérer, servir ;
	- calcule et retient le paiement côté serveur, puis le verse à la fin du repas ;
	- fournit les rappels utilisés par CustomerService, EmployeeService et PlotService.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

-- Tous les require() sont regroupés ici, avant les RemoteEvents.
local Config = require(Shared:WaitForChild("Config"))
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local PlotBuilder = require(script.Parent:WaitForChild("PlotBuilder"))
local CustomerService = require(script.Parent:WaitForChild("CustomerService"))
local EmployeeService = require(script.Parent:WaitForChild("EmployeeService"))
local EventService = require(script.Parent:WaitForChild("EventService"))
local RetentionService = require(script.Parent:WaitForChild("RetentionService"))
local LeaderboardService = require(script.Parent:WaitForChild("LeaderboardService"))
local MonetizationService = require(script.Parent:WaitForChild("MonetizationService"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local AmbianceService = require(script.Parent:WaitForChild("AmbianceService"))
local RestaurantRules = require(script.Parent:WaitForChild("RestaurantRules"))

-- Effets éphémères : payload < 80 octets, une perte ne change jamais l'état du jeu.
local SaleCompleted = Remotes:WaitForChild("SaleCompleted") :: UnreliableRemoteEvent
-- Bannière/son éphémères (critique conquis, par exemple) : payload < 400 octets.
local RetentionNotice = Remotes:WaitForChild("RetentionNotice") :: UnreliableRemoteEvent

local OvenService = {}

local cookingLoopStarted = false

-- Couleurs de la pizza tenue en main (Tool).
local COLOR_TOOL_PIZZA = Color3.fromRGB(240, 150, 50)
local COLOR_TOOL_TOPPING = Color3.fromRGB(190, 40, 30)

------------------------------------------------------------------------------
-- Four : commandes, cuisson, présentoir et invitations
------------------------------------------------------------------------------

-- Vrai si ce numéro de client est déjà en cuisson dans le four.
local function isTicketCooking(data: GameState.PlotData, ticketId: number): boolean
	local job = data.cooking
	return job ~= nil and job.ticketId == ticketId
end

-- Vrai si la pizza de ce numéro de client est déjà prête sur le présentoir.
local function isTicketReady(data: GameState.PlotData, ticketId: number): boolean
	for _, ready in data.readyPizzas do
		if ready.ticketId == ticketId then
			return true
		end
	end
	return false
end

-- Cherche une pizza (Tool) tenue en main ou rangée dans le sac du joueur.
-- Si ticketId est fourni, seule la pizza de ce numéro de client est retenue.
local function findPizzaTool(player: Player, ticketId: number?): Tool?
	local function matches(child: Instance): boolean
		if not child:IsA("Tool") then
			return false
		end
		local ticket = child:GetAttribute("PizzaTicket")
		if ticket == nil then
			return false
		end
		return ticketId == nil or ticket == ticketId
	end

	local character = player.Character
	if character then
		for _, child in character:GetChildren() do
			if matches(child) then
				return child :: Tool
			end
		end
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		for _, child in backpack:GetChildren() do
			if matches(child) then
				return child :: Tool
			end
		end
	end
	return nil
end

-- Cherche le plus ancien client encore à servir qui n'est ni en cuisson, ni prêt, ni déjà en main.
function OvenService.findPendingCustomer(data: GameState.PlotData): CustomerService.Customer?
	local best: CustomerService.Customer? = nil
	for _, customer in CustomerService.getCustomers(data.session) do
		if customer.alive and (customer.state == "walking" or customer.state == "waiting") then
			-- Pizza prise en main puis perdue (mort du personnage) : le client redevient prioritaire.
			-- (Une pizza portée par le Serveur PNJ reste prise en charge : on ne la recuit pas.)
			if
				data.takenTickets[customer.ticketId]
				and data.waiterTickets[customer.ticketId] ~= true
				and findPizzaTool(data.owner, customer.ticketId) == nil
			then
				data.takenTickets[customer.ticketId] = nil
			end
			local busy = isTicketCooking(data, customer.ticketId)
				or isTicketReady(data, customer.ticketId)
				or data.takenTickets[customer.ticketId] == true
			if not busy then
				if best == nil or customer.ticketId < best.ticketId then
					best = customer
				end
			end
		end
	end
	return best
end

-- Texte du bandeau d'état posé au-dessus de la bouche du four.
local function makeStatusText(data: GameState.PlotData, capacity: number, pending: CustomerService.Customer?): string
	local job = data.cooking
	if job then
		return string.format("Cuisson : %s · %s", job.order.name, Config.formatInterval(job.remainingTenths))
	end
	local readyCount = #data.readyPizzas
	if readyCount > 0 then
		local names: { string } = {}
		for _, ready in data.readyPizzas do
			table.insert(names, ready.order.name)
		end
		return string.format("À récupérer (%d/%d) : %s", readyCount, capacity, table.concat(names, ", "))
	end
	if pending then
		return string.format("Commande : %s · à cuire au four", pending.order.name)
	end
	return "Aucune commande en attente"
end

-- Met à jour le présentoir, les invitations du four et son bandeau d'état.
function OvenService.refreshOven(data: GameState.PlotData)
	local player = data.owner
	local cookPrompt = data.cookPrompt
	local takePrompt = data.takePrompt
	local statusLabel = data.statusLabel
	if not data.restaurantOpen or cookPrompt == nil or takePrompt == nil or statusLabel == nil then
		-- Parcelle chantier pas encore ouverte (pas de four en service) : aucun état à pousser.
		player:SetAttribute("ReadyPizzas", 0)
		player:SetAttribute("PendingOrders", 0)
		player:SetAttribute("VipOrders", 0)
		player:SetAttribute("Cooking", "")
		return
	end
	local upgrades = GameState.getUpgrades(player)
	local capacity = Config.getMaxReady(upgrades.display)
	local readyCount = #data.readyPizzas
	local pending = OvenService.findPendingCustomer(data)
	local pendingCount = 0
	local vipCount = 0
	for _, customer in CustomerService.getCustomers(data.session) do
		if customer.alive and (customer.state == "walking" or customer.state == "waiting") then
			pendingCount += 1
			if customer.vip then
				vipCount += 1
			end
		end
	end

	-- 1. Présentoir : seules les pizzas prêtes sont visibles, aux couleurs de leur commande.
	player:SetAttribute("ReadyPizzas", readyCount)
	player:SetAttribute("PendingOrders", pendingCount)
	player:SetAttribute("VipOrders", vipCount)
	-- Commande en cours de cuisson ("" si le four est libre) : utile au guide visuel du client.
	player:SetAttribute("Cooking", if data.cooking then data.cooking.order.name else "")
	for index, pizza in data.pizzas do
		local ready = data.readyPizzas[index]
		PlotBuilder.setPizzaVisible(pizza, ready ~= nil)
		if ready then
			PlotBuilder.setPizzaOrder(pizza, ready.order.id)
		end
	end

	-- 2. Invitation « Cuisiner » sur le four.
	local canCook = data.cooking == nil and readyCount < capacity and pending ~= nil
	cookPrompt.Enabled = canCook
	cookPrompt.ActionText = "Cuisiner"
	if pending and data.cooking == nil then
		cookPrompt.ObjectText = pending.order.name
	elseif data.cooking then
		cookPrompt.ObjectText = data.cooking.order.name
	else
		cookPrompt.ObjectText = "Pizza"
	end

	-- 3. Invitation « Récupérer » sur le présentoir.
	local nextReady = data.readyPizzas[1]
	takePrompt.Enabled = nextReady ~= nil
	takePrompt.ActionText = "Récupérer"
	if nextReady then
		takePrompt.ObjectText = nextReady.order.name
	else
		takePrompt.ObjectText = "Pizza"
	end

	-- 4. Bandeau d'état au-dessus du four.
	statusLabel.Text = makeStatusText(data, capacity, pending)
end

-- Lance la cuisson d'une commande au four (utilisé par le joueur et par le Chef).
-- Vérifie que le four est libre, que le présentoir a de la place et que le client
-- n'est pas déjà en cuisson, prêt ou en train d'être servi. Renvoie true si la cuisson démarre.
function OvenService.startCookingJob(data: GameState.PlotData, ticketId: number, order: Config.Order): boolean
	if data.cooking ~= nil then
		return false
	end
	local upgrades = GameState.getUpgrades(data.owner)
	local capacity = Config.getMaxReady(upgrades.display)
	if #data.readyPizzas >= capacity then
		return false
	end
	if isTicketCooking(data, ticketId) or isTicketReady(data, ticketId) or data.takenTickets[ticketId] == true then
		return false
	end
	data.cooking = {
		ticketId = ticketId,
		order = order,
		remainingTenths = math.max(
			1,
			math.floor(
				Config.getCookTenths(order, upgrades.counter, upgrades.ovenSpeed)
						* MonetizationService.getCookTimeMultiplier(data.owner)
						* RetentionService.getCookTimeMultiplier(data.owner)
						* Config.getPrestigeCookTimeMultiplier(GameState.getPrestige(data.owner).perks)
					+ 0.5
			)
		),
	}
	OvenService.refreshOven(data)
	return true
end

-- Cherche le client vivant portant ce numéro de ticket (nil s'il est déjà parti).
local function findCustomerByTicket(data: GameState.PlotData, ticketId: number): CustomerService.Customer?
	for _, customer in CustomerService.getCustomers(data.session) do
		if customer.alive and customer.ticketId == ticketId then
			return customer
		end
	end
	return nil
end

-- Cherche une pizza prête dont le client attend encore (pour le Serveur PNJ).
-- Renvoie le ticket, la commande et la position d'approche du client.
function OvenService.findDeliverable(data: GameState.PlotData): EmployeeService.DeliverableOrder?
	for _, ready in data.readyPizzas do
		if data.takenTickets[ready.ticketId] ~= true then
			for _, customer in CustomerService.getCustomers(data.session) do
				if
					customer.alive
					and customer.state == "waiting"
					and customer.ticketId == ready.ticketId
					and customer.order.id == ready.order.id
				then
					local pos = customer.root.Position
					return {
						ticketId = ready.ticketId,
						order = ready.order,
						target = Vector3.new(pos.X, 0, pos.Z + 1.7),
					}
				end
			end
		end
	end
	return nil
end

-- Retire du présentoir la pizza d'un client pour que le Serveur PNJ la porte.
-- Renvoie false si la pizza n'y est plus (le joueur l'a prise entre-temps).
function OvenService.takeReadyForEmployee(data: GameState.PlotData, ticketId: number): boolean
	if data.takenTickets[ticketId] == true then
		return false
	end
	for index, ready in data.readyPizzas do
		if ready.ticketId == ticketId then
			table.remove(data.readyPizzas, index)
			data.takenTickets[ticketId] = true
			data.waiterTickets[ticketId] = true
			OvenService.refreshOven(data)
			return true
		end
	end
	return false
end

-- Options de service : le joueur qui sert à la main peut gagner un bonus de rapidité
-- (« Service éclair ») et un bonus de fraîcheur (« Pizza chaude »).
export type ServeOptions = {
	manual: boolean, -- servi à la main par le propriétaire (pas par le Serveur PNJ)
	hot: boolean, -- pizza récupérée moins de 2,5 s après sa sortie du four
}

-- Libellé lisible d'un bonus de service (affiché en texte flottant côté client).
local function addBadge(current: string, label: string): string
	if current == "" then
		return label
	end
	return current .. " + " .. label
end

-- Sert un client qui attend (joueur ou Serveur PNJ) : calcule le paiement côté serveur,
-- lance le repas et retient le paiement jusqu'à la fin du repas.
-- Renvoie false si le client n'est plus en attente.
local function completeServe(
	data: GameState.PlotData,
	customer: CustomerService.Customer,
	options: ServeOptions?
): boolean
	if not customer.alive or customer.state ~= "waiting" then
		return false
	end
	local who = data.owner
	local manual = options ~= nil and options.manual == true
	local hot = options ~= nil and options.hot == true

	-- Prix et pourboire : four, « Pourboires », Rush du Midi / Heure VIP, bonus quotidien,
	-- réputation (avis + ambiance), perk de Prestige, VIP, bonus manuels, puis Critique (×3).
	local upgrades = GameState.getUpgrades(who)
	local prestige = GameState.getPrestige(who)
	local serviceOutcome = ServerConfig.getServiceOutcomeScore(customer.remainingPatience, customer.patienceSeconds)
	local price = Config.getOrderPrice(customer.order, upgrades.oven)
	local baseTip = ServerConfig.getTip(price, customer.remainingPatience, customer.patienceSeconds)
	local tipMultiplier = Config.getTipMultiplier(upgrades.tips)
		* EventService.getTipMultiplier()
		* RetentionService.getTipMultiplier(who)
		* LeaderboardService.getReputationMultiplier(who)
		* Config.getPrestigeTipMultiplier(prestige.perks)
	local tip = math.floor(baseTip * tipMultiplier + 0.5)
	local badge = ""

	-- 1. Client VIP : gros billets (facture ×2, pourboire ×1,25).
	if customer.vip then
		price = math.floor(price * ServerConfig.VIP_PAY_MULTIPLIER + 0.5)
		tip = math.floor(tip * ServerConfig.VIP_TIP_MULTIPLIER + 0.5)
		badge = addBadge(badge, "Client VIP")
	end

	-- 2. Récompense de l'action manuelle : servir vite et récupérer la pizza à la sortie du four.
	local fastService = manual and customer.patienceSeconds > 0 and serviceOutcome >= ServerConfig.MANUAL_FAST_THRESHOLD
	if fastService then
		tip = math.floor(tip * (1 + ServerConfig.MANUAL_FAST_TIP_BONUS) + 0.5)
		badge = addBadge(badge, "Service éclair")
	end
	if hot then
		price = math.floor(price * (1 + ServerConfig.HOT_PIZZA_PRICE_BONUS) + 0.5)
		badge = addBadge(badge, "Pizza chaude")
	end

	-- 3. Critique Gastronomique : servi assez vite, il paie ×3 et ajoute 5 étoiles à la note.
	local criticConquered = customer.critic
		and customer.patienceSeconds > 0
		and serviceOutcome > ServerConfig.Events.criticPatienceThreshold
	if criticConquered then
		price *= ServerConfig.Events.criticPayMultiplier
		tip *= ServerConfig.Events.criticPayMultiplier
		badge = "Critique conquis ×" .. tostring(ServerConfig.Events.criticPayMultiplier)
	end

	if not CustomerService.serve(data.session, customer) then
		return false
	end
	data.takenTickets[customer.ticketId] = nil
	data.waiterTickets[customer.ticketId] = nil
	-- Critique conquis : vrai avis 5 étoiles ajouté à la réputation du propriétaire.
	if criticConquered and LeaderboardService.addRating(who, ServerConfig.Events.criticRatingBonus) then
		RetentionNotice:FireClient(
			who,
			"critic",
			"Critique conquis !",
			string.format(
				"+%d ★ ajoutées à ta note · facture ×%d !",
				ServerConfig.Events.criticRatingBonus,
				ServerConfig.Events.criticPayMultiplier
			)
		)
	end
	-- Revenus : multiplicateur permanent de Prestige (Rebirths) × gamepasses / Rush Hour.
	local payoutMultiplier = Config.getPrestigeRevenueMultiplier(prestige.rebirths)
		* MonetizationService.getCashMultiplier(who)
	data.payments[customer.ticketId] = {
		player = who,
		amount = math.floor((price + tip) * payoutMultiplier + 0.5),
		price = math.floor(price * payoutMultiplier + 0.5),
		tip = math.floor(tip * payoutMultiplier + 0.5),
		vip = customer.vip or customer.critic,
		badge = badge,
		fast = fastService,
		duringEvent = EventService.isEventActive(),
	}
	-- Ambiance : la vitesse de service de ce client compte pour la note et les pourboires futurs.
	AmbianceService.recordOutcome(data, serviceOutcome)
	OvenService.refreshOven(data)
	return true
end

-- Sert le client correspondant au ticket pour le Serveur PNJ (la pizza a déjà été prise).
function OvenService.deliverForEmployee(data: GameState.PlotData, ticketId: number): boolean
	if data.takenTickets[ticketId] ~= true then
		return false
	end
	local customer = findCustomerByTicket(data, ticketId)
	if not customer then
		data.takenTickets[ticketId] = nil
		data.waiterTickets[ticketId] = nil
		return false
	end
	return completeServe(data, customer, { manual = false, hot = false })
end

------------------------------------------------------------------------------
-- Pizza en main (Tool) : création, recherche et retrait
------------------------------------------------------------------------------

-- Crée le Tool « Pizza <commande> » que le propriétaire tient en main.
local function createPizzaTool(order: Config.Order, ticketId: number, ownerUserId: number): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Pizza " .. order.name
	tool.ToolTip = order.name .. " — à servir au client"
	tool.RequiresHandle = true
	tool.CanBeDropped = false
	tool:SetAttribute("PizzaTicket", ticketId)
	tool:SetAttribute("PizzaOrder", order.id)
	tool:SetAttribute("PizzaOwner", ownerUserId)

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.28, 1.7, 1.7)
	handle.Shape = Enum.PartType.Cylinder
	handle.Color = COLOR_TOOL_PIZZA
	handle.Material = Enum.Material.SmoothPlastic
	handle.TopSurface = Enum.SurfaceType.Smooth
	handle.BottomSurface = Enum.SurfaceType.Smooth
	handle.CanCollide = false
	handle.CanTouch = false
	handle.Massless = true
	handle.Parent = tool

	-- Trois pepperonis soudés sur le dessus de la pizza.
	local toppings = {
		Vector3.new(0.17, 0.35, 0.2),
		Vector3.new(0.17, -0.3, 0.25),
		Vector3.new(0.17, 0.0, -0.4),
	}
	for index, offset in toppings do
		local topping = Instance.new("Part")
		topping.Name = "Topping" .. index
		topping.Size = Vector3.new(0.14, 0.4, 0.4)
		topping.Shape = Enum.PartType.Ball
		topping.Color = COLOR_TOOL_TOPPING
		topping.Material = Enum.Material.SmoothPlastic
		topping.TopSurface = Enum.SurfaceType.Smooth
		topping.BottomSurface = Enum.SurfaceType.Smooth
		topping.Anchored = false
		topping.CanCollide = false
		topping.CanTouch = false
		topping.CanQuery = false
		topping.Massless = true
		topping.CFrame = handle.CFrame * CFrame.new(offset)
		topping.Parent = tool
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = topping
		weld.Parent = topping
	end

	-- On tient la pizza à plat, légèrement devant la main.
	tool.Grip = CFrame.new(0, -0.45, -0.55) * CFrame.Angles(0, 0, math.rad(90))
	return tool
end

-- Retire de force la pizza d'un client qui vient de partir (main et sac).
local function removePizzaTool(player: Player, ticketId: number)
	while true do
		local tool = findPizzaTool(player, ticketId)
		if not tool then
			break
		end
		tool:Destroy()
	end
end

-- Retire toutes les pizzas tenues par un joueur (reset de Prestige).
function OvenService.removeAllPizzaTools(player: Player)
	while true do
		local tool = findPizzaTool(player)
		if not tool then
			break
		end
		tool:Destroy()
	end
end

-- Donne la pizza cuite au joueur et l'équipe directement dans sa main.
-- Renvoie false si le joueur n'a ni personnage ni sac (la pizza reste alors sur le présentoir).
-- hot = true quand la pizza est prise juste à sa sortie du four (attribut PizzaHot du Tool).
local function givePizzaTool(player: Player, ready: GameState.ReadyPizza, hot: boolean): boolean
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not character and not backpack then
		return false
	end

	local tool = createPizzaTool(ready.order, ready.ticketId, player.UserId)
	tool:SetAttribute("PizzaHot", hot)
	if backpack then
		tool.Parent = backpack
	end
	if character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid and backpack then
			humanoid:EquipTool(tool)
		elseif tool.Parent == nil then
			tool.Parent = character
		end
	end
	return true
end

------------------------------------------------------------------------------
-- Interactions du four et des clients (toujours validées côté serveur)
------------------------------------------------------------------------------

-- Invitation « Cuisiner » : lance la cuisson de la commande suivante.
function OvenService.onCookPrompt(data: GameState.PlotData, who: Player)
	local cookAnchor = data.cookAnchor
	if cookAnchor == nil then
		return
	end

	-- 1-3. Gardes serveur : propriétaire, restaurant ouvert, distance du four, anti-spam.
	local now = os.clock()
	if
		RestaurantRules.checkInteraction({
			ownerMatches = GameState.plotsByPlayer[who] == data,
			restaurantOpen = data.restaurantOpen,
			nearEnough = GameState.isPlayerNear(who, cookAnchor.Position, ServerConfig.OVEN_INTERACT_DISTANCE),
			cooldownReady = now - data.lastCookAction >= ServerConfig.OVEN_ACTION_COOLDOWN,
		}) ~= nil
	then
		return
	end

	-- 4. Il faut un client en attente dont la commande n'est ni en cuisson ni prête.
	local customer = OvenService.findPendingCustomer(data)
	if not customer then
		return
	end

	-- 5. Cuisson acceptée : le temps vient de Config (comptoir, Four rapide).
	if not OvenService.startCookingJob(data, customer.ticketId, customer.order) then
		return
	end
	data.lastCookAction = now
end

-- Invitation « Récupérer » : donne la première pizza prête au propriétaire.
function OvenService.onTakePrompt(data: GameState.PlotData, who: Player)
	local takeAnchor = data.takeAnchor
	if takeAnchor == nil then
		return
	end
	local now = os.clock()
	if
		RestaurantRules.checkInteraction({
			ownerMatches = GameState.plotsByPlayer[who] == data,
			restaurantOpen = data.restaurantOpen,
			nearEnough = GameState.isPlayerNear(who, takeAnchor.Position, ServerConfig.OVEN_INTERACT_DISTANCE),
			cooldownReady = now - data.lastTakeAction >= ServerConfig.OVEN_ACTION_COOLDOWN,
		}) ~= nil
	then
		return
	end

	local ready = data.readyPizzas[1]
	if not ready then
		return
	end

	-- Une seule pizza à la fois dans les mains (il faut servir celle-ci avant d'en reprendre une).
	if findPizzaTool(who) ~= nil then
		return
	end
	-- Pizza chaude : récupérée moins de 2,5 s après sa sortie du four (bonus à la vente).
	local hot = now - ready.readyAt <= ServerConfig.HOT_PIZZA_WINDOW_SECONDS
	if not givePizzaTool(who, ready, hot) then
		return
	end
	table.remove(data.readyPizzas, 1)
	data.takenTickets[ready.ticketId] = true
	data.lastTakeAction = now
	OvenService.refreshOven(data)
end

-- Invitation « Servir » d'un client : vérifie tout, puis lance le repas.
function OvenService.onServeRequested(data: GameState.PlotData, customer: CustomerService.Customer, who: Player)
	-- 1. Client bien en attente à sa place.
	if not customer.alive or customer.state ~= "waiting" then
		return
	end

	-- 2-3. Gardes serveur : propriétaire, restaurant ouvert, distance du client, anti-spam.
	local now = os.clock()
	if
		RestaurantRules.checkInteraction({
			ownerMatches = GameState.plotsByPlayer[who] == data,
			restaurantOpen = data.restaurantOpen,
			nearEnough = GameState.isPlayerNear(who, customer.root.Position, ServerConfig.SERVE_DISTANCE),
			cooldownReady = now - data.lastServeAction >= ServerConfig.SERVE_ACTION_COOLDOWN,
		}) ~= nil
	then
		return
	end

	-- 4. La pizza doit être tenue en main et correspondre exactement à la commande du client.
	local character = who.Character
	local tool = if character then character:FindFirstChildOfClass("Tool") else nil
	if not tool then
		return
	end
	if tool:GetAttribute("PizzaTicket") ~= customer.ticketId then
		return
	end
	if tool:GetAttribute("PizzaOrder") ~= customer.order.id then
		return
	end
	if tool:GetAttribute("PizzaOwner") ~= who.UserId then
		return
	end
	data.lastServeAction = now

	-- 5. Paiement calculé et retenu côté serveur (service manuel : bonus éclair / pizza chaude).
	local hot = tool:GetAttribute("PizzaHot") == true
	if not completeServe(data, customer, { manual = true, hot = hot }) then
		return
	end
	tool:Destroy()
end

-- Fin du repas : le client paie le prix + le pourboire (décidé par le serveur).
function OvenService.onEatingFinished(data: GameState.PlotData, customer: CustomerService.Customer)
	local payment = data.payments[customer.ticketId]
	if not payment then
		return
	end
	data.payments[customer.ticketId] = nil
	if GameState.plotsByPlayer[payment.player] ~= data then
		return
	end
	GameState.addMoney(payment.player, payment.amount)
	-- Quêtes du jour (servir, encaisser, pendant un événement, service éclair) et classement.
	RetentionService.addProgress(payment.player, "serve", 1)
	RetentionService.addProgress(payment.player, "earn", payment.amount)
	if payment.duringEvent then
		RetentionService.addProgress(payment.player, "rush", 1)
	end
	if payment.fast then
		RetentionService.addProgress(payment.player, "fast", 1)
	end
	LeaderboardService.addRevenue(payment.player, payment.amount)
	-- Prévient le client du propriétaire pour les effets de gain (texte 3D + particules + bonus).
	SaleCompleted:FireClient(
		payment.player,
		payment.amount,
		payment.price,
		payment.tip,
		payment.vip,
		customer.root.Position,
		payment.badge
	)
end

-- Le client libère sa place : "served" (repas terminé) ou "timeout" (patience écoulée).
function OvenService.onCustomerRemoved(data: GameState.PlotData, customer: CustomerService.Customer, reason: string)
	local ticketId = customer.ticketId
	data.takenTickets[ticketId] = nil
	data.waiterTickets[ticketId] = nil
	if reason == "timeout" then
		-- Client parti sans payer : on annule sa cuisson, sa pizza prête et la pizza tenue en main.
		if data.cooking and data.cooking.ticketId == ticketId then
			data.cooking = nil
		end
		for index = #data.readyPizzas, 1, -1 do
			if data.readyPizzas[index].ticketId == ticketId then
				table.remove(data.readyPizzas, index)
			end
		end
		removePizzaTool(data.owner, ticketId)
		data.payments[ticketId] = nil
		-- Client parti sans payer : la vitesse de service et la propreté de la note baissent.
		AmbianceService.recordOutcome(data, 0)
	elseif reason == "served" then
		-- Un client qui a mangé à une table laisse ses assiettes : à débarrasser pour la propreté.
		if customer.spot.kind == "table" then
			local tableName = customer.spot.marker:GetAttribute("TableName")
			if type(tableName) == "string" then
				AmbianceService.markTableDirty(data, tableName)
			end
		end
	end
	if GameState.plotsByPlayer[data.owner] == data then
		OvenService.refreshOven(data)
	end
end

------------------------------------------------------------------------------
-- Boucle de cuisson : un tic = ServerConfig.PRODUCTION_TICK (0,1 s) = un dixième de seconde
------------------------------------------------------------------------------

function OvenService.startCookingLoop()
	if cookingLoopStarted then
		return
	end
	cookingLoopStarted = true

	task.spawn(function()
		while true do
			task.wait(ServerConfig.PRODUCTION_TICK)

			for _, data in GameState.plotsByPlayer do
				local job = data.cooking
				if job then
					job.remainingTenths -= 1
					if job.remainingTenths <= 0 then
						-- Pizza cuite : elle rejoint le présentoir, prête à être récupérée.
						job.remainingTenths = 0
						data.cooking = nil
						table.insert(
							data.readyPizzas,
							{ ticketId = job.ticketId, order = job.order, readyAt = os.clock() }
						)
						-- Quête du jour « Réussir des cuissons » (même si le Chef a lancé la cuisson).
						RetentionService.addProgress(data.owner, "cook", 1)
						if GameState.plotsByPlayer[data.owner] == data then
							OvenService.refreshOven(data)
						end
					else
						-- Le bandeau du four affiche le temps restant.
						local text = string.format(
							"Cuisson : %s · %s",
							job.order.name,
							Config.formatInterval(job.remainingTenths)
						)
						local statusLabel = data.statusLabel
						if statusLabel ~= nil and statusLabel.Text ~= text then
							statusLabel.Text = text
						end
					end
				end
			end
		end
	end)
end

return OvenService

--!strict
--[[
	ShopController (module client)
	Affiche la boutique du restaurant dans le panneau « ShopPanel » du HUD :
	- RECETTES : débloquer de nouveaux plats (prix, rareté, prix de vente, cuisson) ;
	- ÉQUIPE : recruter et améliorer le Chef et le Serveur ;
	- RESTAURANT : améliorer le Four rapide, la Terrasse et les Pourboires.

	Le client ne fait qu'afficher les prix lus dans Config et envoyer une demande
	(RequestUnlock ou RequestUpgrade). Le serveur vérifie tout et met à jour les attributs
	du joueur (Recipe_<id>, Employee_<id>, OvenSpeedLevel, TerraceLevel, TipsLevel) ;
	ce module réagit à ces attributs pour rafraîchir les boutons et annoncer les achats.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

-- Tous les require() sont regroupés ici, avant les RemoteEvents.
local Config = require(Shared:WaitForChild("Config"))
local AudioController = require(script.Parent:WaitForChild("AudioController"))
local EffectsController = require(script.Parent:WaitForChild("EffectsController"))
local NotificationController = require(script.Parent:WaitForChild("NotificationController"))
local UiFactory = require(script.Parent:WaitForChild("UiFactory"))

local RequestUpgrade = Remotes:WaitForChild("RequestUpgrade") :: RemoteEvent
local RequestUnlock = Remotes:WaitForChild("RequestUnlock") :: RemoteEvent

local ShopController = {}

type ItemKind = "recipe" | "employee" | "upgrade"

type ShopItem = {
	kind: ItemKind,
	id: string,
	button: TextButton,
}

local EMPLOYEE_KINDS: { Config.EmployeeKind } = { "chef", "serveur" }

-- Attribut du joueur qui porte le niveau de chaque amélioration du restaurant.
local UPGRADE_ATTRIBUTES: { [string]: string } = {
	ovenSpeed = "OvenSpeedLevel",
	terrace = "TerraceLevel",
	tips = "TipsLevel",
}

-- Couleurs des boutons de la boutique.
local COLOR_BUTTON_ON = Color3.fromRGB(196, 76, 38) -- orange : achat possible
local COLOR_BUTTON_OFF = Color3.fromRGB(82, 70, 64) -- gris : argent insuffisant ou en attente
local COLOR_BUTTON_OWNED = Color3.fromRGB(42, 92, 58) -- vert : déjà débloqué / niveau max
local COLOR_TEXT_ON = Color3.fromRGB(255, 255, 255)
local COLOR_TEXT_OFF = Color3.fromRGB(205, 196, 188)

-- Initialise la boutique : bouton d'ouverture, panneau, lignes d'achat et surveillance.
function ShopController.init(hud: ScreenGui, card: Frame, money: IntValue)
	local shopButton = card:WaitForChild("ShopButton") :: TextButton
	local panel = hud:WaitForChild("ShopPanel") :: Frame
	local closeButton = panel:WaitForChild("CloseButton") :: TextButton
	local content = panel:WaitForChild("Content") :: ScrollingFrame

	local items: { ShopItem } = {}

	-- Fabriques partagées (UiFactory) : mêmes styles et mêmes nœuds que les autres panneaux.
	local nextOrder = UiFactory.orderCounter()

	local function addSection(title: string)
		local order = nextOrder()
		-- Titre doré un peu plus haut que dans les autres panneaux (24 px), comme avant.
		UiFactory.section(content, "Section_" .. title, order, title, 14, 24)
	end

	local function addItem(kind: ItemKind, id: string)
		local order = nextOrder()
		local button = UiFactory.rowButton(content, "Shop_" .. kind .. "_" .. id, order, 56, "")
		table.insert(items, { kind = kind, id = id, button = button })
	end

	-- 1. Construit les lignes de la boutique, dans l'ordre des sections.
	addSection("RECETTES")
	for _, id in Config.RECIPE_IDS do
		addItem("recipe", id)
	end
	addSection("ÉQUIPE")
	for _, kind in EMPLOYEE_KINDS do
		addItem("employee", kind)
	end
	addSection("RESTAURANT")
	for _, id in Config.UPGRADE_IDS do
		addItem("upgrade", id)
	end

	--------------------------------------------------------------------------
	-- Lecture de l'état du joueur (attributs posés par le serveur)
	--------------------------------------------------------------------------

	local function readLevel(attributeName: string): number
		local raw = player:GetAttribute(attributeName)
		if typeof(raw) == "number" and raw >= 0 then
			return math.floor(raw)
		end
		return 0
	end

	-- Vrai quand le joueur a une parcelle prête (OvenLevel >= 1) et que la boutique est ouverte
	-- (elle reste réservée aux anciennes parcelles legacy).
	local function hasPlot(): boolean
		local raw = player:GetAttribute("OvenLevel")
		return typeof(raw) == "number" and raw > 0 and player:GetAttribute("ShopAvailable") ~= false
	end

	local function isRecipeUnlocked(id: string): boolean
		local recipe = Config.Recipes[id]
		if not recipe then
			return false
		end
		if recipe.unlockCost <= 0 then
			return true
		end
		return player:GetAttribute("Recipe_" .. id) == true
	end

	--------------------------------------------------------------------------
	-- Affichage des boutons
	--------------------------------------------------------------------------

	-- Formatage des nombres (partagé avec les autres panneaux).
	local formatDecimal = UiFactory.formatDecimal

	local function refreshRecipeButton(id: string, button: TextButton, available: number, ready: boolean)
		local recipe = Config.Recipes[id]
		if not recipe then
			return
		end
		-- Prix de vente réel au niveau de four actuel (le four augmente la valeur des pizzas).
		local ovenLevel = math.max(1, readLevel("OvenLevel"))
		local salePrice = Config.getOrderPrice(recipe, ovenLevel)
		if isRecipeUnlocked(id) then
			-- Déjà débloquée : rappel de ses caractéristiques.
			button.BackgroundColor3 = COLOR_BUTTON_OWNED
			button.TextColor3 = COLOR_TEXT_ON
			button.Text = string.format(
				"%s · %s — débloquée\n+%s € · %d s · %s",
				recipe.name,
				recipe.rarity,
				Config.formatMoney(salePrice),
				recipe.cookTime,
				recipe.description
			)
		else
			local canAfford = ready and available >= recipe.unlockCost
			button.BackgroundColor3 = if canAfford then COLOR_BUTTON_ON else COLOR_BUTTON_OFF
			button.TextColor3 = if canAfford then COLOR_TEXT_ON else COLOR_TEXT_OFF
			button.Text = string.format(
				"Débloquer %s · %s — %s €\n+%s € · %d s · %s",
				recipe.name,
				recipe.rarity,
				Config.formatMoney(recipe.unlockCost),
				Config.formatMoney(salePrice),
				recipe.cookTime,
				recipe.description
			)
		end
	end

	local function refreshEmployeeButton(
		kind: Config.EmployeeKind,
		button: TextButton,
		available: number,
		ready: boolean
	)
		local def = Config.Employees[kind]
		local level = readLevel("Employee_" .. kind)
		if level >= def.maxLevel then
			button.BackgroundColor3 = COLOR_BUTTON_OWNED
			button.TextColor3 = COLOR_TEXT_ON
			button.Text = string.format("%s niv. %d · niveau max\n%s", def.name, level, def.description)
			return
		end
		local price = Config.getEmployeeUpgradeCost(kind, level)
		local canAfford = ready and available >= price
		button.BackgroundColor3 = if canAfford then COLOR_BUTTON_ON else COLOR_BUTTON_OFF
		button.TextColor3 = if canAfford then COLOR_TEXT_ON else COLOR_TEXT_OFF
		local nextLevel = level + 1
		if level <= 0 then
			button.Text = string.format(
				"Recruter un %s — %s €\n%s\nVitesse %s studs/s · pause %s s",
				def.name,
				Config.formatMoney(price),
				def.description,
				formatDecimal(Config.getEmployeeSpeed(kind, nextLevel)),
				formatDecimal(Config.getEmployeeCooldown(kind, nextLevel))
			)
		else
			button.Text = string.format(
				"%s niv. %d → %d · %s €\n%s\nVitesse %s → %s · pause %s → %s s",
				def.name,
				level,
				nextLevel,
				Config.formatMoney(price),
				def.description,
				formatDecimal(Config.getEmployeeSpeed(kind, level)),
				formatDecimal(Config.getEmployeeSpeed(kind, nextLevel)),
				formatDecimal(Config.getEmployeeCooldown(kind, level)),
				formatDecimal(Config.getEmployeeCooldown(kind, nextLevel))
			)
		end
	end

	-- Impact lisible d'une amélioration du restaurant (affiché sous sa description).
	local function getUpgradeImpact(id: string, level: number): string
		local nextLevel = level + 1
		if id == "ovenSpeed" then
			local before = math.floor((1 - Config.getOvenSpeedFactor(level)) * 100 + 0.5)
			local after = math.floor((1 - Config.getOvenSpeedFactor(nextLevel)) * 100 + 0.5)
			return string.format("Cuisson : −%d %% → −%d %% de temps", before, after)
		elseif id == "terrace" then
			return string.format(
				"Tables : %d → %d · clients max : %d → %d",
				Config.getTerraceTables(level),
				Config.getTerraceTables(nextLevel),
				Config.getMaxCustomers(level),
				Config.getMaxCustomers(nextLevel)
			)
		elseif id == "tips" then
			local before = math.floor((Config.getTipMultiplier(level) - 1) * 100 + 0.5)
			local after = math.floor((Config.getTipMultiplier(nextLevel) - 1) * 100 + 0.5)
			return string.format("Pourboires : +%d %% → +%d %%", before, after)
		end
		return ""
	end

	local function refreshUpgradeButton(id: string, button: TextButton, available: number, ready: boolean)
		local def = Config.getUpgrade(id)
		local attributeName = UPGRADE_ATTRIBUTES[id]
		if not def or not attributeName then
			return
		end
		local level = math.max(1, readLevel(attributeName))
		if level >= def.maxLevel then
			button.BackgroundColor3 = COLOR_BUTTON_OWNED
			button.TextColor3 = COLOR_TEXT_ON
			button.Text = string.format("%s niv. %d · niveau max\n%s", def.name, level, def.description)
			return
		end
		local price = Config.getUpgradeCost(id, level)
		local canAfford = ready and available >= price
		button.BackgroundColor3 = if canAfford then COLOR_BUTTON_ON else COLOR_BUTTON_OFF
		button.TextColor3 = if canAfford then COLOR_TEXT_ON else COLOR_TEXT_OFF
		local impact = getUpgradeImpact(id, level)
		button.Text = string.format(
			"%s niv. %d → %d · %s €\n%s\n%s",
			def.name,
			level,
			level + 1,
			Config.formatMoney(price),
			def.description,
			impact
		)
	end

	local function refreshShop()
		local available = money.Value
		local ready = hasPlot()
		for _, item in items do
			if item.kind == "recipe" then
				refreshRecipeButton(item.id, item.button, available, ready)
			elseif item.kind == "employee" then
				-- item.id vient de EMPLOYEE_KINDS : on vérifie la valeur pour garder le bon type.
				local kind = item.id
				if kind == "chef" or kind == "serveur" then
					refreshEmployeeButton(kind, item.button, available, ready)
				end
			else
				refreshUpgradeButton(item.id, item.button, available, ready)
			end
		end
	end

	--------------------------------------------------------------------------
	-- Annonces après un achat (le serveur a changé un attribut)
	--------------------------------------------------------------------------

	local wasReady = false
	local ignoreUntil = 0
	local lastRecipes: { [string]: boolean } = {}
	local lastEmployees: { [string]: number } = {}
	local lastUpgrades: { [string]: number } = {}

	local function recordAndAnnounce()
		local now = os.clock()
		local ready = hasPlot()
		if ready and not wasReady then
			-- La parcelle vient d'être attribuée : on laisse le serveur poser tous les attributs
			-- avant de comparer (aucune fausse annonce à l'arrivée).
			ignoreUntil = now + 0.5
		end
		wasReady = ready
		local check = ready and now >= ignoreUntil

		-- Recettes débloquées (attributs Recipe_<id>).
		for _, id in Config.RECIPE_IDS do
			local unlocked = player:GetAttribute("Recipe_" .. id) == true
			if check and lastRecipes[id] == false and unlocked then
				AudioController.play("reward")
				NotificationController.showWithTitle(
					string.format("Nouvelle recette : %s !", Config.Recipes[id].name),
					"Les clients peuvent désormais la commander.",
					"reward",
					4
				)
				EffectsController.burstAtPlayer("upgrade")
			end
			lastRecipes[id] = unlocked
		end

		-- Sans parcelle, les niveaux ne sont pas comparés (rien ne peut être acheté).
		if not ready then
			return
		end

		-- Employés : 0 -> 1 = recrutement, au-delà = niveau supérieur.
		for _, kind in EMPLOYEE_KINDS do
			local def = Config.Employees[kind]
			local level = readLevel("Employee_" .. kind)
			local previous = lastEmployees[kind]
			if check and previous ~= nil and level > previous then
				AudioController.play("upgrade")
				EffectsController.burstAtPlayer("upgrade")
				if previous <= 0 then
					NotificationController.showWithTitle(
						string.format("%s recruté !", def.name),
						def.description,
						"success",
						4
					)
				else
					NotificationController.showWithTitle(
						string.format("%s niveau %d !", def.name, level),
						def.description,
						"success",
						4
					)
				end
			end
			lastEmployees[kind] = level
		end

		-- Améliorations du restaurant (le niveau 1 est le niveau de départ, jamais annoncé).
		for _, id in Config.UPGRADE_IDS do
			local def = Config.getUpgrade(id)
			local attributeName = UPGRADE_ATTRIBUTES[id]
			if def and attributeName then
				local level = readLevel(attributeName)
				local previous = lastUpgrades[id]
				if check and previous ~= nil and level > previous and level >= 2 then
					AudioController.play("upgrade")
					EffectsController.burstAtPlayer("upgrade")
					local impactText = if id == "terrace"
						then string.format("+1 table et %d clients max au total.", Config.getMaxCustomers(level))
						elseif id == "ovenSpeed" then "Cuisson accélérée pour toutes les commandes."
						elseif id == "tips" then "Bonus de pourboires augmenté pour chaque client servi."
						else def.description
					NotificationController.showWithTitle(
						string.format("%s niveau %d !", def.name, level),
						impactText,
						"success",
						4
					)
				end
				lastUpgrades[id] = level
			end
		end
	end

	local function onStateChanged()
		recordAndAnnounce()
		refreshShop()
	end

	--------------------------------------------------------------------------
	-- Clics sur les boutons de la boutique
	--------------------------------------------------------------------------

	local function showMissing(missing: number)
		AudioController.play("error")
		if missing > 0 then
			NotificationController.show(
				string.format("Pas assez d'argent : il manque %s €", Config.formatMoney(missing)),
				"error"
			)
		else
			NotificationController.show("Pas assez d'argent", "error")
		end
	end

	-- Message quand la boutique ne peut pas encore servir : chantier en cours ou terminé.
	local function showNoPlotMessage()
		if player:GetAttribute("StartupActive") ~= true then
			return
		end
		local step = player:GetAttribute("StartupStep")
		local total = player:GetAttribute("StartupTotal")
		if typeof(step) == "number" and typeof(total) == "number" and total > 0 and step >= total then
			NotificationController.show(
				"Le restaurant est ouvert ! La boutique arrive dans une prochaine mise à jour.",
				"info"
			)
		else
			NotificationController.show("Termine d'abord le chantier de ta pizzeria.", "info")
		end
	end

	local function onItemClicked(item: ShopItem)
		local button = item.button
		EffectsController.bounce(button)
		AudioController.play("click")

		if item.kind == "recipe" then
			local recipe = Config.Recipes[item.id]
			if not recipe then
				return
			end
			if isRecipeUnlocked(item.id) then
				NotificationController.show(string.format("%s est déjà débloquée.", recipe.name), "info")
				return
			end
			if not hasPlot() then
				showNoPlotMessage()
				return
			end
			if money.Value < recipe.unlockCost then
				showMissing(recipe.unlockCost - money.Value)
				return
			end
			-- Le serveur vérifie le prix et débite : le client envoie seulement l'identifiant.
			RequestUnlock:FireServer("recipe", item.id)
			return
		end

		if item.kind == "employee" then
			local def = Config.getEmployee(item.id)
			if not def then
				return
			end
			local level = readLevel("Employee_" .. item.id)
			if level >= def.maxLevel then
				NotificationController.show(string.format("%s est déjà au niveau maximum.", def.name), "info")
				return
			end
			if not hasPlot() then
				showNoPlotMessage()
				return
			end
			local price = Config.getEmployeeUpgradeCost(item.id, level)
			if money.Value < price then
				showMissing(price - money.Value)
				return
			end
			RequestUnlock:FireServer("employee", item.id)
			return
		end

		-- Amélioration du restaurant (Four rapide, Terrasse, Pourboires) : même message que les autres.
		local def = Config.getUpgrade(item.id)
		local attributeName = UPGRADE_ATTRIBUTES[item.id]
		if not def or not attributeName then
			return
		end
		local level = math.max(1, readLevel(attributeName))
		if level >= def.maxLevel then
			NotificationController.show(string.format("%s est déjà au niveau maximum.", def.name), "info")
			return
		end
		if not hasPlot() then
			showNoPlotMessage()
			return
		end
		local price = Config.getUpgradeCost(item.id, level)
		if money.Value < price then
			showMissing(price - money.Value)
			return
		end
		RequestUpgrade:FireServer(item.id)
	end

	for _, item in items do
		local shopItem = item
		shopItem.button.Activated:Connect(function()
			onItemClicked(shopItem)
		end)
	end

	--------------------------------------------------------------------------
	-- Ouverture / fermeture du panneau
	--------------------------------------------------------------------------

	local function setShopOpen(open: boolean)
		panel.Visible = open
		card.Visible = not open
		if open then
			refreshShop()
		end
	end

	shopButton.Activated:Connect(function()
		EffectsController.bounce(shopButton)
		AudioController.play("click")
		setShopOpen(true)
	end)
	closeButton.Activated:Connect(function()
		AudioController.play("click")
		setShopOpen(false)
	end)

	--------------------------------------------------------------------------
	-- Surveillance de l'état du joueur
	--------------------------------------------------------------------------

	money:GetPropertyChangedSignal("Value"):Connect(refreshShop)
	player:GetAttributeChangedSignal("OvenLevel"):Connect(onStateChanged)
	player:GetAttributeChangedSignal("OvenSpeedLevel"):Connect(onStateChanged)
	player:GetAttributeChangedSignal("TerraceLevel"):Connect(onStateChanged)
	player:GetAttributeChangedSignal("TipsLevel"):Connect(onStateChanged)
	player:GetAttributeChangedSignal("Employee_chef"):Connect(onStateChanged)
	player:GetAttributeChangedSignal("Employee_serveur"):Connect(onStateChanged)
	for _, id in Config.RECIPE_IDS do
		player:GetAttributeChangedSignal("Recipe_" .. id):Connect(onStateChanged)
	end

	-- Premier affichage : on enregistre l'état de départ (sans annonce) puis on rafraîchit.
	onStateChanged()
end

return ShopController

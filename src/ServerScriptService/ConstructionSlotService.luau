--!strict
--[[
	ConstructionSlotService (module serveur)
	Emplacements physiques de construction du terrain vide (refonte holographique) :
	- fabrique une seule fois les modèles « hologramme » (HologramTemplates dans
	  ReplicatedStorage) : modèle 3D fidèle de chaque construction du catalogue, sans prompt
	  ni lumière, que le client clone pour son aperçu (purement visuel) ;
	- pose sur la parcelle les disques lumineux des emplacements non débloqués (SlotPads),
	  avec leurs attributs (identifiant, nom, prix serveur, texte de prix, information) ;
	- reçoit les demandes de déblocage du client (RequestSlotUnlock) : un identifiant
	  d'emplacement seulement, validé (catalogue, propriétaire, distance serveur horizontale
	  et verticale par rapport à l'emplacement) puis transmis à ConstructionService.unlockSlot
	  qui applique toutes les
	  règles (achat unique, prérequis, Prestige, solde, prix serveur).

	Le client ne peut ni fixer un prix ni débloquer quoi que ce soit : il demande, le serveur
	décide. Aucun emplacement déjà débloqué n'est recréé (les SlotPads sont reconstruits à
	chaque déblocage à partir des constructions réellement possédées).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = Shared:WaitForChild("Remotes")

local Config = require(Shared:WaitForChild("Config"))
local HologramRules = require(Shared:WaitForChild("HologramRules"))
local ServerConfig = require(ServerStorage:WaitForChild("ServerConfig"))
local GameState = require(script.Parent:WaitForChild("GameState"))
local NetworkRouter = require(script.Parent:WaitForChild("NetworkRouter"))
local ConstructionBuilder = require(script.Parent:WaitForChild("ConstructionBuilder"))
local ConstructionService = require(script.Parent:WaitForChild("ConstructionService"))

local RequestSlotUnlock = Remotes:WaitForChild("RequestSlotUnlock") :: RemoteEvent

local ConstructionSlotService = {}

local TEMPLATES_NAME = "HologramTemplates"
local PADS_NAME = "SlotPads"
local PAD_COLOR = Color3.fromRGB(36, 208, 255)
local PAD_THICKNESS = 0.12
local started = false

-- Retire d'un modèle destiné à l'aperçu tout ce qui n'est pas purement visuel :
-- invitations, lumières, particules, feux, GUI et scripts.
local function stripNonVisual(root: Instance)
	local toRemove: { Instance } = {}
	for _, descendant in root:GetDescendants() do
		if
			descendant:IsA("ProximityPrompt")
			or descendant:IsA("Light")
			or descendant:IsA("ParticleEmitter")
			or descendant:IsA("Fire")
			or descendant:IsA("Smoke")
			or descendant:IsA("Sparkles")
			or descendant:IsA("BillboardGui")
			or descendant:IsA("SurfaceGui")
			or descendant:IsA("Script")
			or descendant:IsA("LocalScript")
		then
			table.insert(toRemove, descendant)
		end
	end
	for _, instance in toRemove do
		if instance.Parent ~= nil then
			instance:Destroy()
		end
	end
end

-- Fabrique les modèles d'aperçu (un par construction du catalogue) dans ReplicatedStorage.
local function buildTemplates()
	local existing = ReplicatedStorage:FindFirstChild(TEMPLATES_NAME)
	if existing then
		existing:Destroy()
	end
	local templates = Instance.new("Folder")
	templates.Name = TEMPLATES_NAME

	for _, def in Config.Constructions.LIST do
		local scratch = Instance.new("Model")
		scratch.Name = "Scratch"
		scratch.Parent = nil
		local context: ConstructionBuilder.BuildContext = {
			plot = scratch,
			center = Vector3.new(0, 0, 0),
			plotName = "Template",
			ownerName = "",
		}
		local ok, built, reason = pcall(ConstructionBuilder.build, def.id, context)
		if ok and built ~= nil and built.instance ~= nil then
			local model = built.instance :: Model
			if model.Parent ~= nil then
				model.Parent = nil
			end
			stripNonVisual(model)
			-- Pivot à l'origine : le client translate le clone au centre de sa parcelle et le
			-- modèle se pose exactement à l'emplacement de la construction finale.
			model.WorldPivot = CFrame.new()
			model.Name = def.id
			model.Parent = templates
		else
			warn(
				string.format(
					"Emplacement %s : modèle d'aperçu indisponible (%s)",
					def.id,
					tostring(if ok then reason else built)
				)
			)
		end
		scratch:Destroy()
	end

	templates.Parent = ReplicatedStorage
end

-- Crée un disque lumineux plat (non collisionnable, sans contact ni requête) au sol.
local function createPad(data: GameState.PlotData, slot: any, def: any, foundationBuilt: boolean): Part
	local center = { x = data.center.X, y = data.center.Y, z = data.center.Z }
	local pos = Config.ConstructionSlots.getPadPosition(slot, center, foundationBuilt)
	local pad = Instance.new("Part")
	pad.Name = "Pad_" .. slot.id
	pad.Anchored = true
	pad.CanCollide = false
	pad.CanTouch = false
	pad.CanQuery = false
	pad.CastShadow = false
	pad.Massless = true
	pad.Shape = Enum.PartType.Cylinder
	pad.Size = Vector3.new(PAD_THICKNESS, slot.radius * 2, slot.radius * 2)
	pad.CFrame = CFrame.new(pos.x, pos.y + PAD_THICKNESS / 2 + 0.02, pos.z) * CFrame.Angles(0, 0, math.pi / 2)
	pad.Material = Enum.Material.Neon
	pad.Color = PAD_COLOR
	pad.Transparency = 0.35
	pad.TopSurface = Enum.SurfaceType.Smooth
	pad.BottomSurface = Enum.SurfaceType.Smooth
	-- Attributs lus par le client (affichage uniquement) : un seul hologramme visible.
	pad:SetAttribute("SlotId", slot.id)
	pad:SetAttribute("Name", def.name)
	pad:SetAttribute("Price", def.price)
	pad:SetAttribute("PriceText", HologramRules.formatPrice(def.price))
	pad:SetAttribute("Info", def.info)
	pad:SetAttribute("Radius", slot.radius)
	-- Hauteur monde du sol sous l'emplacement (le client vérifie la hauteur du joueur avec).
	pad:SetAttribute("FloorY", pos.y)
	pad:SetAttribute("PlotCenter", data.center)
	return pad
end

-- Reconstruit les emplacements visibles de la parcelle (aucun pour un ancien joueur ou une
-- parcelle legacy). À appeler à la création de la parcelle et après chaque déblocage.
function ConstructionSlotService.refreshPads(data: GameState.PlotData)
	local existing = data.model:FindFirstChild(PADS_NAME)
	if existing then
		existing:Destroy()
	end
	if data.plotKind ~= "startup" or GameState.getStartup(data.owner).legacy == true then
		return
	end
	local owned = GameState.getConstructions(data.owner)
	local foundationBuilt = owned.foundation == true or data.model:FindFirstChild("Foundation") ~= nil
	local pads = Instance.new("Folder")
	pads.Name = PADS_NAME
	for _, slot in Config.ConstructionSlots.SLOTS do
		if owned[slot.id] ~= true then
			local def = Config.Constructions.ById[slot.id]
			if def ~= nil then
				createPad(data, slot, def, foundationBuilt).Parent = pads
			end
		end
	end
	pads.Parent = data.model
end

-- Demande de déblocage envoyée par le client : uniquement l'identifiant de l'emplacement.
local function onRequest(player: Player, id: string)
	local data = GameState.plotsByPlayer[player]
	if data == nil or data.plotKind ~= "startup" then
		return
	end
	local slot = Config.ConstructionSlots.get(id)
	if slot == nil then
		return
	end
	local position = GameState.getCharacterPosition(player)
	if position == nil then
		return
	end
	-- Distance serveur (horizontale + hauteur) entre le personnage et l'emplacement : le
	-- joueur doit marcher sur l'emplacement, pas se tenir sur le toit ou au-dessus.
	local owned = GameState.getConstructions(data.owner)
	local foundationBuilt = owned.foundation == true or data.model:FindFirstChild("Foundation") ~= nil
	local nearEnough = Config.ConstructionSlots.isWithinReach(
		position.X,
		position.Y,
		position.Z,
		slot,
		{ x = data.center.X, y = data.center.Y, z = data.center.Z },
		foundationBuilt
	)
	ConstructionService.unlockSlot(data, id, player, nearEnough)
end

-- Initialise les modèles d'aperçu et enregistre la demande de déblocage (une seule fois).
function ConstructionSlotService.init()
	if started then
		return
	end
	started = true
	buildTemplates()

	NetworkRouter.register({
		name = "RequestSlotUnlock",
		remote = RequestSlotUnlock,
		cooldown = ServerConfig.CONSTRUCTION_ACTION_COOLDOWN,
		lock = "economy",
		validate = function(_player: Player, args: NetworkRouter.Args): { any }?
			local id = NetworkRouter.singleStringArg(args)
			if id == nil then
				return nil
			end
			if Config.Constructions.ById[id] == nil or Config.ConstructionSlots.get(id) == nil then
				return nil
			end
			return { id }
		end,
		handler = function(player: Player, id: any)
			onRequest(player, id :: string)
		end,
	})
end

ConstructionSlotService.PADS_NAME = PADS_NAME
ConstructionSlotService.TEMPLATES_NAME = TEMPLATES_NAME

return ConstructionSlotService

--!strict
--[[
	PlotBuilder.CustomerSpots (module serveur)
	Pose les repères invisibles dont CustomerService a besoin sur chaque parcelle :
	- Entrance (Part, enfant direct de la parcelle) : point d'arrivée devant l'arche d'entrée ;
	- Counter.ServiceSpot (Part, dans le modèle Counter) : place du client au comptoir ;
	- Terrace (Dossier) avec Table1, Table2... : places des clients aux tables de la terrasse.
	Une table ajoutée plus tard (amélioration « Terrasse ») reçoit son repère via addTableSpot.
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent:WaitForChild("Common"))
local Foundation = require(script.Parent:WaitForChild("Foundation"))

local CustomerSpots = {}

local PLOT_TOP = Common.PLOT_TOP

-- Crée un repère invisible, ancré, sans collision, sans contact, ignoré des raycasts et sans ombre.
local function createMarker(parent: Instance, name: string, position: Vector3): Part
	local marker = Instance.new("Part")
	marker.Name = name
	marker.Anchored = true
	marker.CanCollide = false
	marker.CanTouch = false
	marker.CanQuery = false
	marker.CastShadow = false
	marker.Massless = true
	marker.Transparency = 1
	marker.Size = Vector3.new(0.6, 0.6, 0.6)
	marker.CFrame = CFrame.new(position)
	marker.Parent = parent
	return marker
end

-- Ajoute (ou retrouve) le dossier Terrace de la parcelle.
local function getTerraceFolder(plot: Model): Folder
	local existing = plot:FindFirstChild("Terrace")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local terrace = Instance.new("Folder")
	terrace.Name = "Terrace"
	terrace.Parent = plot
	return terrace
end

-- Ajoute le repère d'une table (assise de la chaise sud) dans le dossier Terrace.
-- index est le numéro de la table (DiningTable<index> -> repère Table<index>).
function CustomerSpots.addTableSpot(plot: Model, tableModel: Model, index: number)
	local terrace = getTerraceFolder(plot)
	local markerName = "Table" .. index
	if terrace:FindFirstChild(markerName) then
		return
	end

	local chair = tableModel:FindFirstChild("ChairSouth")
	local cushion = if chair then chair:FindFirstChild("Cushion") else nil
	if not (cushion and cushion:IsA("BasePart")) then
		return
	end

	-- Assise : haut du coussin + la moitié du torse (1 stud) = centre du torse assis.
	local seatTop = cushion.Position.Y + cushion.Size.Y / 2
	local spotPos = Vector3.new(cushion.Position.X, seatTop + 1.0, cushion.Position.Z)
	local marker = createMarker(terrace, markerName, spotPos)
	marker:SetAttribute("Kind", "table")
	marker:SetAttribute("TableName", tableModel.Name)
end

-- Ajoute le passage de porte de la salle d'une parcelle startup ouverte : les clients
-- traversent l'ouverture du mur avant au lieu de viser le comptoir à travers le mur.
-- Idempotent : un passage déjà posé n'est jamais recréé.
function CustomerSpots.addDoorway(plot: Model, center: Vector3): BasePart
	local existing = plot:FindFirstChild("Doorway")
	if existing and existing:IsA("BasePart") then
		return existing
	end
	-- Repère placé dans la salle, sur l'axe de la porte (juste derrière le mur avant) :
	-- le trajet traverse ainsi l'ouverture au centre, loin des montants.
	local doorZ = Foundation.SLAB_OFFSET.Z + Foundation.SLAB_SIZE.Z / 2 - 0.7
	local marker = createMarker(plot, "Doorway", center + Vector3.new(0, PLOT_TOP + 0.5, doorZ))
	marker:SetAttribute("Kind", "doorway")
	return marker
end

-- Ajoute les repères d'accueil des clients sur une parcelle déjà construite.
function CustomerSpots.build(plot: Model, center: Vector3)
	-- 1. Entrée : devant l'arche (les piliers sont à z = 15,3), sur le sol de la rue.
	local entrance = createMarker(plot, "Entrance", center + Vector3.new(0, PLOT_TOP + 0.5, 18.5))
	entrance:SetAttribute("Kind", "entrance")

	-- 2. Comptoir : le client se place devant l'extrémité sud du comptoir, face à lui.
	local counter = plot:FindFirstChild("Counter")
	if counter then
		local top = counter:FindFirstChild("Top")
		if top and top:IsA("BasePart") then
			local spotPos =
				Vector3.new(top.Position.X, center.Y + PLOT_TOP + 2.8, top.Position.Z + top.Size.Z / 2 + 1.2)
			local marker = createMarker(counter, "ServiceSpot", spotPos)
			marker:SetAttribute("Kind", "counter")
		end
	end

	-- 3. Terrasse : un repère par table déjà construite, à la place de la chaise sud (côté allée).
	local terrace = getTerraceFolder(plot)
	terrace:ClearAllChildren()

	local tables: { Model } = {}
	for _, child in plot:GetChildren() do
		if child:IsA("Model") and string.sub(child.Name, 1, 11) == "DiningTable" then
			table.insert(tables, child)
		end
	end
	table.sort(tables, function(a: Model, b: Model)
		return a.Name < b.Name
	end)

	for index, tableModel in tables do
		CustomerSpots.addTableSpot(plot, tableModel, index)
	end
end

return CustomerSpots

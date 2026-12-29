--!strict
--[[
	PlotBuilder.CustomerSpots (module serveur)
	Pose les repères invisibles dont CustomerService a besoin sur chaque parcelle :
	- Entrance (Part, enfant direct de la parcelle) : point d'arrivée devant l'arche d'entrée ;
	- Counter.ServiceSpot (Part, dans le modèle Counter) : place du client au comptoir ;
	- TableSpots (Dossier) avec Table1, Table2... : places des clients aux tables (nom distinct
	  du modèle de construction « Terrace »). Une table ajoutée plus tard (amélioration
	  « Terrasse ») reçoit son repère via addTableSpot.
	Ne décide de rien : aucun gameplay ici.
]]

local Common = require(script.Parent:WaitForChild("Common"))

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

-- Ajoute (ou retrouve) le dossier TableSpots de la parcelle (jamais nommé « Terrace » pour
-- ne pas entrer en collision avec le modèle de construction « Terrace »).
local function getTableSpotsFolder(plot: Model): Folder
	local existing = plot:FindFirstChild("TableSpots")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "TableSpots"
	folder.Parent = plot
	return folder
end

-- Ajoute le repère d'une table (assise de la chaise sud) dans le dossier TableSpots.
-- index est le numéro de la table (DiningTable<index> -> repère Table<index>).
function CustomerSpots.addTableSpot(plot: Model, tableModel: Model, index: number)
	local tableSpots = getTableSpotsFolder(plot)
	local markerName = "Table" .. index
	if tableSpots:FindFirstChild(markerName) then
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
	local marker = createMarker(tableSpots, markerName, spotPos)
	marker:SetAttribute("Kind", "table")
	marker:SetAttribute("TableName", tableModel.Name)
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

	-- 3. Tables : un repère par table déjà construite, à la place de la chaise sud (côté allée).
	local tableSpots = getTableSpotsFolder(plot)
	tableSpots:ClearAllChildren()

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

-- Repères d'accueil d'une parcelle « startup » (refonte holographique) : ajoutés au fur et à
-- mesure des constructions, sans jamais recréer un repère existant.
--   - Doorway (enfant direct de la parcelle) : passage de la porte d'entrée, utilisé par les
--     trajets des clients vers le comptoir et les tables intérieures ;
--   - Counter.ServiceSpot (dans le modèle Counter) : place du client devant le comptoir ;
--   - Entrance (enfant direct de la parcelle) : arrivée des clients devant la parcelle.
-- Renvoie true si un repère a été ajouté ou déplacé.
function CustomerSpots.ensureStartupSpots(plot: Model, center: Vector3, serviceReady: boolean): boolean
	local changed = false

	-- 1. Comptoir : place du client devant l'extrémité sud du comptoir, face à lui.
	local counter = plot:FindFirstChild("Counter")
	if counter then
		local top = counter:FindFirstChild("Top")
		local existing = counter:FindFirstChild("ServiceSpot")
		if top and top:IsA("BasePart") and existing == nil then
			local spotPos =
				Vector3.new(top.Position.X, center.Y + PLOT_TOP + 2.8, top.Position.Z + top.Size.Z / 2 + 1.2)
			local marker = createMarker(counter, "ServiceSpot", spotPos)
			marker:SetAttribute("Kind", "counter")
			changed = true
		end
	end

	-- 2. Passage de la porte : au centre de l'ouverture du mur avant (z = 2,75).
	if plot:FindFirstChild("Walls") ~= nil and plot:FindFirstChild("Doorway") == nil then
		local doorway = createMarker(plot, "Doorway", center + Vector3.new(0, PLOT_TOP + 0.5, 2.95))
		doorway:SetAttribute("Kind", "doorway")
		changed = true
	end

	-- 3. Entrée : seulement quand le service peut ouvrir (aucun client tant que le four, le
	--    comptoir et le présentoir ne sont pas tous construits).
	if serviceReady and plot:FindFirstChild("Entrance") == nil then
		local entrance = createMarker(plot, "Entrance", center + Vector3.new(0, PLOT_TOP + 0.5, 17.2))
		entrance:SetAttribute("Kind", "entrance")
		changed = true
	end

	return changed
end

return CustomerSpots

--!strict
--[[
	Lifecycle (module serveur)
	Registre central des RBXScriptConnection liées à un joueur ou à une parcelle.

	Règle : toute connexion créée pour un joueur (CharacterAdded, ...) ou pour une parcelle
	(invitations du four, du présentoir, des tables sales, ...) est enregistrée ici.
	Elle est déconnectée systématiquement :
	- au départ du joueur (PlayerRemoving -> cleanupPlayer) ;
	- à la destruction d'une parcelle, notamment lors d'un reset de Prestige
	  (destroyPlotRuntime -> cleanupPlot).

	Les connexions globales (Players.PlayerAdded, RemoteEvent.OnServerEvent, BindToClose)
	vivent toute la partie du serveur et ne passent pas par ce module.
]]

local Lifecycle = {}

local connectionsByPlayer: { [Player]: { RBXScriptConnection } } = {}
local connectionsByPlot: { [any]: { RBXScriptConnection } } = {}

-- Déconnecte toutes les connexions d'une liste (sans jamais lever d'erreur).
local function disconnectAll(list: { RBXScriptConnection }?): number
	if not list then
		return 0
	end
	local count = #list
	for _, connection in list do
		if connection.Connected then
			pcall(connection.Disconnect, connection)
		end
	end
	return count
end

-- Ajoute une connexion à la liste d'un joueur.
function Lifecycle.trackPlayer(player: Player, connection: RBXScriptConnection): RBXScriptConnection
	local list = connectionsByPlayer[player]
	if not list then
		list = {}
		connectionsByPlayer[player] = list
	end
	table.insert(list, connection)
	return connection
end

-- Ajoute une connexion à la liste d'une parcelle (clé = table PlotData).
function Lifecycle.trackPlot(plotKey: any, connection: RBXScriptConnection): RBXScriptConnection
	local list = connectionsByPlot[plotKey]
	if not list then
		list = {}
		connectionsByPlot[plotKey] = list
	end
	table.insert(list, connection)
	return connection
end

-- Retire une connexion de la liste d'une parcelle sans la déconnecter
-- (utilisé quand une table sale est nettoyée avant la fin de la parcelle).
function Lifecycle.untrackPlot(plotKey: any, connection: RBXScriptConnection): boolean
	local list = connectionsByPlot[plotKey]
	if not list then
		return false
	end
	local index = table.find(list, connection)
	if not index then
		return false
	end
	table.remove(list, index)
	if #list == 0 then
		connectionsByPlot[plotKey] = nil
	end
	return true
end

-- Déconnecte toutes les connexions d'un joueur (départ, joueur parti pendant le chargement).
function Lifecycle.cleanupPlayer(player: Player): number
	local list = connectionsByPlayer[player]
	connectionsByPlayer[player] = nil
	return disconnectAll(list)
end

-- Déconnecte toutes les connexions d'une parcelle (départ, reset de Prestige, échec de construction).
function Lifecycle.cleanupPlot(plotKey: any): number
	local list = connectionsByPlot[plotKey]
	connectionsByPlot[plotKey] = nil
	return disconnectAll(list)
end

-- Nombre de connexions encore suivies (diagnostic / tests).
function Lifecycle.getPlayerConnectionCount(player: Player): number
	local list = connectionsByPlayer[player]
	return if list then #list else 0
end

function Lifecycle.getPlotConnectionCount(plotKey: any): number
	local list = connectionsByPlot[plotKey]
	return if list then #list else 0
end

return Lifecycle

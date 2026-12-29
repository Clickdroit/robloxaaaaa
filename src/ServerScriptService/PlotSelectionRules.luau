--!strict
--[[
	PlotSelectionRules (module serveur pur, aucune API Roblox)
	Règles pures d'attribution atomique des 8 terrains et de gestion de la file d'attente.
	Utilisé directement par PlotService et PlayerService en production, et testé hors Studio avec Lune.
]]

export type SlotStatus = {
	slot: number,
	available: boolean,
	ownerName: string?,
}

local PlotSelectionRules = {}

-- Vérifie qu'un numéro d'emplacement est un entier valide dans [1..maxPlots].
function PlotSelectionRules.isValidSlot(slot: any, maxPlots: number): boolean
	return type(slot) == "number"
		and slot >= 1
		and slot <= maxPlots
		and math.floor(slot) == slot
end

-- Vrai si la file d'attente est vide ou si `player` est en tête de file.
function PlotSelectionRules.canSelectFromQueue(waitingPlayers: { any }, player: any): boolean
	return #waitingPlayers == 0 or waitingPlayers[1] == player
end

-- Tente d'attribuer atomiquement `slot` à `player` sur une table `playerSlots`.
-- Renvoie (true, "ok") si l'attribution réussit, sinon (false, raison).
function PlotSelectionRules.tryClaimSlot(
	usedSlots: { [number]: boolean },
	playerSlots: { [any]: number },
	player: any,
	slot: number,
	maxPlots: number
): (boolean, string)
	if not PlotSelectionRules.isValidSlot(slot, maxPlots) then
		return false, "invalid_slot"
	end
	if playerSlots[player] ~= nil then
		return false, "already_owns_plot"
	end
	if usedSlots[slot] == true then
		return false, "slot_taken"
	end

	usedSlots[slot] = true
	playerSlots[player] = slot
	return true, "ok"
end

-- Valide toutes les règles serveur de sélection (slot valide, aucun terrain déjà possédé,
-- priorité de file d'attente, disponibilité) et verrouille atomiquement `usedSlots[slot] = true`.
-- Utilisé directement par PlotService dans RequestPlotSelect.
function PlotSelectionRules.validateAndClaim(
	usedSlots: { [number]: boolean },
	plotsByPlayer: { [any]: any },
	waitingPlayers: { any },
	player: any,
	slot: any,
	maxPlots: number
): (boolean, string)
	if not PlotSelectionRules.isValidSlot(slot, maxPlots) then
		return false, "invalid_slot"
	end
	if plotsByPlayer[player] ~= nil then
		return false, "already_owns_plot"
	end
	if not PlotSelectionRules.canSelectFromQueue(waitingPlayers, player) then
		return false, "queue_blocked"
	end
	if usedSlots[slot :: number] == true then
		return false, "slot_taken"
	end

	usedSlots[slot :: number] = true
	return true, "ok"
end

-- Retire `player` de la file d'attente une fois son terrain attribué.
function PlotSelectionRules.finishSelection(waitingPlayers: { any }, player: any)
	local idx = table.find(waitingPlayers, player)
	if idx then
		table.remove(waitingPlayers, idx)
	end
end

-- Libère l'emplacement d'un joueur (sur table `playerSlots`) et renvoie le numéro libéré (ou nil).
function PlotSelectionRules.releaseSlot(
	usedSlots: { [number]: boolean },
	playerSlots: { [any]: number },
	player: any
): number?
	local slot = playerSlots[player]
	if slot == nil then
		return nil
	end
	playerSlots[player] = nil
	usedSlots[slot] = nil
	return slot
end

-- Libère un emplacement de production (`usedSlots[slot] = nil`) après déconnexion
-- et renvoie le premier joueur en attente (ou nil).
function PlotSelectionRules.releasePlotAndGetNext(
	usedSlots: { [number]: boolean },
	waitingPlayers: { any },
	slot: number
): any?
	usedSlots[slot] = nil
	return waitingPlayers[1]
end

-- Construit la liste des états des emplacements pour l'aperçu client.
function PlotSelectionRules.buildSlotStates(
	usedSlots: { [number]: boolean },
	ownerNamesBySlot: { [number]: string },
	maxPlots: number
): { SlotStatus }
	local list: { SlotStatus } = {}
	for slot = 1, maxPlots do
		local taken = usedSlots[slot] == true
		table.insert(list, {
			slot = slot,
			available = not taken,
			ownerName = if taken then ownerNamesBySlot[slot] else nil,
		})
	end
	return list
end

return PlotSelectionRules

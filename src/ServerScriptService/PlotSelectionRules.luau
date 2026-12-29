--!strict
--[[
	PlotSelectionRules (module serveur pur, aucune API Roblox)
	Règles pures d'attribution atomique des 8 terrains et de gestion de la file d'attente.
	Testé hors Studio avec Lune.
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

-- Tente d'attribuer atomiquement `slot` à `player`.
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

-- Libère l'emplacement d'un joueur et renvoie le numéro libéré (ou nil).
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

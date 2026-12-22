--!strict
--[[
	AudioController (module client)
	Gère tous les sons de l'interface et du gameplay au même endroit.
	Pour changer un son (identifiant ou volume), modifie uniquement la table SOUNDS ci-dessous.
	Un identifiant vide ("") désactive le son sans rien casser.
	Les sons sont créés une seule fois puis rejoués (aucun blocage du thread principal).
]]

local SoundService = game:GetService("SoundService")

local AudioController = {}

export type SoundName = "click" | "cashRegister" | "ovenDing" | "upgrade" | "error"

type SoundConfig = {
	id: string, -- identifiant audio Roblox ("rbxassetid://...") ou "" pour désactiver
	volume: number, -- volume entre 0 et 1
}

-- Tous les sons du client : le seul endroit du projet où ils sont définis.
local SOUNDS: { [SoundName]: SoundConfig } = {
	click = { id = "rbxassetid://87437544236708", volume = 0.35 }, -- clic sur un bouton
	cashRegister = { id = "rbxassetid://6658761720", volume = 0.5 }, -- caisse enregistreuse (client servi)
	ovenDing = { id = "rbxassetid://132377870366381", volume = 0.5 }, -- ding quand une pizza est prête
	upgrade = { id = "rbxassetid://112485797063762", volume = 0.55 }, -- achat d'une amélioration
	error = { id = "rbxassetid://91501650514390", volume = 0.4 }, -- action refusée (pas assez d'argent)
}

local sounds: { [string]: Sound } = {}

-- Prépare les objets Sound (à appeler une seule fois au démarrage du client).
function AudioController.init()
	if next(sounds) ~= nil then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "ClientAudio"
	folder.Parent = SoundService

	for name, config in SOUNDS do
		local sound = Instance.new("Sound")
		sound.Name = name
		sound.SoundId = config.id
		sound.Volume = config.volume
		sound.Parent = folder
		sounds[name] = sound
	end
end

-- Joue un son par son nom. Ne fait rien si l'identifiant est vide ou absent.
function AudioController.play(name: SoundName)
	local sound = sounds[name]
	if not sound or sound.SoundId == "" then
		return
	end
	sound.TimePosition = 0
	sound:Play()
end

return AudioController

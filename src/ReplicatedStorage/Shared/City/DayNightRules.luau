--!strict
--[[
	City.DayNightRules
	Logique pure du cycle jour/nuit (aucune API Roblox) :
	- état complet (période, heure, éclairage, niveau des lampadaires et des
	  intérieurs) à un instant `elapsed` du cycle, par interpolation linéaire des
	  images clés de CityConfig.DayNight ;
	- heure lisible à partir de l'époque partagée (synchronisation des joueurs,
	  y compris ceux qui rejoignent une partie en cours) ;
	- point d'extension météo : application d'un modificateur (luminosité, densité
	  d'atmosphère, etc.) sans toucher à l'heure ni à la période.
	Utilisée par DayNightService (serveur) et les tests Lune.
]]

export type State = {
	elapsed: number,
	cycleDuration: number,
	period: string,
	clockTime: number, -- heure normalisée 0..24
	clockRaw: number, -- heure brute (peut dépasser 24 pendant la nuit)
	nightFactor: number,
	lampLevel: number,
	interiorLevel: number,
	brightness: number,
	ambient: { number },
	outdoorAmbient: { number },
	colorShiftTop: { number },
	colorShiftBottom: { number },
	atmosphereDensity: number,
	atmosphereOffset: number,
	atmosphereColor: { number },
	atmosphereDecay: { number },
	atmosphereGlare: number,
	atmosphereHaze: number,
	weatherApplied: boolean,
}

local DayNightRules = {}

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function lerp3(a: { number }, b: { number }, t: number): { number }
	return { lerp(a[1], b[1], t), lerp(a[2], b[2], t), lerp(a[3], b[3], t) }
end

local function clamp3(v: { number }): { number }
	return { math.clamp(v[1], 0, 1), math.clamp(v[2], 0, 1), math.clamp(v[3], 0, 1) }
end

-- Normalise un temps écoulé dans [0, cycleDuration[.
function DayNightRules.wrapElapsed(elapsed: number, cycleDuration: number): number
	local t = elapsed % cycleDuration
	if t < 0 or t ~= t then
		t = 0
	end
	return t
end

-- Heure écoulée depuis une époque partagée (même résultat sur serveur et client).
function DayNightRules.getElapsed(now: number, epoch: number, cycleDuration: number): number
	return DayNightRules.wrapElapsed(now - epoch, cycleDuration)
end

-- Période (morning / day / evening / night) à un instant donné.
function DayNightRules.getPeriod(elapsed: number, config: any): string
	local t = DayNightRules.wrapElapsed(elapsed, config.cycleDuration)
	for _, period in config.periods do
		if t >= period.from and t < period.to then
			return period.id
		end
	end
	return "morning"
end

-- Interpole les champs d'images clés entre deux images voisines.
local function blend(from: any, to: any, t: number)
	return {
		clockRaw = lerp(from.clockTime, to.clockTime, t),
		brightness = lerp(from.brightness, to.brightness, t),
		ambient = lerp3(from.ambient, to.ambient, t),
		outdoorAmbient = lerp3(from.outdoorAmbient, to.outdoorAmbient, t),
		colorShiftTop = lerp3(from.colorShiftTop, to.colorShiftTop, t),
		colorShiftBottom = lerp3(from.colorShiftBottom, to.colorShiftBottom, t),
		atmosphereDensity = lerp(from.atmosphereDensity, to.atmosphereDensity, t),
		atmosphereOffset = lerp(from.atmosphereOffset, to.atmosphereOffset, t),
		atmosphereColor = lerp3(from.atmosphereColor, to.atmosphereColor, t),
		atmosphereDecay = lerp3(from.atmosphereDecay, to.atmosphereDecay, t),
		atmosphereGlare = lerp(from.atmosphereGlare, to.atmosphereGlare, t),
		atmosphereHaze = lerp(from.atmosphereHaze, to.atmosphereHaze, t),
		lampLevel = lerp(from.lampLevel, to.lampLevel, t),
		interiorLevel = lerp(from.interiorLevel, to.interiorLevel, t),
		nightFactor = lerp(from.nightFactor, to.nightFactor, t),
	}
end

-- État complet du cycle à l'instant `elapsed` (secondes depuis le lever du jour).
function DayNightRules.getState(elapsed: number, config: any, weatherModifier: any?): State
	local cycle = config.cycleDuration
	local t = DayNightRules.wrapElapsed(elapsed, cycle)
	local keyframes = config.keyframes
	local first = keyframes[1]
	local last = keyframes[#keyframes]
	local from, to, alpha = last, first, 0
	if t < first.t then
		-- Avant la première image : interpolation depuis la dernière image (boucle).
		local span = (cycle - last.t) + first.t
		from, to = last, first
		alpha = if span > 0 then ((cycle - last.t) + t) / span else 0
	else
		for i = 1, #keyframes - 1 do
			local a = keyframes[i]
			local b = keyframes[i + 1]
			if t >= a.t and t < b.t then
				from, to = a, b
				alpha = (t - a.t) / (b.t - a.t)
				break
			end
		end
		if t >= last.t then
			from, to = last, first
			alpha = 0
		end
	end
	local blended = blend(from, to, alpha)
	local clockRaw = blended.clockRaw
	local state: State = {
		elapsed = t,
		cycleDuration = cycle,
		period = DayNightRules.getPeriod(t, config),
		clockTime = clockRaw % 24,
		clockRaw = clockRaw,
		nightFactor = math.clamp(blended.nightFactor, 0, 1),
		lampLevel = math.clamp(blended.lampLevel, 0, 1),
		interiorLevel = math.clamp(blended.interiorLevel, 0, 1),
		brightness = blended.brightness,
		ambient = blended.ambient,
		outdoorAmbient = blended.outdoorAmbient,
		colorShiftTop = blended.colorShiftTop,
		colorShiftBottom = blended.colorShiftBottom,
		atmosphereDensity = blended.atmosphereDensity,
		atmosphereOffset = blended.atmosphereOffset,
		atmosphereColor = blended.atmosphereColor,
		atmosphereDecay = blended.atmosphereDecay,
		atmosphereGlare = blended.atmosphereGlare,
		atmosphereHaze = blended.atmosphereHaze,
		weatherApplied = false,
	}
	if weatherModifier ~= nil then
		return DayNightRules.applyWeatherModifier(state, weatherModifier, config)
	end
	return state
end

-- Vrai si un lampadaire doit être allumé pour ce niveau (seuil de configuration).
function DayNightRules.isLampOn(level: number, config: any): boolean
	return level > (config.lampThreshold or 0.05)
end

-- Vrai si l'éclairage intérieur doit être actif.
function DayNightRules.isInteriorLit(level: number, config: any): boolean
	return level > (config.lampThreshold or 0.05)
end

-- Normalise et borne un modificateur météo (nil ou champs absents = neutre).
function DayNightRules.sanitizeWeatherModifier(modifier: any?, config: any): any?
	if type(modifier) ~= "table" then
		return nil
	end
	local limits = config.weather or {}
	local function number(name: string, default: number, min: number, max: number): number
		local value = modifier[name]
		if type(value) ~= "number" or value ~= value then
			return default
		end
		return math.clamp(value, min, max)
	end
	return {
		brightnessMultiplier = number(
			"brightnessMultiplier",
			1,
			limits.brightnessMin or 0.2,
			limits.brightnessMax or 1.5
		),
		ambientMultiplier = number("ambientMultiplier", 1, limits.ambientMin or 0.3, limits.ambientMax or 1.5),
		colorMultiplier = number("colorMultiplier", 1, limits.colorMin or 0.4, limits.colorMax or 1.6),
		atmosphereDensityAdd = number("atmosphereDensityAdd", 0, -0.2, limits.densityMax or 0.75),
		hazeAdd = number("hazeAdd", 0, -0.5, limits.hazeMax or 3.0),
		lampBoost = number("lampBoost", 0, 0, limits.lampBoostMax or 0.5),
	}
end

-- Applique un modificateur météo (pluie, brouillard, orage...) à un état du cycle.
-- L'heure, la période et la durée du cycle ne changent jamais : seule la lumière évolue.
function DayNightRules.applyWeatherModifier(state: State, modifier: any?, config: any): State
	local m = DayNightRules.sanitizeWeatherModifier(modifier, config)
	if not m then
		return state
	end
	local limits = config.weather or {}
	local function mul3(v: { number }, factor: number): { number }
		return clamp3({ v[1] * factor, v[2] * factor, v[3] * factor })
	end
	local density = math.clamp(
		state.atmosphereDensity + m.atmosphereDensityAdd,
		limits.densityMin or 0.05,
		limits.densityMax or 0.75
	)
	local haze = math.clamp(state.atmosphereHaze + m.hazeAdd, limits.hazeMin or 0.4, limits.hazeMax or 3.0)
	return {
		elapsed = state.elapsed,
		cycleDuration = state.cycleDuration,
		period = state.period,
		clockTime = state.clockTime,
		clockRaw = state.clockRaw,
		nightFactor = state.nightFactor,
		lampLevel = math.clamp(math.max(state.lampLevel, state.lampLevel + m.lampBoost), 0, 1),
		interiorLevel = state.interiorLevel,
		brightness = state.brightness * m.brightnessMultiplier,
		ambient = mul3(state.ambient, m.ambientMultiplier),
		outdoorAmbient = mul3(state.outdoorAmbient, m.ambientMultiplier),
		colorShiftTop = mul3(state.colorShiftTop, m.colorMultiplier),
		colorShiftBottom = mul3(state.colorShiftBottom, m.colorMultiplier),
		atmosphereDensity = density,
		atmosphereOffset = state.atmosphereOffset,
		atmosphereColor = state.atmosphereColor,
		atmosphereDecay = state.atmosphereDecay,
		atmosphereGlare = state.atmosphereGlare,
		atmosphereHaze = haze,
		weatherApplied = true,
	}
end

-- Signature compacte d'un état (pour ne répliquer que les changements utiles).
function DayNightRules.signature(state: State): string
	return string.format(
		"%.4f|%.4f|%.4f|%.4f|%.4f|%.4f|%.4f",
		state.clockRaw,
		state.brightness,
		state.atmosphereDensity,
		state.atmosphereHaze,
		state.nightFactor,
		state.lampLevel,
		state.interiorLevel
	)
end

return DayNightRules

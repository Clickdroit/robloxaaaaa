--!strict
--[[
	Assertions minimales pour les tests Lune (hors Studio).
]]

local Assert = {}

local function formatValue(value: any, seen: { [any]: boolean }?): string
	local valueType = type(value)
	if valueType == "string" then
		return string.format("%q", value)
	elseif valueType == "number" then
		if value ~= value then
			return "NaN"
		end
		return tostring(value)
	elseif valueType == "table" then
		local visited = seen or {}
		if visited[value] then
			return "{...}"
		end
		visited[value] = true
		local keys: { any } = {}
		for key in value do
			table.insert(keys, key)
		end
		table.sort(keys, function(a: any, b: any): boolean
			if type(a) == type(b) and (type(a) == "string" or type(a) == "number") then
				return a < b
			end
			return tostring(a) < tostring(b)
		end)
		local parts: { string } = {}
		for _, key in keys do
			local keyText = if type(key) == "string" and string.match(key, "^[%a_][%w_]*$") ~= nil
				then key
				else "[" .. formatValue(key, visited) .. "]"
			table.insert(parts, keyText .. " = " .. formatValue(value[key], visited))
		end
		visited[value] = nil
		return "{ " .. table.concat(parts, ", ") .. " }"
	end
	return tostring(value)
end

Assert.formatValue = formatValue

function Assert.equal(actual: any, expected: any, message: string?)
	if actual ~= expected then
		error(
			string.format(
				"%s : attendu %s, obtenu %s",
				message or "égalité",
				formatValue(expected),
				formatValue(actual)
			),
			2
		)
	end
end

function Assert.truthy(value: any, message: string?)
	if not value then
		error(message or "valeur truthy attendue", 2)
	end
end

function Assert.falsy(value: any, message: string?)
	if value then
		error(string.format("%s : attendu faux, obtenu %s", message or "valeur falsy attendue", formatValue(value)), 2)
	end
end

-- Alias lisibles utilisés par les spécifications de la ville (city_world_spec, city_living_spec).
Assert.equals = Assert.equal
Assert.isTrue = Assert.truthy
Assert.isTruthy = Assert.truthy
Assert.isFalse = Assert.falsy
Assert.isFalsy = Assert.falsy

function Assert.isNil(value: any, message: string?)
	if value ~= nil then
		error(string.format("%s : attendu nil, obtenu %s", message or "nil attendu", formatValue(value)), 2)
	end
end

function Assert.finite(value: any, message: string?)
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		error(string.format("%s : nombre fini attendu, obtenu %s", message or "fini", formatValue(value)), 2)
	end
end

function Assert.throws(fn: () -> (), message: string?)
	local ok = pcall(fn)
	if ok then
		error(message or "une erreur était attendue", 2)
	end
end

local function deepEqual(a: any, b: any): boolean
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for key, value in a do
		if not deepEqual(value, b[key]) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

function Assert.deepEqual(actual: any, expected: any, message: string?)
	if not deepEqual(actual, expected) then
		error(
			string.format(
				"%s : attendu %s, obtenu %s",
				message or "égalité profonde",
				formatValue(expected),
				formatValue(actual)
			),
			2
		)
	end
end

return Assert

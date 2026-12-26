--!strict
--[[
	Harnais de test minimal pour Lune (hors Studio) : chaque suite ajoute des cas nommés,
	puis run() exécute chaque cas dans un pcall et affiche les échecs.
]]

export type TestCase = { name: string, fn: () -> () }

export type Harness = {
	tests: { TestCase },
	passed: number,
	failed: number,
	add: (self: Harness, name: string, fn: () -> ()) -> (),
	run: (self: Harness) -> boolean,
}

local Harness = {}

function Harness.new(): Harness
	local self: Harness = {
		tests = {},
		passed = 0,
		failed = 0,
		add = function(harness: Harness, name: string, fn: () -> ())
			table.insert(harness.tests, { name = name, fn = fn })
		end,
		run = function(harness: Harness): boolean
			harness.passed = 0
			harness.failed = 0
			for _, case in harness.tests do
				local ok, err = pcall(case.fn)
				if ok then
					harness.passed += 1
				else
					harness.failed += 1
					print(string.format("  ÉCHEC  %s\n         %s", case.name, tostring(err)))
				end
			end
			print(string.format("  %d réussi(s), %d échec(s)", harness.passed, harness.failed))
			return harness.failed == 0
		end,
	}
	return self
end

return Harness

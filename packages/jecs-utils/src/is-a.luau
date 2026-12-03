local jecs = require(script.Parent.Parent.jecs)
local NONE = nil :: any

local is_a = {
	is_a = NONE :: jecs.Entity,
}

function is_a.world(world: jecs.World)
	local relation = world:entity()
	is_a.is_a = relation

	-- if `goal` is `from` or one of its bases
	local function reaches(from: jecs.Entity, goal: jecs.Entity, seen: { [jecs.Entity]: true }): boolean
		if from == goal then
			return true
		end
		seen[from] = true

		local index = 0
		local base = world:target(from, relation, index)
		while base do
			if not seen[base] and reaches(base, goal, seen) then
				return true
			end
			index += 1
			base = world:target(from, relation, index)
		end
		return false
	end

	-- what to disconnect when a rule is removed, by component and pair
	local rules: { [jecs.Entity]: { [any]: { () -> () } } } = {}

	world:added(relation, function(component, id)
		local second = jecs.pair_second(world, id)
		if reaches(second, component, {}) then
			-- the rule is there already, a cycle would copy without end
			world:remove(component, id)
			error("circular isA inheritance")
		end

		local is_tag = jecs.is_tag(world, second)

		local function copy(entity, changed, value)
			if changed ~= component then
				return -- a pair with it
			elseif is_tag then
				world:add(entity, second)
			else
				world:set(entity, second, value)
			end
		end

		local connections = {
			world:added(component, copy),
			world:removed(component, function(entity, removed, deleting)
				-- a deleted entity loses the base anyway, removing it here would report that twice
				if removed == component and not deleting then
					world:remove(entity, second)
				end
			end),
		}

		if not is_tag then
			table.insert(connections, world:changed(component :: any, copy))
		end

		rules[component] = rules[component] or {}
		rules[component][id] = connections
	end)

	world:removed(relation, function(component, id)
		local connections = rules[component] and rules[component][id]
		if not connections then
			return
		end

		rules[component][id] = nil
		if next(rules[component]) == nil then
			rules[component] = nil
		end
		for _, disconnect in connections do
			disconnect()
		end
	end)
end

return is_a

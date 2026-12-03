local jecs = require(script.Parent.Parent.jecs)
local NONE = nil :: any

local is_a = {
	is_a = NONE :: jecs.Entity,
}

function is_a.world(world: jecs.World)
	is_a.is_a = world:entity()

	-- what to disconnect when a rule is removed, by component and pair
	local rules: { [jecs.Entity]: { [any]: { () -> () } } } = {}

	world:added(is_a.is_a, function(component, id)
		local second = jecs.pair_second(world, id)
		assert(second ~= component, "circular isA inheritance")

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
			world:removed(component, function(entity, removed)
				if removed == component then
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

	world:removed(is_a.is_a, function(component, id)
		local connections = rules[component] and rules[component][id]
		if not connections then
			return
		end

		rules[component][id] = nil
		for _, disconnect in connections do
			disconnect()
		end
	end)
end

return is_a

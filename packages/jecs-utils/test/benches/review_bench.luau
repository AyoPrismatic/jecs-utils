--!nocheck
-- A/B bench, medians: BASE=<directory with another copy of src> vs src. From packages/jecs-utils:
-- `BASE=<dir> lune run test/benches/review_bench [case filter]`.

local process = require("@lune/process")
local H = require("../harness")
local function load(dir)
	local packages = H.tree("Packages", "Packages")
	return { utils = H.require(H.tree(dir, "jecs-utils", packages)), jecs = H.require(packages.jecs) }
end
local base, now = load(process.env.BASE or "src"), load("src")

local function world_with(impl, n)
	local world = impl.jecs.world()
	local A, B, T = world:component(), world:component(), world:entity()
	local entities = {}
	for i = 1, n do
		local e = world:entity()
		world:set(e, A, i)
		world:set(e, B, i)
		entities[i] = e
	end
	return { world = world, A = A, B = B, T = T, entities = entities }
end
local function none() end

local function collector(impl)
	local fire
	local events = impl.utils.collect(function(fn)
		fire = fn
	end)
	return { fire = fire, events = events }
end

H.bench(base, now, {
	{
		"monitor with a tag: add and remove x20000",
		function(impl)
			local w = world_with(impl, 1000)
			w.monitor = impl.utils.monitor(w.world:query(w.A):with(w.T)).added(none).removed(none)
			return w
		end,
		function(_, w)
			for _ = 1, 10 do
				for _, e in w.entities do
					w.world:add(e, w.T)
				end
				for _, e in w.entities do
					w.world:remove(e, w.T)
				end
			end
		end,
	},
	{
		"monitor without a tag: add and remove x20000",
		function(impl)
			local w = world_with(impl, 1000)
			w.monitor = impl.utils.monitor(w.world:query(w.A):without(w.T)).added(none).removed(none)
			return w
		end,
		function(_, w)
			for _ = 1, 10 do
				for _, e in w.entities do
					w.world:add(e, w.T)
				end
				for _, e in w.entities do
					w.world:remove(e, w.T)
				end
			end
		end,
	},
	{
		"query_changed: set x20000",
		function(impl)
			local w = world_with(impl, 1000)
			w.changed = impl.utils.query_changed(w.world:query(w.A, w.B))
			return w
		end,
		function(_, w)
			for i = 1, 20 do
				for _, e in w.entities do
					w.world:set(e, w.A, i)
				end
				for _ in w.changed.iter() do
				end
			end
		end,
	},
	{
		"query_first with a predicate, 20000 entities",
		function(impl)
			return world_with(impl, 20000)
		end,
		function(impl, w)
			impl.utils.query_first(w.world:query(w.A, w.B), function(_, a)
				return a == -1
			end)
		end,
	},
	{
		"collect 5000 events",
		collector,
		function(_, state)
			for i = 1, 5000 do
				state.fire(i, "x")
			end
			for _ in state.events do
			end
		end,
	},
	{
		"collect 5000 zero-argument events",
		collector,
		function(_, state)
			for _ = 1, 5000 do
				state.fire()
			end
			for _ in state.events do
			end
		end,
	},
	{
		"collect 5000 single-argument events",
		collector,
		function(_, state)
			for i = 1, 5000 do
				state.fire(i)
			end
			for _ in state.events do
			end
		end,
	},
	{
		"collect 5000 four-argument events",
		collector,
		function(_, state)
			for i = 1, 5000 do
				state.fire(i, nil, false, "x")
			end
			for _ in state.events do
			end
		end,
	},
	{
		"collect 1000 small mixed batches",
		collector,
		function(_, state)
			for i = 1, 1000 do
				state.fire()
				state.fire(i)
				state.fire(i, nil)
				state.fire(i, false, nil)
				for _ in state.events do
				end
			end
		end,
	},
	{
		"monitor setup x200, 2000 archetypes, 1 matches",
		function(impl)
			local w = world_with(impl, 1)
			for _ = 1, 2000 do
				w.world:add(w.world:entity(), w.world:entity())
			end
			return w
		end,
		function(impl, w)
			for _ = 1, 200 do
				impl.utils.monitor(w.world:query(w.A, w.B)).disconnect()
			end
		end,
	},
	{
		"idle drains x20000",
		function(impl)
			local w = world_with(impl, 1)
			w.changed = impl.utils.query_changed(w.world:query(w.A))
			w.monitor = impl.utils.query_monitor(w.world:query(w.A))
			return w
		end,
		function(_, w)
			for _ = 1, 20000 do
				for _ in w.changed.iter() do
				end
				for _ in w.monitor.added() do
				end
			end
		end,
	},
	{
		"query_entities x200 over 200 archetypes",
		function(impl)
			local w = world_with(impl, 0)
			for _ = 1, 200 do
				local tag = w.world:entity()
				for _ = 1, 20 do
					local e = w.world:entity()
					w.world:set(e, w.A, 1)
					w.world:add(e, tag)
				end
			end
			return w
		end,
		function(impl, w)
			local query = w.world:query(w.A):cached()
			for _ = 1, 200 do
				impl.utils.query_entities(query)
			end
		end,
	},
	{
		"query_random 32 archetypes x20000",
		function(impl)
			local w = world_with(impl, 1024)
			for i = 1, 31 do
				local tag = w.world:entity()
				for j = 1, 32 do
					w.world:add(w.entities[(i - 1) * 32 + j], tag)
				end
			end
			return w
		end,
		function(impl, w)
			local query = w.world:query(w.A, w.B):cached()
			for _ = 1, 20000 do
				impl.utils.query_random(query)
			end
		end,
	},
	{
		"query_random x20000",
		function(impl)
			return world_with(impl, 1000)
		end,
		function(impl, w)
			local query = w.world:query(w.A, w.B):cached()
			for _ = 1, 20000 do
				impl.utils.query_random(query)
			end
		end,
	},
}, 11)

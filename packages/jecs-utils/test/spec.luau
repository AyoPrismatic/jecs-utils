--!nocheck
-- Jecs Utils spec. Run from packages/jecs-utils after `wally install`: `lune run test/spec` (optional arg: id
-- filter). Uses the installed ayoprismatic/jecs. There is no upstream suite. Results: test/tests.json.

local H = require("./harness")
local test, known, eq, deepEq, throws = H.test, H.known, H.eq, H.deepEq, H.throws

local packages = H.tree("Packages", "Packages", H.services.ReplicatedStorage)
local utils = H.require(H.tree("src", "jecs-utils", packages))
local jecs = H.require(packages.jecs)
local pair, Wildcard = jecs.pair, jecs.Wildcard

local function sorted(list)
	table.sort(list)
	return list
end
local function collect_all(iterator)
	local list = {}
	for entity in iterator do
		table.insert(list, entity)
	end
	return sorted(list)
end

test("queries/count-entities-first", function()
	local world = jecs.world()
	local A, B, T = world:component(), world:component(), world:entity()
	local made = {}
	for i = 1, 10 do
		local e = world:entity()
		world:set(e, A, i)
		if i > 5 then
			world:set(e, B, i * 10)
		end
		if i == 7 then
			world:add(e, T)
		end
		table.insert(made, e)
	end
	eq(utils.query_count(world:query(A)), 10)
	eq(utils.query_count(world:query(A, B)), 5)
	deepEq(sorted(utils.query_entities(world:query(A))), made)
	local e, a, b = utils.query_first(world:query(A, B):with(T))
	deepEq({ e, a, b }, { made[7], 7, 70 })
	e, a = utils.query_first(world:query(B), function(_, value)
		return value == 80
	end)
	eq(e, made[8])
	eq(
		utils.query_first(world:query(A), function()
			return false
		end),
		nil
	)
end)

test("queries/random", function()
	local world = jecs.world()
	local A, B = world:component(), world:component()
	eq(utils.query_random(world:query(A)), nil)
	local expected, seen = {}, {}
	for i = 1, 6 do
		local e = world:entity()
		world:set(e, A, i)
		if i % 2 == 0 then
			world:set(e, B, -i)
		end
		expected[e] = i
	end
	for _ = 1, 300 do
		local e, a = utils.query_random(world:query(A))
		eq(a, expected[e])
		seen[e] = true
	end
	for e in expected do
		eq(seen[e], true)
	end
	local e, a, b = utils.query_random(world:query(A, B))
	deepEq({ a, b }, { expected[e], -expected[e] })
end)

test("collect", function()
	local signal = H.signal()
	local events = utils.collect(signal)
	H.fire(signal, "a", 1)
	H.fire(signal, "b", 2)
	local seen = {}
	for _, name, n in events do
		table.insert(seen, name .. n)
	end
	deepEq(seen, { "a1", "b2" })
	for _ in events do
		error("empty")
	end
	events.disconnect()
	H.fire(signal, "c", 3)
	for _ in events.iter() do
		error("disconnected")
	end
	for _, name in { "Connect", "connect", "on" } do
		local fire, gone
		local custom = utils.collect({
			[name] = function(_, fn)
				fire = fn
				return function()
					gone = true
				end
			end,
		})
		fire(5)
		for _, value in custom do
			eq(value, 5)
		end
		custom.disconnect()
		eq(gone, true)
	end
end)

test("interval", function()
	local ready = utils.interval(0.01)
	eq(ready(), false)
	local start = os.clock()
	while os.clock() - start < 0.012 do
	end
	eq(ready(), true)
	eq(ready(), false)
end)

test("ref", function()
	local world = jecs.world()
	utils.world(world)
	local made = 0
	local a = utils.ref("a", function()
		made += 1
	end)
	eq(utils.ref("a", function()
		made += 1
	end), a)
	eq(made, 1)
	eq(utils.ref.find("a"), a)
	eq(utils.ref.find("b"), nil)
	local e = world:entity()
	utils.ref.set("b", e)
	eq(utils.ref("b"), e)
	utils.ref.delete("a")
	eq(utils.ref.find("a"), nil)
	eq(utils.ref(nil) ~= utils.ref(nil), true)
end)

test("is-a", function()
	local world = jecs.world()
	utils.world(world)
	local base, derived, tag = world:component(), world:component(), world:entity()
	world:add(derived, pair(utils.is_a, base))
	world:add(derived, pair(utils.IsA, tag))
	local e = world:entity()
	world:set(e, derived, 5)
	eq(world:get(e, base), 5)
	eq(world:has(e, tag), true)
	world:set(e, derived, 6)
	eq(world:get(e, base), 6)
	world:remove(e, derived)
	eq(world:has(e, base), false)
	eq(world:has(e, tag), false)
end)

-- Random changes to a world. After each one, monitor() has to agree with the query, and observer() has to have
-- fired for exactly the entities that match and were changed.
local function world_with(seed)
	local world = jecs.world()
	local ids = {
		A = world:component(),
		B = world:component(),
		T = world:entity(),
		R = world:entity(),
		X = world:entity(),
		Y = world:entity(),
	}
	local x = seed * 7919
	local function rand(n)
		x = (x * 1103515245 + 12345) % 2147483648
		return (x // 65536) % n + 1
	end
	return world, ids, rand
end
local QUERIES = {
	{ "A", function(world, ids)
		return world:query(ids.A)
	end },
	{ "A,B", function(world, ids)
		return world:query(ids.A, ids.B)
	end },
	{ "A with T", function(world, ids)
		return world:query(ids.A):with(ids.T)
	end },
	{ "A without B", function(world, ids)
		return world:query(ids.A):without(ids.B)
	end },
	{ "A without T", function(world, ids)
		return world:query(ids.A):without(ids.T)
	end },
	{ "pair(R,X)", function(world, ids)
		return world:query(pair(ids.R, ids.X))
	end },
	{ "A, pair(R,*)", function(world, ids)
		return world:query(ids.A):with(pair(ids.R, Wildcard))
	end },
	{ "A without pair(R,X)", function(world, ids)
		return world:query(ids.A):without(pair(ids.R, ids.X))
	end },
}
for _, case in QUERIES do
	local define = if case[1] == "A" then test else function(id, fn)
		known(id, "upstream bug: clear and delete call the remove hooks one by one, before the entity moves", fn)
	end
	define(`monitor/fuzz-{case[1]}`, function()
		for seed = 1, 8 do
			local world, ids, rand = world_with(seed)
			local query = case[2](world, ids)
			local inside, log = {}, {}
			local monitor = utils.monitor(query)
				.added(function(e)
					eq(inside[e], nil, `seed {seed}: added twice, {table.concat(log, "; ")}`)
					inside[e] = true
				end)
				.removed(function(e)
					eq(inside[e], true, `seed {seed}: removed but not inside, {table.concat(log, "; ")}`)
					inside[e] = nil
				end)
			local entities = {}
			for step = 1, 60 do
				local kind = rand(12)
				local e = entities[rand(math.max(#entities, 1))]
				local name = "new"
				if kind <= 2 or not e then
					table.insert(entities, world:entity())
				elseif kind <= 4 then
					name = "set A"
					world:set(e, ids.A, step)
				elseif kind == 5 then
					name = "set B"
					world:set(e, ids.B, step)
				elseif kind == 6 then
					name = "add T"
					world:add(e, ids.T)
				elseif kind == 7 then
					name = "add RX"
					world:add(e, pair(ids.R, ids.X))
				elseif kind == 8 then
					name = "add RY"
					world:add(e, pair(ids.R, ids.Y))
				elseif kind <= 10 then
					local id = ({ ids.A, ids.B, ids.T, pair(ids.R, ids.X), pair(ids.R, ids.Y) })[rand(5)]
					name = `remove {id}`
					world:remove(e, id)
				elseif kind == 11 then
					name = "clear"
					world:clear(e)
				else
					name = "delete"
					world:delete(e)
					table.remove(entities, table.find(entities, e))
				end
				table.insert(log, `{name} {e}`)
				local want, have = sorted(utils.query_entities(case[2](world, ids))), {}
				for entity in inside do
					table.insert(have, entity)
				end
				deepEq(sorted(have), want, `seed {seed} step {step}: {table.concat(log, "; ")}`)
			end
			monitor.disconnect()
			local before = {}
			for entity in inside do
				before[entity] = true
			end
			local e = world:entity()
			world:set(e, ids.A, 1)
			world:add(e, pair(ids.R, ids.X))
			eq(inside[e], nil, "disconnected")
		end
	end)
end

test("observer/set-add-remove", function()
	local world, ids = world_with(1)
	local seen = {}
	local observer = utils.observer(world:query(ids.A):with(ids.T):without(ids.B), function(e)
		table.insert(seen, e)
	end)
	local e, f = world:entity(), world:entity()
	world:set(e, ids.A, 1)
	deepEq(seen, {})
	world:add(e, ids.T)
	deepEq(seen, { e })
	world:set(e, ids.A, 2)
	deepEq(seen, { e, e })
	world:set(e, ids.B, 2)
	world:set(e, ids.A, 3)
	deepEq(seen, { e, e })
	world:remove(e, ids.B)
	deepEq(seen, { e, e, e })
	world:set(f, ids.A, 1)
	observer.disconnect()
	world:set(e, ids.A, 4)
	eq(#seen, 3)
end)

test("query-changed-and-monitor", function()
	local world, ids = world_with(1)
	local changed = utils.query_changed(world:query(ids.A))
	local monitor = utils.query_monitor(world:query(ids.A))
	local e, f, g = world:entity(), world:entity(), world:entity()
	for _, entity in { e, f, g } do
		world:set(entity, ids.A, 1)
	end
	world:set(e, ids.A, 2)
	world:remove(f, ids.A)
	eq(changed.empty(), false)
	deepEq(collect_all(changed.iter()), { e, g })
	eq(changed.empty(), true)
	deepEq(collect_all(monitor.added()), { e, g })
	world:delete(e)
	world:remove(g, ids.A)
	world:set(g, ids.A, 5)
	deepEq(collect_all(monitor.removed()), { e })
	deepEq(collect_all(monitor.added()), {})
	deepEq(collect_all(changed.iter()), { g })
	changed.disconnect()
	monitor.disconnect()
end)

-- Bugs -------------------------------------------------------------------------------------------

known("bug/disconnect-keeps-the-others", "upstream bug: the delete observer is searched in the create list", function()
	local world, ids = world_with(1)
	local observable = world.observable
	local first = utils.monitor(world:query(ids.A))
	local second = utils.monitor(world:query(ids.A))
	local list = observable[jecs.ArchetypeDelete][ids.A]
	local kept = list[2]
	first.disconnect()
	eq(list[1], kept)
	second.disconnect()
	eq(#list, 0)
end)

known("bug/random-with-many-components", "upstream bug: from the ninth component on it returns columns", function()
	local world = jecs.world()
	local ids, e = {}, world:entity()
	for i = 1, 11 do
		ids[i] = world:component()
		world:set(e, ids[i], i)
	end
	deepEq({ utils.query_random(world:query(table.unpack(ids))) }, { e, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 })
end)

test("queries/random-with-a-tag", function()
	local world, ids = world_with(1)
	local e = world:entity()
	world:set(e, ids.A, 1)
	world:add(e, ids.T)
	local entity, tag, a = utils.query_random(world:query(ids.T, ids.A))
	eq(entity == e and tag == nil and a == 1, true)
end)

known("bug/first-with-a-predicate-returns-the-values", "upstream bug: a type cast cuts the results to the entity", function()
	local world, ids = world_with(1)
	local e = world:entity()
	world:set(e, ids.A, 1)
	world:set(e, ids.B, 2)
	deepEq({ utils.query_first(world:query(ids.A, ids.B), function()
		return true
	end) }, { e, 1, 2 })
end)

known("bug/first-with-a-missing-value", "upstream bug: values after a nil are cut off", function()
	local world, ids = world_with(1)
	local e = world:entity()
	world:set(e, ids.A, 1)
	world:set(e, ids.B, 2)
	world:add(e, ids.T)
	local seen
	local entity, t, t2, b = utils.query_first(world:query(ids.T, ids.T, ids.B), function(...)
		seen = select("#", ...)
		return true
	end)
	eq(seen, 4)
	eq(entity == e and t == nil and t2 == nil and b == 2, true)
end)

known("bug/collect-nil-arguments-and-subscribe", "upstream bug: nil cuts the rest off, subscribe is in the types but ignored", function()
	local signal = H.signal()
	local events = utils.collect(signal)
	H.fire(signal, nil, nil, nil, 4)
	H.fire(signal, nil)
	local seen = {}
	for _, a, b, c, d in events do
		table.insert(seen, d or "none")
	end
	deepEq(seen, { 4, "none" })
	local fire
	local custom = utils.collect({
		subscribe = function(_, fn)
			fire = fn
		end,
	})
	fire(1)
	local n = 0
	for _ in custom do
		n += 1
	end
	eq(n, 1)
end)

test("monitor/query-without-ids", function()
	local world, ids = world_with(1)
	local seen = {}
	local monitor = utils.monitor(world:query():with(ids.T)).added(function(e)
		table.insert(seen, e)
	end)
	local e = world:entity()
	world:add(e, ids.T)
	deepEq(seen, { e })
	monitor.disconnect()
end)

H.finish("test/tests.json")

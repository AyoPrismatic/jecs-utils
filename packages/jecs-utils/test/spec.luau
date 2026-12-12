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
	test(`monitor/fuzz-{case[1]}`, function()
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

test("bug/disconnect-keeps-the-others", function()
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

test("bug/random-with-many-components", function()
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

test("bug/first-with-a-predicate-returns-the-values", function()
	local world, ids = world_with(1)
	local e = world:entity()
	world:set(e, ids.A, 1)
	world:set(e, ids.B, 2)
	deepEq({ utils.query_first(world:query(ids.A, ids.B), function()
		return true
	end) }, { e, 1, 2 })
end)

test("bug/first-with-a-missing-value", function()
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

test("bug/collect-nil-arguments-and-subscribe", function()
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

-- From the reviews (Opus 5.5, GPT 6.2 Sol) ---------------------------------------------------------

local fuzz = require("./fuzz")
for _, mode in { "plain", "excl", "bulk", "delete", "nested", "all" } do
	test(`bug/monitor-fuzz-{mode}`, function()
		local failures = fuzz(utils, jecs, mode, 60)
		eq(#failures, 0, table.concat(failures, "\n"))
	end)
end

-- "+" and "-" of a monitor, "|" by hand
local function monitored(query)
	local log = {}
	local monitor = utils
		.monitor(query)
		.added(function()
			table.insert(log, "+")
		end)
		.removed(function()
			table.insert(log, "-")
		end)
	return log, monitor
end
local function take(log)
	local copy = table.concat(log, " ")
	table.clear(log)
	return copy
end

test("bug/observer-sees-every-removal", function()
	local world = jecs.world()
	local A, T, count = world:component(), world:entity(), 0
	utils.observer(world:query(A):without(T), function()
		count += 1
	end)
	local e = world:entity()
	world:set(e, A, 1)
	for i = 1, 3 do
		world:add(e, T)
		if i == 2 then
			world:cleanup()
		end
		world:remove(e, T)
	end
	eq(count, 4)
end)

test("bug/exclusive-pairs", function()
	for _, case in
		{
			{ "- +", function(world, A, R)
				return world:query(A):with(pair(R, Wildcard))
			end },
			{ "-", function(world, _, R, X)
				return world:query(pair(R, X))
			end },
			{ "+", function(world, A, R, X)
				return world:query(A):without(pair(R, X))
			end },
		}
	do
		local world = jecs.world()
		local A, R, X, Y = world:component(), world:entity(), world:entity(), world:entity()
		world:add(R, jecs.Exclusive)
		local log = monitored(case[2](world, A, R, X))
		local e = world:entity()
		world:set(e, A, 1)
		world:add(e, pair(R, X))
		take(log)
		world:add(e, pair(R, Y))
		eq(take(log), case[1])
	end
end)

test("bug/other-hooks-change-the-entity", function()
	local world = jecs.world()
	local A, B = world:component(), world:component()
	world:added(A, function(e)
		world:set(e, B, 1)
	end)
	local log = monitored(world:query(A, B))
	world:set(world:entity(), A, 1)
	eq(take(log), "+")

	world = jecs.world()
	A = world:component()
	world:added(A, function(e)
		world:remove(e, A)
	end)
	log = monitored(world:query(A))
	world:set(world:entity(), A, 1)
	eq(take(log), "")

	world = jecs.world()
	A = world:component()
	local seen = 0
	world:changed(A, function(e, _, value)
		if value <= 0 then
			world:delete(e)
		end
	end)
	utils.observer(world:query(A), function()
		seen += 1
	end)
	local e = world:entity()
	world:set(e, A, 1)
	world:set(e, A, 0)
	eq(seen, 1)
end)

test("bug/removed-callback-deletes-another", function()
	local world = jecs.world()
	local A, B, log, child = world:component(), world:component(), {}, {}
	utils.monitor(world:query(A, B)).removed(function(e)
		table.insert(log, e)
		if child[e] then
			world:delete(child[e])
		end
	end)
	local parent, kid = world:entity(), world:entity()
	child[parent] = kid
	for _, e in { parent, kid } do
		world:set(e, A, 1)
		world:set(e, B, 1)
	end
	world:delete(parent)
	deepEq(log, { parent, kid })
end)

test("bug/deleted-relations", function()
	local left = 0
	for seed = 1, 40 do
		local world, _, rand = world_with(seed)
		local R, targets = world:entity(), {}
		for i = 1, 5 do
			targets[i] = world:entity()
		end
		local inside = 0
		utils
			.monitor(world:query(pair(R, Wildcard)))
			.added(function()
				inside += 1
			end)
			.removed(function()
				inside -= 1
			end)
		for _ = 1, 10 do
			local e = world:entity()
			for _ = 1, rand(3) do
				world:add(e, pair(R, targets[rand(5)]))
			end
		end
		world:delete(R)
		eq(inside, 0, `seed {seed}`)
		for _, archetype in world.archetypes do
			for _, id in archetype.types do
				if jecs.IS_PAIR(id) and jecs.ECS_PAIR_FIRST(id) == R then
					left += #archetype.entities
				end
			end
		end
	end
	eq(left, 0)
end)

test("bug/recycled-relations", function()
	local world = jecs.world()
	world:delete(world:entity())
	local R, X, own = world:entity(), world:entity(), 0
	world:added(R, function()
		own += 1
	end)
	local log = monitored(world:query(pair(R, X)))
	local e = world:entity()
	world:add(e, pair(R, X))
	world:remove(e, pair(R, X))
	eq(take(log), "+ -")
	eq(own, 1)
end)

test("bug/wildcard-relations", function()
	local world = jecs.world()
	local R, S, X, Y = world:entity(), world:entity(), world:entity(), world:entity()
	world:add(world:entity(), pair(S, X))
	local seen = 0
	local log, monitor = monitored(world:query(pair(Wildcard, X)))
	utils.observer(world:query(pair(Wildcard, X)), function()
		seen += 1
	end)
	local e = world:entity()
	world:add(e, pair(R, X))
	world:add(e, pair(R, Y))
	world:add(e, pair(S, X))
	world:remove(e, pair(R, X))
	eq(take(log), "+")
	world:remove(e, pair(S, X))
	eq(take(log), "-")
	eq(seen, 2)
	monitor.disconnect()
	monitor.disconnect()
	world:add(e, pair(R, X))
	eq(take(log), "")
end)

test("bug/queries-that-were-used-before", function()
	local world = jecs.world()
	local A, B = world:component(), world:component()
	local query = world:query(A)
	for _ in query do
	end
	local log = monitored(query)
	local e = world:entity()
	world:set(e, A, 1)
	world:set(e, B, 1)
	eq(take(log), "+")
	local other = world:query(B)
	utils.monitor(other)
	world:set(world:entity(), B, 1)
	eq(utils.query_count(other), 2)
end)

test("bug/queries-without-terms", function()
	local world = jecs.world()
	local T = world:entity()
	local log, monitor = monitored(world:query():without(T))
	local observer = utils.observer(world:query(), function() end)
	world:add(world:entity(), T)
	eq(take(log), "")
	monitor.disconnect()
	observer.disconnect()
end)

test("bug/collect-iterators-share-the-queue", function()
	local fire, disconnected = nil, 0
	local events = utils.collect(function(listener)
		fire = listener
		return function()
			disconnected += 1
		end
	end)
	fire(1)
	local one, two = events.iter(), events.iter()
	eq(select(2, one()), 1)
	eq(two(), nil)
	fire(4)
	fire(5)
	local list = {}
	for _, value in events do
		table.insert(list, value)
	end
	deepEq(list, { 4, 5 })
	events.disconnect()
	events.disconnect()
	eq(disconnected, 1)
end)

test("bug/ref-keys-and-dead-entities", function()
	local world = jecs.world()
	utils.world(world)
	local ref = utils.ref
	local e = ref(false)
	eq(ref(false), e)
	eq(ref.find(false), e)
	local named = ref("name")
	world:delete(named)
	eq(ref.find("name"), nil)
	eq(world:contains(ref("name")), true)
	local made = 0
	local outer
	outer = ref("again", function()
		made += 1
		if made == 1 then
			eq(world:contains(ref("again")), true)
		end
	end)
	eq(made, 1)
	eq(ref("again"), outer)
	local failed
	throws(function()
		ref("broken", function(entity)
			failed = entity
			error("boom")
		end)
	end, "boom")
	eq(world:contains(failed), false)
	eq(ref.find("broken"), nil)
end)

test("bug/is-a-rules", function()
	local one, two = jecs.world(), jecs.world()
	utils.world(one)
	local is_a = utils.is_a
	local base, derived = one:component(), one:component()
	utils.world(two)
	one:add(derived, pair(is_a, base))
	local e = one:entity()
	one:set(e, derived, 5)
	eq(one:get(e, base), 5)
	one:add(one:entity(), pair(derived, one:entity()))
	eq(utils.query_count(one:query(base)), 1, "pairs of the component are something else")
	one:remove(e, derived)
	one:remove(derived, pair(is_a, base))
	one:set(e, derived, 6)
	eq(one:has(e, base), false)
	one:add(derived, pair(is_a, base))
	one:set(e, derived, 7)
	eq(one:get(e, base), 7)
end)

-- From the second GPT 6.2 Sol review ----------------------------------------------------------------

test("bug/is-a-cycles", function()
	local world = jecs.world()
	utils.world(world)
	local is_a = utils.is_a
	local A, B, C = world:component(), world:component(), world:component()
	world:add(A, pair(is_a, B))
	world:add(B, pair(is_a, C))
	throws(function()
		world:add(C, pair(is_a, A))
	end, "circular")
	eq(world:has(C, pair(is_a, A)), false)
	throws(function()
		world:add(A, pair(is_a, A))
	end, "circular")
	local e = world:entity()
	world:set(e, A, 1)
	deepEq({ world:get(e, B), world:get(e, C) }, { 1, 1 })
	-- two paths to one base are no cycle
	local D = world:component()
	world:add(A, pair(is_a, D))
	world:add(D, pair(is_a, C))
end)

test("bug/is-a-delete-removes-the-base-once", function()
	for _, base_first in { true, false } do
		local world = jecs.world()
		utils.world(world)
		local first, second = world:component(), world:component()
		local base, derived = if base_first then first else second, if base_first then second else first
		world:add(derived, pair(utils.is_a, base))
		local removed = 0
		world:removed(base, function()
			removed += 1
		end)
		local e = world:entity()
		world:set(e, derived, 1)
		world:delete(e)
		eq(removed, 1, `base first: {base_first}`)
	end
end)

test("bug/observer-ignores-pairs-of-a-plain-id", function()
	local world = jecs.world()
	local A, T = world:component(), world:entity()
	local calls = 0
	utils.observer(world:query(A), function()
		calls += 1
	end)
	local changed = utils.query_changed(world:query(A))
	local e = world:entity()
	world:set(e, A, 1)
	eq(calls, 1)
	eq(#collect_all(changed.iter()), 1)
	world:set(e, pair(A, T), 2)
	world:set(e, pair(A, T), 3)
	eq(calls, 1)
	eq(#collect_all(changed.iter()), 0)
end)

test("bug/collect-old-iterator-takes-no-later-events", function()
	local fire
	local events = utils.collect(function(listener)
		fire = listener
	end)
	fire("a")
	fire("b")
	local old, other = events.iter(), events.iter()
	eq(select(2, other()), "a")
	eq(select(2, other()), "b")
	fire("c")
	eq(old(), nil)
	fire("d")
	eq(old(), nil)
	local list = {}
	for _, value in events do
		table.insert(list, value)
	end
	deepEq(list, { "c", "d" })
end)

test("memory/collect-queue-that-never-empties", function()
	local fire
	local events = utils.collect(function(listener)
		fire = listener
	end)
	-- one collection can leave older garbage behind, the lowest of several is the live size
	local function heap()
		local lowest = math.huge
		for _ = 1, 5 do
			H.collect()
			lowest = math.min(lowest, gcinfo())
		end
		return lowest
	end
	local next_event = 1
	fire(0)
	local before = heap()
	for i = 1, 200000 do
		fire(i)
		local _, value = events.iter()()
		eq(value, next_event - 1)
		next_event += 1
	end
	local grown = heap() - before
	eq(grown < 1024, true, `grew {grown} KiB`)
end)

test("bug/filters-are-fixed-when-attached", function()
	local world = jecs.world()
	local A, B = world:component(), world:entity()
	local query = world:query(A)
	local log, monitor = monitored(query)
	query:without(B)
	local e = world:entity()
	world:set(e, A, 1)
	world:add(e, B)
	eq(take(log), "+")
	local other = world:entity()
	world:add(other, B)
	world:set(other, A, 1)
	eq(take(log), "+")
	monitor.disconnect()
end)

test("bug/no-callbacks-after-disconnect", function()
	local world = jecs.world()
	local A = world:component()
	local late = 0
	local monitor, observer
	world:added(A, function()
		monitor.disconnect()
		observer.disconnect()
	end)
	observer = utils.observer(world:query(A), function()
		late += 1
	end)
	monitor = utils.monitor(world:query(A)).added(function()
		late += 1
	end)
	world:set(world:entity(), A, 1)
	eq(late, 0)
end)

test("memory/disconnected-handles-release-callbacks", function()
	local world = jecs.world()
	local A = world:component()
	local held = {}
	local weak = setmetatable({}, { __mode = "v" })
	do
		local payload_a, payload_b = { "observer" }, { "monitor" }
		weak[1], weak[2] = payload_a, payload_b
		held[1] = utils.observer(world:query(A), function()
			return payload_a
		end)
		held[2] = utils.monitor(world:query(A)).added(function()
			return payload_b
		end)
		held[1].disconnect()
		held[2].disconnect()
	end
	H.collect()
	eq(weak[1], nil, "observer")
	eq(weak[2], nil, "monitor")
end)

test("bug/ref-without-a-key-cleans-up", function()
	local world = jecs.world()
	utils.world(world)
	local made
	throws(function()
		utils.ref(nil, function(entity)
			made = entity
			error("boom")
		end)
	end, "boom")
	eq(world:contains(made), false)
	-- the world can change while the initializer runs
	local other = jecs.world()
	throws(function()
		utils.ref("moved", function(entity)
			made = entity
			utils.world(other)
			error("boom")
		end)
	end, "boom")
	eq(world:contains(made), false)
end)

test("memory/ref-forgets-keys-of-dead-entities", function()
	local world = jecs.world()
	utils.world(world)
	local weak = setmetatable({}, { __mode = "k" })
	do
		local key = {}
		weak[key] = true
		world:delete(utils.ref(key))
		eq(utils.ref.find(key), nil)
	end
	H.collect()
	eq(next(weak), nil)
end)

test("bug/query-first-returns-nil-not-nothing", function()
	local world = jecs.world()
	local A = world:component()
	eq(select("#", utils.query_first(world:query(A))), 1)
	eq(select("#", utils.query_first(world:query())), 1)
	local changed = utils.query_changed(world:query(A))
	eq(changed.iter()(), nil)
	local monitor = utils.query_monitor(world:query(A))
	eq(monitor.added()(), nil)
	eq(monitor.removed()(), nil)
end)

test("bug/collect-queue-grows-and-wraps", function()
	local fire
	local events = utils.collect(function(listener)
		fire = listener
	end)
	-- Mix arities, nils and false across queue wraps.
	local shapes = {
		function() end,
		function(v)
			return v
		end,
		function()
			return nil
		end,
		function(v)
			return v, false
		end,
		function(v)
			return nil, v
		end,
		function(v)
			return v, nil
		end,
		function(v)
			return nil, nil, v
		end,
		function(v)
			return v, nil, false, nil
		end,
	}
	local queued, sent, received = {}, 0, 0
	local function check(got)
		received += 1
		local want = queued[received]
		eq(got.n, want.n + 1, `event {received}: width`)
		eq(got[1], sent - received + 1, `event {received}: index`)
		for i = 1, want.n do
			eq(got[i + 1], want[i], `event {received}: value {i}`)
		end
	end
	for round = 1, 200 do
		for _ = 1, round % 41 do
			sent += 1
			queued[sent] = table.pack(shapes[sent % #shapes + 1]({ sent }))
			fire(table.unpack(queued[sent], 1, queued[sent].n))
		end
		local pull = events.iter()
		for _ = 1, math.min(round % 17, sent - received) do
			check(table.pack(pull()))
		end
	end
	local pull = events.iter()
	while received < sent do
		check(table.pack(pull()))
	end
	local exhausted = table.pack(pull())
	eq(exhausted.n, 1)
	eq(exhausted[1], nil)
end)

test("memory/collect-releases-taken-values", function()
	local fire
	local events = utils.collect(function(listener)
		fire = listener
	end)
	local weak = setmetatable({}, { __mode = "v" })
	local function enqueue()
		local a, b, c, d = {}, {}, {}, {}
		weak[1], weak[2], weak[3], weak[4] = a, b, c, d
		fire(a)
		fire(b, c)
		fire(nil, nil, d)
	end
	enqueue()
	H.collect()
	for i = 1, 4 do
		eq(weak[i] ~= nil, true, `queued value {i}`)
	end
	for _ in events do
	end
	H.collect()
	for i = 1, 4 do
		eq(weak[i], nil, `value {i}`)
	end
end)

test("queries/first-keeps-the-width", function()
	local world = jecs.world()
	local ids = {}
	for i = 1, 6 do
		ids[i] = if i % 2 == 0 then world:entity() else world:component()
	end
	local e = world:entity()
	for i, id in ids do
		if i % 2 == 0 then
			world:add(e, id)
		else
			world:set(e, id, i)
		end
	end
	for width = 0, 6 do
		local query = if width == 0
			then world:query():with(ids[1])
			else world:query(table.unpack(ids, 1, width))
		local seen
		local function accept(...)
			seen = table.pack(...)
			return true
		end
		local result = table.pack(utils.query_first(query, accept))
		eq(seen.n, width + 1, `predicate, width {width}`)
		eq(result.n, width + 1, `result, width {width}`)
		for i = 1, width do
			eq(result[i + 1], if i % 2 == 0 then nil else i)
		end
		eq(result[1], e)
		eq(select("#", utils.query_first(query, function()
			return false
		end)), 1)
	end
end)

test("queries/entities-over-many-archetypes", function()
	local world = jecs.world()
	local A = world:component()
	local made = {}
	for i = 1, 30 do
		local tag = world:entity()
		for _ = 1, i % 3 do
			local e = world:entity()
			world:set(e, A, i)
			world:add(e, tag)
			table.insert(made, e)
		end
	end
	local got = utils.query_entities(world:query(A))
	deepEq(sorted(got), sorted(made))
end)

test("queries/random-cached-row-and-draw-count", function()
	local world = jecs.world()
	local A, tag = world:component(), world:entity()
	local query = world:query(A):cached()
	local first = world:entity()
	world:set(first, A, 1)
	world:remove(first, A)
	eq(#query:archetypes(), 1)
	math.randomseed(42)
	local nextDraw = math.random()
	math.randomseed(42)
	local empty = table.pack(utils.query_random(query))
	eq(empty.n, 1)
	eq(empty[1], nil)
	eq(math.random(), nextDraw)

	local function check()
		local rows = utils.query_entities(query)
		math.randomseed(42)
		local expected = {}
		for i = 1, 64 do
			expected[i] = rows[math.random(1, #rows)]
		end
		math.randomseed(42)
		for _, entity in expected do
			local e, value = utils.query_random(query)
			eq(e, entity)
			eq(value, world:get(entity, A))
		end
	end
	for i = 1, 10 do
		world:set(world:entity(), A, i)
	end
	check()
	world:set(first, A, 11)
	world:add(first, tag)
	check()
end)

H.finish("test/tests.json")

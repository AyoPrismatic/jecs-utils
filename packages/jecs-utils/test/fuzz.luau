--!nocheck
-- Random changes to a world, monitor() has to agree with the query after each of them. Modes: plain, excl (exclusive
-- pairs), bulk, delete (a component or target), nested (other hooks change entities), all. From the Opus 5.5 review.
return function(utils, jecs, MODE, SEEDS)
	local pair, W = jecs.pair, jecs.Wildcard
	local function on(mode)
		return MODE == "all" or MODE == mode
	end

	local QUERIES = {
		{
			"A",
			function(w, i)
				return w:query(i.A)
			end,
		},
		{
			"A,B",
			function(w, i)
				return w:query(i.A, i.B)
			end,
		},
		{
			"A with T",
			function(w, i)
				return w:query(i.A):with(i.T)
			end,
		},
		{
			"A !B",
			function(w, i)
				return w:query(i.A):without(i.B)
			end,
		},
		{
			"B !A",
			function(w, i)
				return w:query(i.B):without(i.A)
			end,
		},
		{
			"A !B,T",
			function(w, i)
				return w:query(i.A):without(i.B, i.T)
			end,
		},
		{
			"(R,X)",
			function(w, i)
				return w:query(pair(i.R, i.X))
			end,
		},
		{
			"A (R,*)",
			function(w, i)
				return w:query(i.A):with(pair(i.R, W))
			end,
		},
		{
			"A !(R,X)",
			function(w, i)
				return w:query(i.A):without(pair(i.R, i.X))
			end,
		},
		{
			"A !(R,*)",
			function(w, i)
				return w:query(i.A):without(pair(i.R, W))
			end,
		},
		{
			"(E,X)",
			function(w, i)
				return w:query(pair(i.E, i.X))
			end,
		},
		{
			"A (E,*)",
			function(w, i)
				return w:query(i.A):with(pair(i.E, W))
			end,
		},
		{
			"A !(E,X)",
			function(w, i)
				return w:query(i.A):without(pair(i.E, i.X))
			end,
		},
		{
			"A !(E,*)",
			function(w, i)
				return w:query(i.A):without(pair(i.E, W))
			end,
		},
		{
			"(*,X)",
			function(w, i)
				return w:query(pair(W, i.X))
			end,
		},
		{
			"A !(*,X)",
			function(w, i)
				return w:query(i.A):without(pair(W, i.X))
			end,
		},
	}
	local failures = {}

	for _, case in QUERIES do
		local bad, first = 0, nil
		for seed = 1, SEEDS do
			local w = jecs.world()
			-- E (exclusive) low or high id order is varied by the seed
			local i = {}
			local order = if seed % 2 == 0
				then { "A", "B", "T", "R", "E", "X", "Y" }
				else { "B", "A", "Y", "X", "E", "R", "T" }
			for _, name in order do
				i[name] = if name == "A" or name == "B" then w:component() else w:entity()
			end
			w:add(i.E, jecs.Exclusive)
			local x = seed * 7919
			local function rand(n)
				x = (x * 1103515245 + 12345) % 2147483648
				return (x // 65536) % n + 1
			end
			local entities = {}
			local dead = {}
			local function alive(e)
				return e and w:contains(e)
			end
			if on("nested") then
				local depth = 0
				w:added(i.A, function(e)
					if depth == 0 and rand(4) == 1 then
						depth += 1
						w:set(e, i.B, 0)
						depth -= 1
					end
				end)
				w:removed(i.A, function(e)
					if depth == 0 and rand(3) == 1 then
						depth += 1
						local other = entities[rand(math.max(#entities, 1))]
						if alive(other) and other ~= e then
							w:remove(other, i.B)
							w:remove(other, i.A)
						end
						depth -= 1
					end
				end)
			end
			local inside, log, problem = {}, {}, nil
			utils
				.monitor(case[2](w, i))
				.added(function(e)
					if inside[e] then
						problem = problem or "added twice"
					end
					inside[e] = true
				end)
				.removed(function(e)
					if not inside[e] then
						problem = problem or "removed, not inside"
					end
					inside[e] = nil
				end)
			local names = { "A", "B", "T" }
			local function id_of()
				local n = rand(if on("excl") then 7 else 5)
				if n <= 3 then
					return i[names[n]], names[n]
				elseif n <= 5 then
					local t = if rand(2) == 1 then "X" else "Y"
					return pair(i.R, i[t]), `R{t}`
				end
				local t = if rand(2) == 1 then "X" else "Y"
				return pair(i.E, i[t]), `E{t}`
			end
			local function check()
				for e in inside do
					if not case[2](w, i):has(e) then
						return "inside but not in the query"
					end
				end
				local q = case[2](w, i)
				for _, e in utils.query_entities(q) do
					if not inside[e] then
						return "in the query but not inside"
					end
				end
				return nil
			end
			local function act(step)
				local kind = rand(14)
				local e = entities[rand(math.max(#entities, 1))]
				if not alive(e) or (kind <= 2 and #entities < 6) then
					local at = table.find(entities, e)
					if at then
						entities[at] = w:entity()
					else
						table.insert(entities, w:entity())
					end
					return
				end
				if kind <= 7 then
					local id, name = id_of()
					table.insert(log, `add {name} {e}`)
					if name == "A" or name == "B" then
						w:set(e, id, step)
					else
						w:add(e, id)
					end
				elseif kind <= 10 then
					local id, name = id_of()
					table.insert(log, `remove {name} {e}`)
					w:remove(e, id)
				elseif kind == 11 then
					table.insert(log, `clear {e}`)
					w:clear(e)
				elseif kind == 12 then
					table.insert(log, `delete {e}`)
					w:delete(e)
				elseif on("bulk") and kind == 13 then
					local ids, values, text = {}, {}, {}
					for k = 1, rand(3) + 1 do
						local id, name = id_of()
						if not table.find(ids, id) then
							table.insert(ids, id)
							table.insert(text, name)
						end
					end
					if rand(2) == 1 then
						table.insert(log, `bulk_insert {table.concat(text, ",")} {e}`)
						jecs.bulk_insert(w, e, ids, values)
					else
						table.insert(log, `bulk_remove {table.concat(text, ",")} {e}`)
						jecs.bulk_remove(w, e, ids)
					end
				elseif rand(4) == 1 then
					table.insert(log, "cleanup")
					w:cleanup()
				end
			end
			local ok, err = pcall(function()
				for step = 1, 60 do
					act(step)
					problem = problem or check()
					if problem then
						return
					end
				end
				if on("delete") then
					local name = ({ "R", "E", "T", "X", "Y" })[rand(5)]
					table.insert(log, `delete component {name}`)
					w:delete(i[name])
					for _, a in w.archetypes do
						for _, id in a.types do
							if
								#a.entities > 0
								and (
									id == i[name]
									or jecs.IS_PAIR(id)
										and (jecs.ECS_PAIR_FIRST(id) == i[name] or jecs.ECS_PAIR_SECOND(id) == i[name])
								)
							then
								problem = problem or "jecs: entity keeps the deleted id"
							end
						end
					end
					problem = problem or check()
				end
			end)
			if not ok and not string.find(tostring(err), "on_remove must not", 1, true) then
				problem = problem or `ERROR {err}`
			end
			if problem then
				bad += 1
				if not first or #log < first.n then
					first =
						{ n = #log, text = `seed {seed}: {problem}: {table.concat(log, "; ", math.max(1, #log - 6))}` }
				end
			end
		end
		if first then
			table.insert(failures, `{case[1]}: {bad} of {SEEDS}, {first.text}`)
		end
	end
	return failures
end

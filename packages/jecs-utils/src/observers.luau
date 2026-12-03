--!strict
local jecs = require(script.Parent.Parent.jecs)
local common = require(script.Parent.common)

type World = jecs.World
type Query<T...> = jecs.Query<T...>

type Id<T = any> = jecs.Id<T>
type Entity = jecs.Entity
type Archetype = jecs.Archetype

export type Iter<T...> = (Observer<T...>) -> () -> (jecs.Entity, T...)

export type Observer<T...> = {
	disconnect: () -> (),
}

export type Monitor<T...> = {
	disconnect: () -> (),
	added: ((jecs.Entity, boolean?) -> ()) -> Monitor<T...>,
	removed: ((jecs.Entity, boolean?) -> ()) -> Monitor<T...>,
}

type QueryInner = jecs.Query<...any> & jecs.QueryInner

local ENTITY_MASK = jecs.ECS_ENTITY_MASK
local IS_PAIR, PAIR_FIRST, PAIR_SECOND = jecs.IS_PAIR, jecs.ECS_PAIR_FIRST, jecs.ECS_PAIR_SECOND
local Wildcard = jecs.Wildcard

--- The filters of a query as they are now. Changing the query later does not change what is watched.
local function snapshot(query: any): any
	local ids = table.clone(query.ids)
	return {
		world = query.world,
		ids = ids,
		filter_with = table.clone(query.filter_with or ids),
		filter_without = table.clone(query.filter_without or {}),
	}
end

local function nothing() end

--- Returns the ids of the archetypes which match. Queries remember the archetypes of their first use, so this
--- looks at those that have the rarest of the components now.
local function get_matching_archetypes(world: jecs.World, query: any)
	local archetypes: { [any]: true } = {}

	local component_index = world.component_index :: any
	local rarest: any
	for _, term in query.filter_with do
		local record = component_index[term]
		if not record then
			rarest = nil
			break
		elseif not rarest or record.size < rarest.size then
			rarest = record
		end
	end

	if rarest then
		local all = world.archetypes :: any
		for id in rarest.records do
			if jecs.query_match(query, all[id]) then
				archetypes[id] = true
			end
		end
	end

	local function on_create_callback(archetype: jecs.Archetype)
		archetypes[archetype.id] = true
	end

	local function on_delete_callback(archetype: jecs.Archetype)
		archetypes[archetype.id] = nil
	end

	local disconnect = common.observe_archetypes(world, query, on_create_callback, on_delete_callback)
	return archetypes, disconnect
end

--- Calls connect with the components whose hooks are called for a term. For pair(Wildcard, target) these are all
--- relations that are used with the target, now or later.
local function each_component(world: jecs.World, term: Id, connect: (component: Entity) -> ()): (() -> ())?
	if not IS_PAIR(term) then
		connect(term :: any)
		return nil
	elseif PAIR_FIRST(term) ~= Wildcard then
		-- with its generation, hooks of a recycled relation belong to that
		connect(jecs.pair_first(world, term :: any) :: any)
		return nil
	end

	local target = PAIR_SECOND(term)
	local function visit(archetype: jecs.Archetype)
		for _, id in archetype.types do
			if IS_PAIR(id) and PAIR_SECOND(id) == target then
				connect(jecs.pair_first(world, id :: any) :: any)
			end
		end
	end

	-- first, connecting can already make an archetype
	local disconnect = common.observe_archetypes(world, { filter_with = { term } } :: any, visit, nothing)

	local record = (world.component_index :: any)[term]
	if record then
		for id in table.clone(record.records) do
			local archetype = (world.archetypes :: any)[id]
			if archetype then
				visit(archetype)
			end
		end
	end

	return disconnect
end

local function is_wildcard(term: Id): boolean
	return IS_PAIR(term) and (PAIR_FIRST(term) == Wildcard or PAIR_SECOND(term) == Wildcard)
end

--- Tells if an entity matches a query without the ids that are being removed from it.
--- world:clear() and world:delete() call the remove hooks of all components one after the other, and only
--- move the entity afterwards. Until then its archetype still says that it has the removed components.
local function removals(world: jecs.World, with: { Id }, without: { Id })
	local sparse = world.entity_index.sparse_array
	-- the entity of the last removal, its archetype then, and the id or ids that were removed from it since
	local last: Entity?, last_source: jecs.Archetype?, last_ids: (Id | { Id })?
	-- the same for entities whose removal was interrupted by another one
	local paused: { [Entity]: { source: jecs.Archetype, ids: Id | { Id } } } = {}
	local count, limit = 0, 64

	-- if entities of an archetype match without one of its ids
	local without_one: { [jecs.Archetype]: { [Id]: boolean } } = setmetatable({}, { __mode = "k" }) :: any

	local function has(archetype: jecs.Archetype, ids: { Id }, term: Id): boolean
		if not archetype.columns_map[term] then
			return false
		elseif not is_wildcard(term) then
			return table.find(ids, term) == nil
		end

		local first, second = PAIR_FIRST(term), PAIR_SECOND(term)
		for _, id in archetype.types do
			if
				IS_PAIR(id)
				and (first == Wildcard or PAIR_FIRST(id) == first)
				and (second == Wildcard or PAIR_SECOND(id) == second)
				and not table.find(ids, id)
			then
				return true
			end
		end
		return false
	end

	local function matches(archetype: jecs.Archetype, ids: { Id }): boolean
		for _, term in with do
			if not has(archetype, ids, term) then
				return false
			end
		end
		for _, term in without do
			if has(archetype, ids, term) then
				return false
			end
		end
		return true
	end

	local function pause()
		local entity = last :: Entity
		local r = sparse[entity % ENTITY_MASK]
		if not r or r.archetype ~= last_source then
			return -- its removal is over
		end

		if count >= limit then
			for other, state in paused do
				local record = sparse[other % ENTITY_MASK]
				if not record or record.archetype ~= state.source then
					paused[other] = nil
					count -= 1
				end
			end
			limit = math.max(64, count * 2)
		end
		paused[entity] = { source = last_source :: any, ids = last_ids :: any }
		count += 1
	end

	local function forget(entity: Entity)
		if last == entity then
			last = nil
		elseif count > 0 and paused[entity] then
			paused[entity] = nil
			count -= 1
		end
	end

	--- Returns if it matches after the removal of this id, and if it did before in an unfinished clear()
	local function remove(entity: Entity, id: Id): (boolean, boolean?)
		local archetype = sparse[entity % ENTITY_MASK].archetype

		if last ~= entity then
			if last then
				pause()
			end
			last, last_source = entity, nil

			local state = if count > 0 then paused[entity] else nil
			if state then
				last_source, last_ids = state.source, state.ids
				paused[entity] = nil
				count -= 1
			end
		end

		if last_source == archetype then
			local ids = last_ids :: any
			if type(ids) ~= "table" then
				ids = { ids }
				last_ids = ids
			end

			local before = matches(archetype, ids)
			table.insert(ids, id)
			return matches(archetype, ids), before
		end

		last_source, last_ids = archetype, id

		local results = without_one[archetype]
		if not results then
			results = {}
			without_one[archetype] = results
		end
		local after = results[id]
		if after == nil then
			after = matches(archetype, { id })
			results[id] = after
		end
		return after, nil
	end

	return remove, forget
end

local function observers_new<T...>(query: Query<T...>, callback: (jecs.Entity, boolean?) -> ()): Observer<T...>
	local filters = snapshot(query)
	local world: World = filters.world

	local terms: { Id } = filters.ids
	local with: { Id } = filters.filter_with
	local without: { Id } = filters.filter_without

	if #with == 0 then -- jecs matches nothing
		return { disconnect = nothing }
	end

	local archetypes, disconnect_archetypes = get_matching_archetypes(world, filters)
	local entity_index = world.entity_index
	local sparse, dense = entity_index.sparse_array, entity_index.dense_array

	-- nil after disconnect, a dispatch that is running still calls the listeners
	local active: typeof(callback)? = callback
	callback = nil :: any

	local function emplaced(entity: jecs.Entity)
		local r = sparse[entity % ENTITY_MASK]

		-- another hook can have deleted it
		if active and archetypes[r.archetype.id] and dense[r.dense] == entity then
			active(entity)
		end
	end

	local cleanup = {}

	local function connect(terms: { Id }, signal: "added" | "changed")
		for _, term in terms do
			-- the hooks of a component are also called for pairs with it
			local listener: any
			if IS_PAIR(term) and PAIR_FIRST(term) == Wildcard then
				local target = PAIR_SECOND(term)
				listener = function(entity, id)
					if IS_PAIR(id) and PAIR_SECOND(id) == target then
						emplaced(entity)
					end
				end
			elseif IS_PAIR(term) and PAIR_SECOND(term) == Wildcard then
				listener = function(entity, id)
					if IS_PAIR(id) then
						emplaced(entity)
					end
				end
			else
				listener = function(entity, id)
					if id == term then
						emplaced(entity)
					end
				end
			end

			local connected = {}
			local disconnect = each_component(world, term, function(component)
				if not connected[component] then
					connected[component] = true
					table.insert(cleanup, (world :: any)[signal](world, component, listener))
				end
			end)
			if disconnect then
				table.insert(cleanup, disconnect)
			end
		end
	end

	connect(terms, "changed")
	connect(with, "added")

	if #without > 0 then
		local remove, forget = removals(world, with, without)

		local function removed(entity, id, deleting)
			if deleting then
				forget(entity)
				return
			end
			local after, before = remove(entity, id)
			if before == nil then
				before = archetypes[sparse[entity % ENTITY_MASK].archetype.id]
			end
			if active and after and not before then
				active(entity, deleting)
			end
		end

		local connected = {}
		for _, term in without do
			local disconnect = each_component(world, term, function(component)
				if not connected[component] then
					connected[component] = true
					table.insert(cleanup, world:removed(component, removed))
					table.insert(cleanup, world:added(component, forget))
				end
			end)
			if disconnect then
				table.insert(cleanup, disconnect)
			end
		end
	end

	local function disconnect()
		active = nil
		table.clear(archetypes)
		disconnect_archetypes()

		for _, disconnect in cleanup do
			disconnect()
		end
		table.clear(cleanup)
	end

	local observer = {
		disconnect = disconnect,
	}

	return observer
end

local function monitors_new<T...>(query: Query<T...>): Monitor<T...>
	local filters = snapshot(query)
	local world: World = filters.world
	local with: { Id } = filters.filter_with
	local without: { Id } = filters.filter_without

	local callback_added: ((jecs.Entity, boolean?) -> ())?
	local callback_removed: ((jecs.Entity, boolean?) -> ())?

	local monitor = {} :: Monitor<T...>

	function monitor.added(callback)
		callback_added = callback
		return monitor
	end

	function monitor.removed(callback)
		callback_removed = callback
		return monitor
	end

	if #with == 0 then -- jecs matches nothing
		monitor.disconnect = nothing
		return monitor
	end

	local archetypes, disconnect_archetypes = get_matching_archetypes(world, filters)
	local entity_index = world.entity_index
	local sparse, dense = entity_index.sparse_array, entity_index.dense_array

	-- the entities that were reported last as added. the archetypes alone don't tell, other hooks can change an
	-- entity again before this one is called
	local inside: { [Entity]: true } = {}
	for id in archetypes do
		for _, entity in (world.archetypes :: any)[id].entities do
			inside[entity] = true
		end
	end

	local function enter(entity: Entity)
		if not inside[entity] then
			inside[entity] = true
			if callback_added then
				callback_added(entity)
			end
		end
	end

	local function leave(entity: Entity, deleting: boolean?)
		if inside[entity] then
			inside[entity] = nil
			if callback_removed then
				callback_removed(entity, deleting)
			end
		end
	end

	-- without exclusions and wildcards, an entity leaves with any of the terms
	local needed: { [Id]: true }? = if #without == 0 then {} else nil
	for _, term in with do
		if is_wildcard(term) then
			needed = nil
		elseif needed then
			needed[term] = true
		end
	end

	local added: (entity: Entity) -> ()
	local removed: (entity: Entity, id: Id, deleting: boolean?) -> ()

	if needed then
		function added(entity)
			local r = sparse[entity % ENTITY_MASK]
			if archetypes[r.archetype.id] and dense[r.dense] == entity then
				enter(entity)
			elseif inside[entity] then
				leave(entity)
			end
		end

		function removed(entity, id, deleting)
			if needed[id] then
				leave(entity, deleting)
			end
		end
	else
		local remove, forget = removals(world, with, without)

		function added(entity)
			forget(entity)
			local r = sparse[entity % ENTITY_MASK]
			if archetypes[r.archetype.id] and dense[r.dense] == entity then
				enter(entity)
			elseif inside[entity] then
				leave(entity)
			end
		end

		function removed(entity, id, deleting)
			if deleting then
				forget(entity)
				leave(entity, deleting)
				return
			end

			if remove(entity, id) then
				enter(entity)
			else
				leave(entity)
			end
		end
	end

	local cleanup = {}
	local connected = {}

	local function connect(terms: { Id })
		for _, term in terms do
			local disconnect = each_component(world, term, function(component)
				if not connected[component] then
					connected[component] = true
					table.insert(cleanup, world:added(component, added :: any))
					table.insert(cleanup, world:removed(component, removed :: any))
				end
			end)
			if disconnect then
				table.insert(cleanup, disconnect)
			end
		end
	end

	connect(with)
	connect(without)

	function monitor.disconnect()
		-- a dispatch that is running still calls the listeners, and a held handle must not keep the callbacks
		callback_added, callback_removed = nil, nil
		table.clear(inside)
		table.clear(archetypes)
		disconnect_archetypes()
		for _, disconnect in cleanup do
			disconnect()
		end
		table.clear(cleanup)
	end

	return monitor
end

return {
	monitor = monitors_new,
	observer = observers_new,
}

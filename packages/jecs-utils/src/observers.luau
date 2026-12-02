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

local function get_matching_archetypes(world: jecs.World, query: jecs.Query<...any>)
	local archetypes = {}

	for _, archetype in query:archetypes() do
		archetypes[archetype.id] = true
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

--- Tells if an entity enters or leaves the archetypes, from the hooks of the terms.
--- world:clear() and world:delete() call the remove hooks of all components one after the other, and only
--- move the entity afterwards. Until then its archetype still says that it has the removed components.
local function transitions(world: jecs.World, archetypes: { [any]: true })
	-- the entity whose remove hooks ran last, its archetype then, and the one without the removed components
	local leaving: jecs.Entity?
	local leaving_src: jecs.Archetype?
	local leaving_dst: jecs.Archetype?

	-- the last add: a bulk insert calls the hook of every component with the same two archetypes
	local added: jecs.Entity?
	local added_src: jecs.Archetype?
	local added_dst: jecs.Archetype?

	local function on_added(entity: jecs.Entity, src: jecs.Archetype): (boolean, boolean)
		leaving = nil

		local r = jecs.record(world, entity)
		local dst = r and r.archetype
		if not dst then
			return false, false
		end

		if added == entity and added_src == src and added_dst == dst then
			return false, false
		end
		added, added_src, added_dst = entity, src, dst

		return archetypes[src.id] == true, archetypes[dst.id] == true
	end

	local function on_removed(entity: jecs.Entity, id: jecs.Id<any>, deleting: boolean?): (boolean, boolean)
		added = nil

		local r = jecs.record(world, entity)
		local src = r and r.archetype
		if not src then
			return true, false
		end

		if leaving ~= entity or leaving_src ~= src then
			leaving, leaving_src, leaving_dst = entity, src, src
		end

		local before = leaving_dst :: jecs.Archetype
		local after = if deleting then world.ROOT_ARCHETYPE else jecs.archetype_traverse_remove(world, id, before)
		leaving_dst = after

		-- a deleted entity is nowhere, also if a query matches the root archetype
		return archetypes[before.id] == true and (not deleting or before ~= world.ROOT_ARCHETYPE),
			not deleting and archetypes[after.id] == true
	end

	return on_added, on_removed
end

local function observers_new<T...>(query: Query<T...>, callback: (jecs.Entity, boolean?) -> ()): Observer<T...>
	local world = (query :: Query<T...> & { world: World }).world
	callback = callback

	local terms = query.ids
	local with: { jecs.Entity } = (query :: QueryInner).filter_with

	local archetypes, disconnect_archetypes = get_matching_archetypes(world, query)

	local function emplaced<a>(entity: jecs.Entity)
		local r = jecs.record(world, entity)
		local archetype = r.archetype

		if archetypes[archetype.id] then
			callback(entity)
		end
	end

	local cleanup = {}

	for _, term in terms do
		if jecs.IS_PAIR(term) then
			local rel = jecs.ECS_PAIR_FIRST(term)
			local tgt = jecs.ECS_PAIR_SECOND(term)
			local wc = tgt == jecs.Wildcard

			local onchanged = world:changed(rel, function(entity, id)
				if wc then
					emplaced(entity)
				elseif id == term then
					emplaced(entity)
				end
			end)
			table.insert(cleanup, onchanged)
		else
			local onchanged = world:changed(term, emplaced)
			table.insert(cleanup, onchanged)
		end
	end

	if with then
		for _, term in with do
			if jecs.IS_PAIR(term) then
				local rel = jecs.ECS_PAIR_FIRST(term)
				local tgt = jecs.ECS_PAIR_SECOND(term)
				local wc = tgt == jecs.Wildcard

				local onadded = world:added(rel, function(entity, id)
					if wc then
						emplaced(entity)
					elseif id == term then
						emplaced(entity)
					end
				end)
				table.insert(cleanup, onadded)
			else
				local onadded = world:added(term, emplaced)
				table.insert(cleanup, onadded)
			end
		end
	end

	local without: { jecs.Id<any> } = (query :: QueryInner).filter_without
	if without then
		local _, on_removed = transitions(world, archetypes)

		local function removed(entity, id, deleting)
			local was, is = on_removed(entity, id, deleting)
			if is and not was then
				callback(entity, deleting)
			end
		end

		for _, term in without do
			table.insert(cleanup, world:removed(if jecs.IS_PAIR(term) then jecs.ECS_PAIR_FIRST(term) else term, removed))
		end
	end

	local function disconnect()
		disconnect_archetypes()

		for _, disconnect in cleanup do
			disconnect()
		end
	end

	local observer = {
		disconnect = disconnect,
	}

	return observer
end

local function monitors_new<T...>(query: Query<T...>): Monitor<T...>
	local world = (query :: Query<T...> & { world: World }).world
	local archetypes, disconnect_archetypes = get_matching_archetypes(world, query)
	local terms: { jecs.Entity } = (query :: QueryInner).filter_with or query.ids

	local callback_added: ((jecs.Entity, boolean?) -> ())?
	local callback_removed: ((jecs.Entity, boolean?) -> ())?

	local on_added, on_removed = transitions(world, archetypes)

	local function report(entity: jecs.Entity, was: boolean, is: boolean, deleting: boolean?)
		if was == is then
			return
		end
		local callback = if is then callback_added else callback_removed
		if callback then
			callback(entity, deleting)
		end
	end

	local function added(entity, _, _, src)
		local was, is = on_added(entity, src)
		report(entity, was, is)
	end

	local function removed(entity, id, deleting)
		local was, is = on_removed(entity, id, deleting)
		report(entity, was, is, deleting)
	end

	local cleanup = {}
	local connected = {}

	local function connect(terms: { jecs.Id<any> })
		for _, term in terms do
			local component = if jecs.IS_PAIR(term) then jecs.ECS_PAIR_FIRST(term) else term
			if connected[component] then
				continue
			end
			connected[component] = true
			table.insert(cleanup, world:added(component, added))
			table.insert(cleanup, world:removed(component, removed))
		end
	end

	connect(terms)

	local without: { jecs.Id<any> } = (query :: QueryInner).filter_without
	if without then
		connect(without)
	end

	local function disconnect()
		disconnect_archetypes()
		for _, disconnect in cleanup do
			disconnect()
		end
	end

	local monitor = {
		disconnect = disconnect,
	} :: Monitor<T...>

	local function monitor_added(callback)
		callback_added = callback
		return monitor
	end

	local function monitor_removed(callback)
		callback_removed = callback
		return monitor
	end

	monitor.added = monitor_added
	monitor.removed = monitor_removed

	return monitor
end

return {
	monitor = monitors_new,
	observer = observers_new,
}

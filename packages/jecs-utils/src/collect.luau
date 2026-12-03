--!nonstrict

type Signal<T...> = {
	Connect: (self: any, listener: (T...) -> ()) -> any,
}
type SignalLower<T...> = {
	connect: (self: any, listener: (T...) -> ()) -> any,
}

type SignalOn<T...> = {
	on: (self: any, listener: (T...) -> ()) -> any,
}

type Subscribe<T...> = {
	subscribe: (self: any, listener: (T...) -> ()) -> any,
}

type Callback<T...> = (listener: (T...) -> ()) -> ...any

type Cleanup = () -> ()

type Event<T...> = Signal<T...> | RBXScriptSignal<T...>

export type CollectIterator<T...> = typeof(setmetatable(
	{} :: {
		iter: () -> () -> (number, T...),
		disconnect: () -> (),
	},
	{} :: { __iter: (any) -> () -> (number, T...) }
))

local function collect<T...>(
	event: Callback<T...> | Signal<T...> | SignalLower<T...> | SignalOn<T...> | Subscribe<T...> | RBXScriptSignal<T...>
)
	-- a ring of the queued events, so that a queue which never gets empty stays as small as what is in it.
	-- `taken` counts the events that have left, an iterator stops at the count that was queued when it was made
	local storage, counts, capacity = table.create(16), table.create(16), 16
	local head, size, taken = 1, 0, 0

	local function grow()
		local events, lengths = table.create(capacity * 2), table.create(capacity * 2)
		table.move(storage, head, capacity, 1, events)
		table.move(storage, 1, head - 1, capacity - head + 2, events)
		table.move(counts, head, capacity, 1, lengths)
		table.move(counts, 1, head - 1, capacity - head + 2, lengths)
		storage, counts, head = events, lengths, 1
		capacity *= 2
	end

	local function store(...)
		if size == capacity then
			grow()
		end
		local at = head + size
		if at > capacity then
			at -= capacity
		end
		storage[at] = { ... }
		counts[at] = select("#", ...)
		size += 1
	end

	local iter = function()
		local stop = taken + size
		return function()
			if taken >= stop then
				return nil
			end
			local arguments, count = storage[head], counts[head]
			storage[head] = nil
			head = if head == capacity then 1 else head + 1
			size -= 1
			local index = stop - taken
			taken += 1
			return index, table.unpack(arguments, 1, count)
		end
	end

	local disconnect

	-- only the first call disconnects
	local function take_disconnect()
		local handle = disconnect
		disconnect = nil
		return handle
	end

	if type(event) == "function" then
		disconnect = event(store)
	elseif type(event) == "table" then
		local event_any = event :: any

		if event_any.Connect then
			disconnect = event_any:Connect(store)
		elseif event_any.connect then
			disconnect = event_any:connect(store)
		elseif event_any.on then
			disconnect = event_any:on(store)
		elseif event_any.subscribe then
			disconnect = event_any:subscribe(store)
		end
	elseif typeof(event) == "RBXScriptSignal" then
		disconnect = event:Connect(store)
	end

	local function disconnect_fn()
		local disconnect = take_disconnect()
		if not disconnect then
			return
		end
		if type(disconnect) == "function" then
			disconnect()
		elseif type(disconnect) == "table" then
			if disconnect.Disconnect then
				disconnect:Disconnect()
			elseif disconnect.disconnect then
				disconnect:disconnect()
			elseif disconnect.Destroy then
				disconnect:Destroy()
			elseif disconnect.destroy then
				disconnect:destroy()
			end
		elseif typeof(disconnect) == "RBXScriptConnection" then
			disconnect:Disconnect()
		end
	end

	local collect_iter = setmetatable({
		iter = iter,
		disconnect = disconnect_fn,
	}, { __iter = iter }) :: any

	return collect_iter :: CollectIterator<T...>
end

return collect

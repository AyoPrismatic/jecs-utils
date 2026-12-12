# Changelog

## ayoprismatic/jecs-utils 1.0.1 (unpublished)

- `query_random` skips two scans for a single archetype. In offline Lune benchmarks, 20,000 cached draws took 20-21% less time than at `8c3041b`.

From a second review (GPT 6.2 Sol). Not tested in Studio.

### Fixed

- `observer` and `query_changed` of a component also fired for pairs with it.
- `is_a`: a cycle of two or more rules overflowed the stack. It now raises `circular isA inheritance` and the rule is
  removed again. Deleting an entity reports each base removal once.
- `collect`: an iterator no longer takes events that arrived after it was made, and a queue which never gets empty no
  longer grows.
- `monitor` and `observer` call nothing after `disconnect`, and a held handle no longer keeps its callbacks alive.
- Filters are read when a monitor or observer is made, changing the query later does not change them.
- `ref`: an initializer that throws without a key leaves no entity behind. `ref.find` forgets keys of dead entities.
- `query_first` returns `nil` rather than nothing when there is no match.
- Types: `query_first` and `query_random` can return `nil`, the result of `collect` iterates, callback signals need no
  return value. `ref` takes no key, the default export lists everything.
- `package.json` is private, the fork is published to Wally only.

### Faster (offline Lune medians against 1.0.0)

- Making a monitor in a world with 2000 archetypes -94%, empty `query_changed`/`query_monitor` loops -60%,
  `query_entities` over 200 archetypes -43%, `query_first` with a predicate -24%, `query_changed` -11%.
- `collect`: a queue which never gets empty is about twice as fast. One burst of 5000 events is 5 to 25% slower.

## ayoprismatic/jecs-utils 1.0.0

Fork of `pepeeltoro41/jecs-utils@1.4.4` (98f4c48) on `ayoprismatic/jecs`. Same public API. Every fix has a test in
`test/spec.luau` (`lune run test/spec`). Not tested in Studio.

### Fixed: `monitor`, `observer`, `query_monitor`, `query_changed`

- Monitors missed or repeated changes after `clear`, `delete`, bulk operations, swaps of exclusive pairs, deleted
  components, and when other hooks changed the entity again. Random changes of all these kinds now agree with the
  query after each step.
- A monitor could make jecs leave a deleted relation on entities.
- `pair(Wildcard, target)` was never reported. Monitors of a recycled relation were dead and took over the hooks of others.
- Queries that were used before got stale archetypes, queries without terms threw. They match nothing, as in jecs.
- Observers threw if an earlier hook had deleted the entity.
- Disconnecting twice is fine.

### Fixed: the rest

- `query_first` with a predicate returned only the first values. `query_random` mixed up values from the ninth on.
- `collect` lost trailing nils, knows `subscribe`, and two iterators at once no longer throw. It disconnects once.
- `ref`: `false` is a key, deleted entities are replaced, an initializer can use its own key, and leaves nothing behind
  if it throws.
- `is_a`: rules end when their pair is removed, belong to the world they were made in, and ignore pairs with the
  component.
- Types: the result of `collect`, `subscribe`, empty results, chained monitors.

### Faster (medians of offline Lune runs against 1.4.4)

- `query_first` with a predicate -35 to -47%, `collect` of 5000 events -91%, `query_changed` -11%, monitor with a tag -12%.
- Slower: a monitor with `without` +7%, the price of being right.

### Good to know

- `clear` removes the components one by one, so a monitor with `without` can report an entity as added and removed again.
- An observer of two components fires twice for a bulk insert of both.
- The iterators of `query_changed` and `query_monitor` are snapshots, entities in them can be deleted meanwhile.
- `is_a` overwrites and removes the base component, also if it was set by hand (as upstream).

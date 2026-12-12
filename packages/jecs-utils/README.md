> **AI-improved fork.** This is `ayoprismatic/jecs-utils`, a fork of [Jecs Utils](https://github.com/PepeElToro41/jecs-utils) by PepeElToro41.
> Its changes were made with AI assistance (Claude) and checked against an offline spec with the real jecs (`test/spec.luau`).
> It is not affiliated with or endorsed by the upstream author. For the original package, use `pepeeltoro41/jecs-utils` on Wally.
>
> The repository is at 1.0.1 (unpublished). The Wally range below also accepts 1.0.0.
>
> ```toml
> JecsUtils = "ayoprismatic/jecs-utils@^1.0.0"
> ```
>
> Every change is listed in [CHANGELOG.md](CHANGELOG.md).

# Jecs Utils

Utilities for [jecs](https://github.com/Ukendio/jecs): `query_first`, `query_count`, `query_entities`, `query_random`, `query_changed`,
`query_monitor`, `observer`, `monitor`, `collect`, `interval`, `ref` and `is_a`.

## Good to know

- Queries without `:cached()` keep the archetypes of their first use. Make a new one for each read, or cache it.
- Monitors and observers watch the filters that the query had when they were made. To change them, disconnect and make
  new ones.
- `jecs.bulk_remove` raises on an entity if it removes a component that has an `is_a` rule and the entity still has the
  base. Use `world:remove` for those. `world:clear` can report the removal of a base twice.

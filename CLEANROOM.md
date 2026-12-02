# Clean-room implementation

The upstream proprietary `extra/` directory is out of scope. Do not read, fetch,
search, copy or restore any upstream file in that directory, including from
forks, clones, caches or search results. Implementations for the fork were
written independently using the imported AGPL Community Edition code and
these public behaviour references:

- [Site provisioning API](https://plausible.io/docs/sites-api)
- [Funnel analysis](https://plausible.io/docs/funnel-analysis)
- [Stats API](https://plausible.io/docs/stats-api)
- [ClickHouse aggregate functions](https://clickhouse.com/docs/reference/functions/aggregate-functions/parametric-functions#windowfunnel)

The follow-up uses the Stats API's public role table for key access and
ClickHouse's documented sliding window and `strict_once` mode for funnel
ordering and event reuse. Date and goal handling reuse the imported CE code.

# KalshiTools implementation plan

The [approved design](../specs/2026-12-17-kalshitools-design.md) defines the package interface.
This revision records the review of December 18, 2026. The [tests](../../../test/runtests.jl)
and [fixtures](../../../test/fixtures) hold the worked examples and their expected results.

## Corrections from the review

- **Replay both subscriptions in arrival order.** A trade can be the last message before
  an unlogged stop. Keep the relative positions of trades and order book messages when
  separating the two tables. Use receive times to place recorder events and send times
  to label exchange messages.
- **Check sequence numbers within each connection.** Reset both counts on a new run or
  reconnect. An unexpected return to sequence number 1 can signal missing messages.
  Honor a logged trade gap even without a subsequent trade. Count a logged jump and
  the corresponding jump in the file once. A trade gap leaves the order book intact.
- **Require a valid snapshot for recovery.** A crossed or otherwise invalid snapshot
  cannot close a gap. Keep a single row for a continuous gap. Distinguish a valid empty
  snapshot from a market whose state is unknown. Never extend the last quote to a
  requested start time after the last message.
- **Handle file rotation while reading.** Prefer the plain file while compression runs.
  If the plain file disappears between listing and opening, read its completed archive.
  Read the recorder's counters after the data. A later heartbeat bounds the counts of
  a running recorder.
- **Count both ends of a candle request.** Kalshi includes [both endpoint times](https://docs.kalshi.com/api-reference/market/get-market-candlesticks).
  A span of 4,000 periods can include 4,001 candles. Limit each request to 4,000 possible
  end times and deduplicate by end time. Use the [market settlement cutoff](https://docs.kalshi.com/getting_started/historical_data)
  for candles and the trade creation cutoff for trades. Look up historical market
  metadata if the regular lookup returns HTTP 404.
- **Protect the download folder.** Validate ticker file names and request parameters
  before creating files. Check the downloaded data before publishing the completion
  marker. An interrupted download must remain recognizable and a retry must leave its
  files alone.

## Tasks 1–7 · Load the recordings first

1. Work on the local branch `build-v1`. Use Julia 1.13.5, generate the package UUID
   with `uuid4()` and check the dependencies in [Project.toml](../../../Project.toml).
   Julia 1.11 is the compatibility floor for the private SDK source. Leave the installed
   Julia versions and KalshiSDK unchanged. Keep commits local.
2. Parse prices in ten-thousandths of a dollar and quantities in hundredths of a
   contract. Use integers for level changes and volume sums. Convert results to dollars
   and contracts. Truncate UTC times to milliseconds.
3. Check the folder type and required files. Read hourly files in UTC hour, numeric
   part and label order. Use `gzip -dc` for archives. Warn with the file and line for
   unreadable messages and retain readable lines from damaged archives.
4. Load the complete recording into memory. Keep both clocks and separate trade and
   order book sequence numbers. Read the event log and optional heartbeat.
5. Replay snapshots and signed size changes. Remove zero levels and reject negative
   sizes and locked or crossed books. Calculate the best YES ask by subtracting the
   highest NO bid from one dollar. Record changes to either price or size. Track
   missing intervals and count deltas discarded while a market is in a gap.
6. Extend `FileIO.load` for recordings. Expose `markets(...)`, `trades(...)`,
   `book(...)` and `gaps(...)`. Reject unknown tickers and reversed windows.
   At a quiet window start, include the prevailing quote once for each selected market.
   Show the loader's counts alongside the recorder's counts.
7. Run `../kalshi-notebooks/checks/check_recordings.jl` before the scheduled stop
   at 16:30 UTC on December 18. Read the recorder files without writing to them.
   Check the Oracle recording for 14 markets, 208,850 deltas, 14 snapshots, 955 trades,
   no skipped lines and only the 14 initial gaps. Check process 92978 before and after
   loading the active recording. Compare the counts with a newer heartbeat and verify
   all 115 markets at both December 17 disconnects, 08:29:06.127 and 08:41:38.520 UTC.

## Tasks 8–13 · Reconstruct, download and compare

8. Rebuild `snapshot(...)` from the last applicable snapshot and subsequent deltas
   in file order. A gap includes its start and excludes the time of recovery. Reject
   queries outside the recording or before a market's first valid snapshot.
9. Build candles on a UTC grid anchored at the Unix epoch. Each period excludes its
   start and includes its end. Take opening quotes from the preceding close and trade
   prices from the period's trades. Filter on the end time after aggregation.
10. Extend `FileIO.load` for downloads. Support either trades or candles alone, empty
    markets and both kinds of data together. Fill internal skipped periods with the
    preceding closing quotes and open interest, zero volume and missing trade prices.
    Keep the source candle count for display.
11. Extend `Base.download` using only KalshiSDK read endpoints. Use the event's series
    for regular candles, normalize historical fields, follow all trade pages through
    the SDK and deduplicate by trade ID. Test with local responses and opt in to
    live checks for both recent and archived data. Read credentials only through
    `KalshiSDK.load_client(...)`.
12. Write the [README](../../../README.md), run the examples, review the rendered
    documentation and run the full suite with
    `julia +release --project=. --startup-file=no -e 'using Pkg; Pkg.test()'`.
13. Run `../kalshi-notebooks/checks/check_downloads.jl` for December 13 at 22:05 through
    December 15 at 01:27 UTC, 2026. Under `../kalshi-api-sdk/recordings/`, preserve
    `oracle-kpi-2026-12-14/` and use new folders `oracle-kpi-2026-12-14-v2/`
    and `oracle-mention-2026-12-14/`. Compare all candle fields and trade IDs for
    the 18 earnings and revenue markets. Expect 169 trades totaling 30,149.08
    contracts. For the 14 mention markets, report matching and unmatched minutes,
    closing quotes, volumes and trade IDs. Investigate differences before revising
    the calculations. Leave the choice of which download to keep to the user.

## Acceptance results · December 18, 2026

All four checks completed on Julia 1.13.5. The active recording continued to
grow during testing. The counts in the table come from the final recording
check, which finished loading at 12:09:42 UTC.

| Check | Result |
| --- | --- |
| Oracle recording | The loader read 208,850 deltas, 14 snapshots and 955 trades from 14 markets in 1.77 seconds. The recording used 37.7 MB in memory. Each of the 14 initial gaps ended at the first snapshot. |
| Active recording | The loader read 1,271,708 deltas, 465 snapshots and 8,559 trades in 5.89 seconds. The recording used 216.1 MB. The next heartbeat counted 12 more deltas and the same numbers of snapshots and trades. Both disconnects affected all 115 markets. The recorder remained active. |
| Oracle earnings and revenue | All 3,735 original candle objects and all 169 trade IDs matched across 18 markets. Volume totaled 30,149.08 contracts. Both folders remain available. |
| Oracle mentions | All 955 trade IDs matched. Of 21,219 market-minute pairs present in both sources, 20,522 closing bids, 19,513 closing asks and all 21,219 volumes matched exactly. |

Neither recording had skipped lines or discarded deltas. The active recording
had 115 initial gaps and 230 disconnect gaps. The Oracle recording had no
interruptions after the initial snapshots.

For 18,816 market-minute pairs, all three candle values matched exactly.
The other 2,403 differences were empty sides. The exchange reported zero for
697 absent bids and one dollar for 1,706 absent asks. The replay keeps
`missing` because no resting order established a price. No difference
required shifting a candle to a neighboring minute.

The recording covered 378 market-minutes before the first downloaded candle
for the corresponding market and 1,377 after the last. The four candles
present only in the download ended at 22:05 UTC on December 13. The first
recorded message arrived in the period ending at 22:06 UTC.

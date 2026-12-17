# KalshiTools: design

Date: 2026-12-17. Status: draft, waiting for the user's approval.

## Why

The user records Kalshi order books with the recorder in KalshiSDK
(`/Users/jdv27/Desktop/julia_work/kalshi-api-sdk`, GitHub `varnerlab/kalshi-sdk`) and
downloads trades and candlesticks from Kalshi. The user wants to understand this data
before testing any trading strategy, and needs a package of tools that loads and examines
Kalshi recordings. A notebook, which is not part of the package, will use the package to
walk through the Oracle recording.

## What gets built

1. **The package `KalshiTools`**, a Julia library in
   `/Users/jdv27/Desktop/julia_work/kalshi-tools-package`. It exports types and methods that
   load and examine Kalshi recordings, and a method that downloads trades and candlesticks
   from Kalshi into a folder. It holds no notebooks, no one-off analysis scripts, and no
   data. Every tool we write later for working with Kalshi data also goes in this
   package. It goes on GitHub as the private repository `varnerlab/kalshi-tools-package`,
   created only after the user says to.
2. **The notebook** (phase 2), in its own folder
   `/Users/jdv27/Desktop/julia_work/kalshi-notebooks`. It loads the package with
   `using KalshiTools` and calls only the types and methods the package exports. The
   notebook gets its own short design once the package works.

## Goals, non-goals, anti-goals

**Goals (version 1)**

- Load the two kinds of folder: a recorder folder, written by KalshiSDK's recorder, and a
  download folder, which holds trades and candlesticks downloaded from Kalshi.
- Rebuild the full order book of any recorded market at any moment.
- Give the best YES bid and the best YES ask, with their sizes, after every change.
- Give every trade, and candlesticks of any length built from a recording.
- Report every stretch of time in which data is missing.
- Download the trades and candlesticks of a set of markets over a time window from Kalshi
  into a download folder.

**Non-goals (version 1)**

- Filling a strategy's orders against a rebuilt order book. That comes after the user has
  looked at the data.
- Placing orders, or any request that changes something at Kalshi. The `download` method
  only reads.
- Recording order books. KalshiSDK's recorder stays the way to record.
- Plotting. Plots belong in the notebook.
- Reading files on demand, or converting recordings to a faster format such as Arrow.
- Building candlesticks of a different length from a download's candlesticks.

**Anti-goals**

- An order book that is silently wrong. Every inconsistency in the data, such as a size
  that would go negative, is reported, never hidden.
- Changing the candlestick code until it agrees with Kalshi's candlesticks without first
  explaining each difference.
- Any change to KalshiSDK, or anything that disturbs the recorder that is running now
  (process `92978`, writing `recordings/earnings-2026-12-17/`). The package never writes
  into a recorder folder, and the `download(...)` method writes only into a new folder.

## Approaches considered

- **Where the tools live.** In KalshiSDK next to the recorder, or in a new package that
  reads the recorder's files. The user picked a new package, so that KalshiSDK stays the
  API client and the research tools can change often.
- **When files are read.** (1) Read every file into memory when the folder is loaded;
  (2) read only a summary at load and read files when a method needs them; (3) convert each
  recording once to a faster format such as Arrow. The user picked (1). The Oracle recording
  (209,819 messages) and this week's recording (about 825,000 messages on 2026-12-17) fit in
  memory easily, and the code stays simple. Moving to (2) later does not change any method
  name.
- **How the caller says what a folder holds.** `load(path)` guessing the kind of folder,
  an optional keyword, or the type as a required first argument. The user picked the type
  as the first argument: `load(KalshiRecording, path)` and `load(KalshiDownload, path)`.
  This matches Julia's `parse(Int, "42")` and KalshiSDK's `build(Type, data)`. Guessing
  fails on the Oracle folder `recordings/`, which holds the Oracle recorder files and also
  subfolders with other recordings.
- **Where the download tool lives.** In a script outside the package, so that the package
  reads files only and does not depend on KalshiSDK; or in the package as a method. The user
  picked the package, so that every tool for working with Kalshi data is in one place. The
  cost: KalshiSDK becomes a dependency installed from its private GitHub repository, which
  needs Julia 1.11 or later, and the download test needs the network.

## The data

### Recorder folder

A recorder folder is what `connect_recorder(...)` and `record!(...)` in KalshiSDK write
(`src/Recorder.jl`). Examples: `kalshi-api-sdk/recordings/` (Oracle, 2026-12-13 22:05 UTC
to 2026-12-15 01:27 UTC, 14 markets) and `kalshi-api-sdk/recordings/earnings-2026-12-17/`
(115 markets, still recording). Git ignores both; they exist only on this Mac.

**Files**

- `data/<label>-YYYY-MM-DDTHH.jsonl.gz`: one file per hour, compressed when the hour ends.
  The label is `multi` in both recordings. The hour is in UTC.
- `data/<label>-YYYY-MM-DDTHH.jsonl`: an uncompressed file. This is the current hour's
  file while the recorder runs, and also any hour whose compression failed.
- `data/<label>-YYYY-MM-DDTHH-partN.jsonl(.gz)`: written when a second run starts in an hour
  that already has a file. It comes after the first file of that hour.
- `events.jsonl`: what happened to the recording, one JSON object per line.
- `heartbeat.json`, `record.pid`, `stderr.log`: the recorder's status files. The package
  reads `heartbeat.json` only to report the recorder's own counts.
- Other entries, such as subfolders holding other recordings, are ignored.

**Reading order.** Read the data files in hour order, and within one hour the first file and
then `part2`, `part3`, and so on. A plain string sort gets this wrong, because `-` sorts
before `.`, which puts `-part2` ahead of the first file. Within a file, keep the line order,
which is the order the messages arrived. Never re-sort messages by their timestamps.

**Two edge cases**

- A line can be half written: at the end of the newest file while the recorder runs, and
  wherever a recorder was killed in the middle of writing a line (a later run in the same
  hour appends after it). Skip every line that is not complete JSON, and warn, naming the
  file and the line number.
- When an hour ends, the recorder runs `gzip` in the background, so for a moment both
  `X.jsonl` and an incomplete `X.jsonl.gz` exist. When both exist, read only `X.jsonl`.

Compressed files are read through `gzip -dc`, the same tool the recorder uses to write them,
so the package needs no compression library.

**One line of a data file** is one message from Kalshi plus the recorder's receive time:

```
{"type": "orderbook_delta", "sid": 2, "seq": 116, "sending_ts_ms": 1797299168039,
 "recv_time": "2026-12-15T01:46:08.057", "recv_ts_ns": ...,
 "msg": {"market_ticker": "KXEARNINGSMENTIONBB-26DEC17-DIGI", "side": "yes",
         "price_dollars": "0.2900", "delta_fp": "-20.00", "ts_ms": 1797299168039, ...}}
```

There are three message types:

- `orderbook_snapshot`: the whole order book of one market. The field `msg.yes_dollars_fp`
  lists the YES bids and `msg.no_dollars_fp` the NO bids, each as `[price, size]` pairs of
  strings. A
  side with no orders is left out of the message; this week's recording has 12 snapshots
  with no NO side and 45 with neither side.
- `orderbook_delta`: the resting size at one price on one side changed by `msg.delta_fp`
  contracts (signed). `msg.side` is `"yes"` or `"no"`.
- `trade`: one trade, with the fields `msg.yes_price_dollars`, `msg.no_price_dollars`,
  `msg.count_fp` (contracts), `msg.taker_side` (`"yes"` or `"no"`), `msg.trade_id`, and
  `msg.ts_ms`.

Order book messages and trades come on two separate subscriptions, each with its own
subscription number (`sid`) and its own message count (`seq`). In both recordings the trades
have `sid` 1 and the order book `sid` 2, but the package must tell them apart by `type`, not
by `sid`.

**How the order book works.** Kalshi's order book holds YES bids and NO bids only. A NO bid
at price p is the same as a YES ask at $1 − p, so the best YES ask is $1 minus the best NO
bid, with that NO bid's size. A snapshot replaces the market's order book. Each delta adds
its signed size to one price level, and a level whose size reaches 0 is removed. A snapshot
with no price levels means the order book is empty; the recorder also logs it as an
`empty_snapshot` event.

**Numbers.** Prices come with 4 decimals and sizes with 2 (`"15.23"` contracts happens).
Store prices as integers in units of $0.0001 and sizes as integers in units of 0.01
contracts, so that adding thousands of deltas leaves no rounding error. Methods return
prices in dollars and sizes in contracts, as `Float64`. A delta that would make a size
negative is an inconsistency (see "Gaps and inconsistencies").

**Time.** Every message carries `sending_ts_ms`, Kalshi's send time in milliseconds since
1970 in UTC; both recordings have it on all three message types. Use it as the time of each
message. Keep `recv_time`, the recorder's clock, as a second column.

**Events.** `events.jsonl` logs `started`, `connected`, `disconnected`, `rotated`,
`sequence_gap` (with `channel`, `sid`, `expected`, `received`), `write_failed` (a message
was dropped), `empty_snapshot`, and the events that end a run: `stopped`, `interrupted`,
`duration_reached`, `stream_failed`, `record_loop_failed`, and `process_exiting`. A run
ended with `kill -9` writes no closing event, and its last messages (up to about 15 seconds)
are lost. After a reconnect, both subscriptions start counting `seq` again from 1, and the
order book subscription sends a fresh snapshot of every market. The trade subscription's
restart shows up at the first trade after the reconnect; that is not a gap. This week's
recording had two reconnects on 2026-12-17 (08:29 and 08:41 UTC), each about one second long.

**Gaps and inconsistencies.** A gap is a stretch of time in which data is missing. Most gaps
are order book gaps: one market's order book is unknown from the moment of the cause until
that market's next snapshot. During an order book gap, `book(...)` returns `missing` and
`snapshot(...)` throws an error. Each order book gap has one cause:

| Cause | Starts at | Gives one row for |
|---|---|---|
| `"start"` | the start of a run, before the market's first snapshot | each market |
| `"disconnected"` | a `disconnected` event | every market |
| `"sequence gap"` | a `sequence_gap` event on the order book subscription, or a jump in its `seq` that the loader finds itself | every market |
| `"write failed"` | a `write_failed` event (the event names no market) | every market |
| `"stopped"` | the end of a run that a later run follows: the run's closing event, or its last message if it has none | every market |
| `"inconsistent"` | a message that cannot be right: a delta that would make a size negative, or a book whose best YES bid is at or above its best YES ask | that market |

The end of the last run is the end of the recording, not a gap. A gap whose market has no
later snapshot ends with the recording, and its `to` is `missing`.

An inconsistency blanks the market until its next snapshot, because a book known to be wrong
is worse than no book. In the Oracle recording each market has only one snapshot, so one
inconsistency would blank that market for the rest of the recording. A scan of both
recordings found no inconsistencies, no `write_failed` events, and no `seq` jumps other than
the restarts after reconnects. A delta for a market before its first snapshot is dropped and
counted, since that market is already in a `"start"` gap.

Lost messages also lose trades. A `"disconnected"`, `"write failed"`, or `"stopped"` gap may
hide trades in every market. A jump in the trade subscription's `seq` is a trade gap: one row
with `market` set to `missing` (all markets) and cause `"trade gap"`, which does not blank
any order book.

**The recorder's own counts**, to check the loader against: the Oracle recording's
`heartbeat.json` says 209,819 messages: 208,850 deltas, 14 snapshots, 955 trades, 0 gaps,
0 write errors.

### Download folder

A download folder holds data downloaded from Kalshi for a set of markets over a time window.
Example: `kalshi-api-sdk/recordings/oracle-kpi-2026-12-14/` (the 18 Oracle EPS and revenue
markets, 2026-12-13 22:05 UTC to the markets' close at 2026-12-14 21:31 UTC).

**Files**

- `download.json`: what was downloaded: `tickers`, `start_ts` and `end_ts` (unix seconds,
  UTC), `period_interval` (candlestick length in minutes), `host`, and `fetched_at` (UTC).
  The existing Oracle KPI folder does not have this file yet; see acceptance check 3.
- `candles/<ticker>.json`: Kalshi's `GetMarketCandlesticks` response for one market,
  unchanged: `{"ticker": ..., "candlesticks": [...]}`. Each candlestick has
  `end_period_ts`, `yes_bid` and `yes_ask` (`open_dollars`, `high_dollars`, `low_dollars`,
  `close_dollars`), `price` (the same four, plus `mean_dollars` and `previous_dollars`; only
  `previous_dollars` when nothing traded), `volume_fp`, and `open_interest_fp`.
- `trades/<ticker>.json`: Kalshi's `GetTrades` response for one market, all pages merged:
  `{"trades": [...], "cursor": ""}`. Each trade has `created_time`, `yes_price_dollars`,
  `no_price_dollars`, `count_fp`, `taker_side`, `trade_id`, and a few more fields.
- A folder may have `candles/`, `trades/`, or both. Other files, such as the fetch script,
  are ignored.

**Skipped minutes.** Kalshi returns a candlestick only for a minute in which something
changed. In the Oracle KPI data, all 1,991 skipped stretches open at exactly the bid and ask
that the previous candlestick closed at, so a skipped minute means nothing changed: the
same bid and ask, and no trades.

**How download folders are made.** The package's `download(...)` method writes them (see
"The package interface"). The Oracle KPI folder was written by a one-off script,
`recordings/oracle-kpi-2026-12-14/fetch_oracle_kpi.jl`, which the `download(...)` method
replaces.

## The package interface

Every exported method name is one word, a verb or a noun. Keyword names are one word too.

**Types**

- `KalshiRecording`: one loaded recorder folder.
- `KalshiDownload`: one loaded download folder.

Showing either type in the REPL or notebook prints a short summary: the folder, the
markets, the start and end times, the message counts, and (for a recording) the number of
gaps and the recorder's own counts.

**Methods**

| Method | Works on | Returns |
|---|---|---|
| `load(KalshiRecording, path)` | recorder folder | a `KalshiRecording` |
| `load(KalshiDownload, path)` | download folder | a `KalshiDownload` |
| `markets(x)` | both | the market tickers, sorted |
| `trades(x; market, from, to)` | both | every trade, one row each |
| `book(r; market, from, to)` | recording | best YES bid and ask after every change |
| `snapshot(r, market, time)` | recording | the full order book of one market at one moment |
| `candles(x; market, minutes, from, to)` | both | candlesticks |
| `gaps(r; market)` | recording | every stretch of time in which data is missing |
| `download(KalshiDownload, path; client, markets, from, to, minutes)` | Kalshi | writes a download folder and returns it as a `KalshiDownload` |

The keyword `market` restricts the result to one ticker (all markets when left out), and the
keywords `from` and `to` restrict it to a time window (`DateTime`, UTC). Every table is a
`DataFrame` with times as `DateTime` in UTC, the same as KalshiSDK.

**`load`.** The `load` methods are methods of FileIO's `load` function, not a new function.
The user's course repositories use FileIO and JLD2, and a second, separate `load` would force
every notebook to write `KalshiTools.load(...)`. Before reading anything, `load` checks the
folder:

- The method `load(KalshiRecording, path)` needs `path` to exist, a `data/` folder with at
  least one recorder file, and `events.jsonl`.
- The method `load(KalshiDownload, path)` needs `download.json`, and a `candles/` or
  `trades/` folder with at least one `.json` file.
- When a check fails, the error names what is missing. When the folder is the other kind,
  the error says so and gives the right call, for example: "this folder holds a Kalshi
  download; use load(KalshiDownload, path)".

**`trades`** columns: `time`, `market`, `yes_price`, `no_price`, `count`, `taker` (`"yes"` or
`"no"`), `id`. Both types return the same columns. For a recording, `time` is
`sending_ts_ms`; for a download, `created_time`.

**`book`** columns: `time`, `market`, `bid`, `bid_size`, `ask`, `ask_size`. The column `bid`
is the best YES bid, and the column `ask` is the best YES ask, which is $1 minus the best NO
bid. There is one row each
time any of the four values changes. A side with no orders gives `missing`. During a gap,
the four values are `missing`.

**`snapshot`** columns: `side` (`"yes"` or `"no"`), `price`, `size`, `yes_price`. Each row is
one price level of bids. The column `yes_price` states the level as a YES price: the same price for a
YES bid, and $1 minus the price for a NO bid, which is a YES ask. Asking for a time inside a
gap, or outside the recording, throws an error that says which.

**`candles`** columns: `time` (the end of the period, like Kalshi's `end_period_ts`),
`market`, `open`, `high`, `low`, `close` (trade prices; `missing` when nothing traded),
`volume` (contracts), `bid_open`, `bid_high`, `bid_low`, `bid_close`, `ask_open`, `ask_high`,
`ask_low`, `ask_close`, and `interest` (open interest: the number of contracts held). A
period covers the time after the previous period's end, up to and including its own end.
There is one row for every period from the first to the last, with skipped periods filled in.
For a recording, `minutes` can be any whole number (default `1`), the bid and ask columns
come from the rebuilt order book, and `interest` is `missing`, because a recording cannot
tell whether a trade opened or closed positions. For a download, `minutes` must equal the
download's `period_interval` (default: that value), and every column comes from Kalshi.

**`gaps`** columns: `market`, `from`, `to`, `cause`, with the causes listed in "Gaps and
inconsistencies". The column `to` is `missing` when the recording ends inside the gap. A
trade gap's row has `market` set to `missing`; because a trade gap applies to every market,
`gaps(r; market = m)` keeps that row.

**`download`.** The method `download(KalshiDownload, path; client, markets, from, to,
minutes = 1)` is a method of Julia's own `download` function, for the same reason `load`
joins FileIO's. The keyword `client` takes a KalshiSDK client from `load_client(...)`, and
the client's host decides whether the data comes from the demo or the production exchange.
The keyword `markets` takes a list of market tickers, `from` and `to` take `DateTime` values
in UTC, and `minutes` takes the candlestick length (`1`, `60`, or `1440`, the lengths Kalshi
offers). The method uses only endpoints that read. Its steps:

1. Create the folder if it does not exist, and refuse to write into a folder that already
   holds files. A download never overwrites.
2. Download each market separately: its candlesticks and every trade in the window. Never
   ask for a whole event's candlesticks at once. Kalshi's per-event candlestick endpoint
   stops at about 5,000 candlesticks per call (9 markets × 555 minutes in the Oracle KPI
   test), and the Kalshi MCP tool reported that cut-off download as complete. Split a
   market's window so that no request asks for more than 4,000 periods.
3. Kalshi moves old data to its historical endpoints (`GetMarketCandlesticksHistorical`,
   `GetTradesHistorical`), and `GetHistoricalCutoff` gives the time before which those
   endpoints hold the data. For the part of the window before that time, use the historical
   endpoints, and write their answers in the same shape as the regular endpoints' answers.
4. The regular candlestick endpoint needs each market's series ticker; look it up through
   the market's event.
5. Write `candles/<ticker>.json` and `trades/<ticker>.json` as described in "Download
   folder", then write `download.json` last, so that a folder without `download.json` is an
   unfinished download.
6. Return `load(KalshiDownload, path)`.

## Code conventions

- Copy KalshiSDK's style: docstrings with `### Fields`, `### Arguments`, `### Returns`,
  `### Throws`, and `### Example` sections; a comment above each step saying what it does;
  explicit loops and `if` blocks. No closures, `do` blocks, ternary operators, or one-line
  `x || throw(...)` / `&& return` control flow.
- Write the package's README and docstrings in the user's voice (plain, full sentences,
  every term defined at first use).
- `Project.toml`: generate the package UUID with `UUIDs.uuid4()`, never by hand, and copy
  each dependency's UUID from the General registry. A fabricated UUID already cost KalshiSDK
  two working sessions. Dependencies: DataFrames, Dates, FileIO, JSON, and KalshiSDK, with
  KalshiSDK's bounds (`DataFrames = "1.4"`, `JSON = "0.21"`) plus `FileIO = "1"`.
- KalshiSDK is not in Julia's General registry. Add a `[sources]` entry for it pointing at
  `https://github.com/varnerlab/kalshi-sdk.git`, branch `main`, and copy its UUID from
  KalshiSDK's `Project.toml` (`7f3c1d2a-5b84-4e19-9c6d-2a1f8e0b4d73`). The repository is
  private. If Pkg cannot clone it, set `JULIA_PKG_USE_CLI_GIT=true` so that Pkg uses the
  command-line `git` and the user's GitHub login. If another environment that adds
  KalshiTools, such as the notebook's, does not follow this `[sources]` entry, that
  environment adds KalshiSDK from the same URL first.
- Julia: `julia = "1.11"`, because `[sources]` needs 1.11. Develop and test on 1.13.5, the
  default `release` channel in juliaup. Julia 1.11 is not installed, so the floor is claimed
  but not tested. Do not install or remove Julia versions.

## Tests

The package's test suite runs without a network connection and without the real
recordings. It uses small hand-written folders in `test/fixtures/`:

- A recorder folder with a snapshot of two markets, deltas on both sides, a level that
  reaches 0, a trade, a disconnect followed by fresh snapshots, an empty snapshot, a
  compressed hour plus a `part2` file of the same hour, and an uncompressed newest file
  whose last line is half written.
- A download folder with `download.json`, candlesticks with skipped minutes, and trades.

The tests check that the rebuilt order book matches hand-computed levels at chosen moments;
that a NO bid becomes the right YES ask; that sizes add without rounding error; that files
are read in the right order; that the half-written line is skipped with a warning; that the
disconnect produces a gap ending at the fresh snapshot; that skipped minutes are filled in;
and that each failed folder check gives its error message.

The test of `download(...)` needs the network. It runs only when the environment variable
`KALSHITOOLS_NETWORK` is set to `1`, and it reads the KalshiSDK configuration file named by
`KALSHITOOLS_CONFIG`. It downloads one settled market (`KXORCLEPS-27Q2-148`) over one hour
(2026-12-14 20:30 to 21:30 UTC) into a temporary folder, and checks the folder's files and
that `download(...)` refuses a folder that already holds files.

## Acceptance checks

Run on the real data, outside the package, before reporting the package as working. The
script lives in `/Users/jdv27/Desktop/julia_work/kalshi-notebooks/checks/`. Results go to
the user, with every mismatch explained.

Timing: check 2 needs the recorder still running, and the user plans to stop it after the
Friday calls, about 16:30 UTC on 2026-12-18. Build `load(KalshiRecording, path)` first and
run check 2 before then.

1. **Oracle recording:** loading `kalshi-api-sdk/recordings/` with
   `load(KalshiRecording, path)` gives 14 markets and exactly the recorder's counts (208,850
   deltas, 14 snapshots, 955 trades), and `gaps(...)` has only the `"start"` rows before each
   market's first snapshot.
2. **This week's recording:** loading `kalshi-api-sdk/recordings/earnings-2026-12-17/` with
   `load(KalshiRecording, path)` works while the recorder is running, without disturbing it.
   The result shows the two reconnects of 2026-12-17 as gaps, and its counts are at most the
   counts in `heartbeat.json`.
3. **Oracle KPI download:** use `download(...)` to download the 18 Oracle KPI markets over
   the same window into a new folder, `kalshi-api-sdk/recordings/oracle-kpi-2026-12-14-v2/`,
   and check that its candlesticks and trades match those in the existing folder. Then
   `load(KalshiDownload, ...)` on the new folder gives 18 markets and 169 trades (30,149.08
   contracts). Do not delete or change the existing folder; report the result and let the
   user decide which folder to keep.
4. **Candlestick check:** use `download(...)` to download Kalshi's 1-minute candlesticks and
   trades for the 14 Oracle mention markets over the Oracle recording's window, into
   `kalshi-api-sdk/recordings/oracle-mention-2026-12-14/`. Then compare, minute by minute,
   `candles(recording; minutes = 1)` with `candles(download)`: `bid_close`, `ask_close`,
   and `volume`. Also compare each market's trades from the recording with Kalshi's trades.
   Report how many minutes and trades match. Explain each kind of mismatch before changing
   any code.

## Phase 2: the notebook (outline only)

A Jupyter notebook in `/Users/jdv27/Desktop/julia_work/kalshi-notebooks/`, with its own
Julia environment: `KalshiTools` from its folder (`Pkg.develop(path = ...)`), plus Plots,
DataFrames, and PrettyTables, as in the user's course repositories. Sections: what each line
of a recording means; one market's order book at one moment; how the bid and ask of the 14
word markets moved over the 27 hours and during the call hour; what happened in a market
when Oracle said its word; where trades happened relative to the bid and ask; and the Oracle
EPS and revenue markets from the download. Its own short design comes once the package works.

## Decided by the user

- A new package at `/Users/jdv27/Desktop/julia_work/kalshi-tools-package`, on GitHub, that
  holds every tool for working with Kalshi data.
- The notebook is separate and uses only what the package exports.
- The package loads both recorder folders and Kalshi download folders.
- Every file is read at load (approach 1).
- The type is a required first argument to `load`.
- Exported method names are one word: `load`, `book`.
- The download tool is a method in the package, which makes KalshiSDK a dependency.

## Calls made in this design, for the user to check

- The package name `KalshiTools`, and the private GitHub repository
  `varnerlab/kalshi-tools-package`.
- Gaps and inconsistencies as defined in "Gaps and inconsistencies": an inconsistency blanks
  the market until its next snapshot.
- Julia 1.13.5 for development and tests; `julia = "1.11"` is claimed but not tested.
- The `download(...)` method as part of Julia's own `download` function, with the keywords
  `client`, `markets`, `from`, `to`, and `minutes`. The method never overwrites a folder and
  writes `download.json` last.
- The name `snapshot` for the full order book at one moment, because `book` is taken; and
  two methods not discussed before: `markets(x)` and `gaps(r)`.
- The `load` methods as part of FileIO's `load` function, which adds FileIO as a dependency.
- The `download.json` file in every download folder.
- Times from Kalshi's `sending_ts_ms`, in UTC.
- Candlesticks with every period filled in, labeled by the end of the period like Kalshi's.
- The notebook folder `/Users/jdv27/Desktop/julia_work/kalshi-notebooks`, and Plots for its
  plots.

## Left to the builder

The file layout inside `src/`, the internal data structures, whether rebuilt order books are
cached between calls, performance work, the wording of warnings, and test fixtures beyond the
cases listed in the Tests section.

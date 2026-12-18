# KalshiTools Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. If neither skill is available, do the tasks in order and follow each step as written. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the Julia package KalshiTools, which loads KalshiSDK recorder folders and Kalshi download folders into memory, rebuilds order books, and downloads trades and candlesticks from Kalshi.

**Architecture:** The method `load(KalshiRecording, path)` reads every data file of a recorder folder into a vector of compact order book messages plus a trade table, then replays the messages once to build the best bid and ask table and the gap table. The other methods (`book`, `snapshot`, `candles`, `gaps`, `trades`, `markets`) filter those tables or replay one market's messages. The method `load(KalshiDownload, path)` reads Kalshi's JSON answers from a download folder, and the method `download(KalshiDownload, path; ...)` writes such a folder through KalshiSDK.

**Tech Stack:** Julia 1.13.5 (`julia +release`), DataFrames, Dates, FileIO, JSON 0.21, KalshiSDK (private GitHub repository).

**Spec:** `docs/superpowers/specs/2026-12-17-kalshitools-design.md` (approved 2026-12-17). Read it before any task; this plan argues from it and does not repeat it.

## Global Constraints

- The package folder is `/Users/jdv27/Desktop/julia_work/kalshi-tools-package`. Work on the branch `build-v1`. Never push, and never create the GitHub repository, without the user's go-ahead.
- `Project.toml`: `julia = "1.11"`. Develop and test on 1.13.5 with `julia +release`. Do not install or remove Julia versions.
- Dependencies, exactly: DataFrames (`a93c6f00-e57d-5684-b7b6-d8193f3e46c0`, compat `"1.4"`), Dates (`ade2ca70-3891-5945-98fb-dc099432e06a`), FileIO (`5789e2e9-d7fb-5bc7-8068-2c6fae9b9549`, compat `"1"`), JSON (`682c06a0-de6a-54ab-a142-c8b1cf79cde6`, compat `"0.21"`), KalshiSDK (`7f3c1d2a-5b84-4e19-9c6d-2a1f8e0b4d73`, compat `"0.1"`, `[sources]` url `https://github.com/varnerlab/kalshi-sdk.git`, rev `main`). Test (`8dfed614-e22c-5e08-85e1-65c5234f0b40`) goes in `[extras]`. Generate the package UUID with `UUIDs.uuid4()`; never type one by hand.
- Exported names, exactly: `KalshiRecording`, `KalshiDownload`, `load`, `download`, `markets`, `trades`, `book`, `snapshot`, `candles`, `gaps`. Every exported method name and every keyword name is one word.
- The `load` methods extend `FileIO.load`, and the `download` method extends `Base.download`. Neither is a new function.
- Prices are stored as `Int` in units of $0.0001 and sizes as `Int` in units of 0.01 contracts. Methods return dollars and contracts as `Float64`.
- Every time is a `DateTime` in UTC. A recorder message's time is its `sending_ts_ms`.
- The package never writes into a recorder folder. The `download(...)` method writes only into a folder that is absent or empty, and calls only Kalshi endpoints that read.
- Never change KalshiSDK (`/Users/jdv27/Desktop/julia_work/kalshi-api-sdk`) and never touch the running recorder (process `92978`) or its folder `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/recordings/earnings-2026-12-17/`, except to read it.
- The network test and acceptance checks 3 and 4 use the user's production configuration `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/conf/Configuration.toml`, read-only, as the approved design describes. The code reads the private key file that configuration names only through `KalshiSDK.load_client`, to sign requests; never open, print, or copy that file yourself.
- Code style: copy KalshiSDK's (`/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/src/Recorder.jl`): a docstring on every function with `### Arguments`, `### Returns`, `### Throws` sections, a `# what this step does -` comment above each step, explicit `for` loops and `if` blocks. No anonymous functions (`x -> ...`, which also rules out `filter(x -> ...)` and `ByRow`), closures, `do` blocks, ternary operators, or `x || throw(...)` / `&& return` control flow. Internal names start with `_`.
- The README and docstrings follow the user's writing rules in `/Users/jdv27/.claude/CLAUDE.md`: full plain sentences, every term defined at first use, and no sentence that starts with a backticked name.
- If you add an attribution line to commit messages, it names the agent that wrote the commit.
- Outside the package folder, the work writes only to Julia's package folder `~/.julia`, to the new folder `/Users/jdv27/Desktop/julia_work/kalshi-notebooks/checks/` (Tasks 7 and 13), and to the two new download folders of Task 13 inside `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/recordings/`. That folder holds the Oracle recording, git ignores it, and the loader reads only its `data/` subfolder, so the two new download folders change neither KalshiSDK nor the Oracle recording.
- Network access: installing KalshiSDK clones its private GitHub repository with the user's git credentials (set `JULIA_PKG_USE_CLI_GIT=true` if Julia's own git client fails), and the network test and Task 13 read from Kalshi's production API.
- Timing: acceptance check 2 (Task 7) needs the recorder still running; the user stops it about 16:30 UTC on 2026-12-18. Tasks 1 to 7 come first, in order.

## Review Focus

1. **A misspelled market ticker** in the keyword `market`, or in `snapshot(r, market, time)`, must throw an error that names the ticker and says that `markets(x)` lists the tickers, never return an empty table. Tests: Task 6 and Task 8.
2. **A window that starts in a quiet stretch:** `book(r; market = m, from = t)` must start with a row at `t` that holds the values in force at `t`, so a plot of the window starts at `t`. Test: Task 6.
3. **A market with no trades or no candlesticks** in a download: its files hold empty lists, and `trades(...)` and `candles(...)` return tables with zero rows and the usual columns. Test: Task 10.
4. **A download that stopped part way** leaves a folder without `download.json`. Loading that folder must say the download is unfinished, and a second `download(...)` into it must refuse, so the user picks a new folder. Tests: Task 10 and Task 11.
5. **A time exactly at the end of a gap** (the time of the fresh snapshot) is outside the gap: `snapshot(...)` returns the fresh book there, and throws one millisecond earlier. Test: Task 8.

---

## File structure

| File | Responsibility | Task |
|---|---|---|
| `Project.toml`, `.gitignore` | package metadata and dependencies | 1 |
| `src/KalshiTools.jl` | the module: imports, `include` lines, exports | 1, then each task adds its lines |
| `src/Numbers.jl` | price, size and time parsing | 2 |
| `src/Files.jl` | folder checks, data file order, reading lines | 3, 10 |
| `src/Types.jl` | `BookMessage`, `KalshiRecording`, `KalshiDownload` | 4, 6, 10 |
| `src/Reading.jl` | reading a recorder folder into memory | 4 |
| `src/Replay.jl` | the replay: best bid and ask table, gap table | 5 |
| `src/Recording.jl` | `load`, `markets`, `trades`, `book`, `gaps`, `snapshot`, `show` for recordings | 6, 8 |
| `src/Candles.jl` | `candles` for both types | 9, 10 |
| `src/Download.jl` | `load`, `markets`, `trades`, `show` for downloads | 10 |
| `src/Fetch.jl` | the `download(...)` method | 11 |
| `README.md` | the package's documentation | 12 |
| `test/runtests.jl`, `test/setup.jl`, `test/<topic>.jl` | tests, one file per task topic | each task |
| `test/fixtures/recording/`, `test/fixtures/download/` | hand-written folders | 3, 10 |
| `/Users/jdv27/Desktop/julia_work/kalshi-notebooks/checks/*.jl` | acceptance checks, outside the package | 7, 13 |

Every test file is included from `test/runtests.jl`. Run the whole suite from the package folder with:

```
julia +release --project=. --startup-file=no -e 'using Pkg; Pkg.test()'
```

---

### Task 1: The package skeleton

**Files:**
- Create: `Project.toml`, `.gitignore`, `src/KalshiTools.jl`, `test/runtests.jl`, `test/setup.jl`

**Interfaces:**
- Produces: the module `KalshiTools`, which imports `FileIO.load` and `Base.download` and exports `load` and `download`. The file `test/setup.jl` defines `const FIXTURES = joinpath(@__DIR__, "fixtures")`.

- [ ] **Step 1: Make the branch.** In the package folder run `git checkout -b build-v1`.

- [ ] **Step 2: Generate the UUID.** Run `julia +release --startup-file=no -e 'using UUIDs; println(uuid4())'` and use its output as the package UUID.

- [ ] **Step 3: Write `Project.toml`** with `name = "KalshiTools"`, that UUID, `authors = ["Jeffrey D Varner"]`, `version = "0.1.0"`, the `[deps]`, `[compat]`, and `[sources]` entries in Global Constraints, `[extras]` with Test, and `[targets]` with `test = ["Test"]`. The `[sources]` entry is:

```toml
[sources]
KalshiSDK = {url = "https://github.com/varnerlab/kalshi-sdk.git", rev = "main"}
```

Write `.gitignore` with the one line `Manifest.toml`.

- [ ] **Step 4: Write the failing test.** `test/runtests.jl`:

```julia
using KalshiTools
using DataFrames
using Dates
using Test
import FileIO
import JSON
import KalshiSDK

include("setup.jl")

@testset "KalshiTools" begin
    @testset "skeleton" begin
        @test KalshiTools.load === FileIO.load
        @test KalshiTools.download === Base.download
    end
end
```

For now, the file `test/setup.jl` holds only the `FIXTURES` constant.

- [ ] **Step 5: Run it to see it fail.** Run the suite command. Expected: an error that the package `KalshiTools` has no module file, or that `src/KalshiTools.jl` is missing.

- [ ] **Step 6: Write `src/KalshiTools.jl`:** the module with `using DataFrames`, `using Dates`, `import JSON`, `import KalshiSDK`, `import FileIO: load`, `import Base: download`, and `export load, download`. Later tasks add their `include(...)` and `export` lines.

- [ ] **Step 7: Run the suite.** Expected: `skeleton` passes 2 tests. If Pkg cannot clone KalshiSDK, run the command again with `JULIA_PKG_USE_CLI_GIT=true` in front of it.

- [ ] **Step 8: Commit.**

```bash
git add Project.toml .gitignore src/KalshiTools.jl test/runtests.jl test/setup.jl
git commit -m "Add the KalshiTools package skeleton and its dependencies"
```

---

### Task 2: Prices, sizes and times

**Files:**
- Create: `src/Numbers.jl`, `test/numbers.jl`

**Interfaces:**
- Produces (all internal):
  - `_price(s::AbstractString)::Int`: a dollar string with at most 4 decimals, in units of $0.0001.
  - `_size(s::AbstractString)::Int`: a contract count with at most 2 decimals, in units of 0.01 contracts. The value may be negative.
  - `_dollars(p::Int)::Float64`: returns `p / 10_000`.
  - `_contracts(n::Int)::Float64`: returns `n / 100`.
  - `_mstime(ms::Integer)::DateTime`: returns `DateTime(1970) + Millisecond(ms)`.
  - `_isotime(s::AbstractString)::DateTime`: reads `"2026-12-13T22:00:00"`, `"2026-12-13T22:05:15.874"`, `"2026-12-14T21:22:21.568941Z"` and `"2026-10-18T00:00:00Z"`. It drops a trailing `Z` and keeps at most 3 decimals of the seconds.

- [ ] **Step 1: Write the failing test** `test/numbers.jl`, and add `include("numbers.jl")` to `test/runtests.jl`:

```julia
@testset "numbers" begin
    @test KalshiTools._price("0.2900") == 2900
    @test KalshiTools._price("1.0000") == 10000
    @test KalshiTools._price("0.45") == 4500
    @test KalshiTools._size("15.23") == 1523
    @test KalshiTools._size("-20.00") == -2000
    @test KalshiTools._size("30154.38") == 3015438
    @test KalshiTools._size("1") == 100
    @test_throws ArgumentError KalshiTools._price("0.12345")
    @test_throws ArgumentError KalshiTools._size("1.005")
    @test_throws ArgumentError KalshiTools._size("abc")

    # sizes add without rounding error: 10.00 + 3 × 0.10 is exactly 10.3 -
    total = KalshiTools._size("10.00")
    for k in 1:3
        total = total + KalshiTools._size("0.10")
    end
    @test KalshiTools._contracts(total) == 10.3
    @test KalshiTools._dollars(4200) == 0.42

    @test KalshiTools._mstime(1797199515652) == DateTime(2026, 12, 13, 22, 5, 15, 652)
    @test KalshiTools._isotime("2026-12-13T22:00:00") == DateTime(2026, 12, 13, 22)
    @test KalshiTools._isotime("2026-12-13T22:05:15.874") == DateTime(2026, 12, 13, 22, 5, 15, 874)
    @test KalshiTools._isotime("2026-12-14T21:22:21.568941Z") == DateTime(2026, 12, 14, 21, 22, 21, 568)
    @test KalshiTools._isotime("2026-10-18T00:00:00Z") == DateTime(2026, 10, 18)
end
```

- [ ] **Step 2: Run the suite to see it fail.** Expected: `UndefVarError: _price`.

- [ ] **Step 3: Implement the six functions in `src/Numbers.jl`** and add `include("Numbers.jl")` to the module. Parse the digits of the string as integers (split at the decimal point and pad the fraction with zeros); never go through `Float64`. Throw `ArgumentError` naming the string when it is not a number or has too many decimals.

- [ ] **Step 4: Run the suite.** Expected: all `numbers` tests pass.

- [ ] **Step 5: Commit** with the message `Parse Kalshi prices, sizes and times exactly`.

---

### Task 3: The recorder folder's files

**Files:**
- Create: `src/Files.jl`, `test/files.jl`, `test/fixtures/recording/events.jsonl`, `test/fixtures/recording/heartbeat.json`, and four files in `test/fixtures/recording/data/`
- Modify: `test/setup.jl`

**Interfaces:**
- Produces (internal):
  - `_check_recording(path::AbstractString)::Nothing`: throws `ArgumentError` with these messages:
    - when `path` is not a folder: `"no folder at $(path)"`
    - when `path` holds `download.json`: `"this folder holds a Kalshi download; use load(KalshiDownload, path)"`
    - when `path/data/` holds no recorder data file: `"no recorder data files in $(path)/data"`
    - when `path/events.jsonl` is missing: `"no events.jsonl in $(path)"`
  - `_datafiles(path::AbstractString)::Vector{String}`: returns the full paths of the recorder data files in `path/data/`, in reading order.
  - `_lines(file::AbstractString)::Vector{String}`: returns the lines of a plain or `.gz` file.
- Produces (tests): `recording_fixture()::String` in `test/setup.jl`.

**Rules for `_datafiles`:**
- A data file name matches `r"^(.+)-(\d{4}-\d{2}-\d{2}T\d{2})(-part(\d+))?\.jsonl(\.gz)?$"`. Ignore every other entry.
- When both `X.jsonl` and `X.jsonl.gz` exist, keep only `X.jsonl`.
- Sort by the hour stamp, then by the part number (the first file of an hour is part 1), then by the label.

**Rules for `_lines`:**
- Read a `.gz` file through `gzip -dc`, the same tool the recorder uses.
- If `gzip` exits with an error, keep the lines it gave, and warn with the message `"gzip could not read all of $(file); kept the lines before the error"`.

- [ ] **Step 1: Write the fixture.** Copy these files exactly. They hold two markets over two runs of the recorder: a disconnect at 22:30, a stop at 23:10, a restart at 23:20 that writes a `part2` file, a jump in the order book's `seq` at 23:30, an empty snapshot at 23:40, and a delta at 00:01 that would make a size negative. Every file ends with a newline.

`test/fixtures/recording/events.jsonl`:

```
{"event":"started","time":"2026-12-13T22:00:00","pid":1,"markets":["KXA-1","KXB-2"],"level":"info"}
{"event":"connected","time":"2026-12-13T22:00:01","level":"info"}
{"event":"disconnected","time":"2026-12-13T22:30:00","reason":"test","level":"info"}
{"event":"connected","time":"2026-12-13T22:30:01","level":"info"}
{"event":"rotated","time":"2026-12-13T23:00:00","closed":"multi-2026-12-13T22.jsonl","level":"info"}
{"event":"stopped","time":"2026-12-13T23:10:00","level":"info"}
{"event":"started","time":"2026-12-13T23:20:00","pid":2,"markets":["KXA-1","KXB-2"],"level":"info"}
{"event":"connected","time":"2026-12-13T23:20:01","level":"info"}
{"event":"empty_snapshot","time":"2026-12-13T23:40:00.500","market_ticker":"KXB-2","level":"info"}
```

`test/fixtures/recording/heartbeat.json`:

```
{"time":"2026-12-14T00:02:05","running":true,"counters":{"messages":22,"messages_orderbook_delta":11,"messages_orderbook_snapshot":8,"messages_trade":3,"gaps":1,"write_errors":0}}
```

`test/fixtures/recording/data/multi-2026-12-13T22.jsonl`:

```
{"type":"orderbook_snapshot","sid":2,"seq":1,"sending_ts_ms":1797199202000,"recv_time":"2026-12-13T22:00:02.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","yes_dollars_fp":[["0.4000","10.00"],["0.4200","5.50"]],"no_dollars_fp":[["0.5500","7.00"],["0.5000","3.00"]]}}
{"type":"orderbook_snapshot","sid":2,"seq":2,"sending_ts_ms":1797199202100,"recv_time":"2026-12-13T22:00:02.110","recv_ts_ns":0,"msg":{"market_ticker":"KXB-2","yes_dollars_fp":[["0.1000","100.00"]]}}
{"type":"orderbook_delta","sid":2,"seq":3,"sending_ts_ms":1797199260000,"recv_time":"2026-12-13T22:01:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","side":"yes","price_dollars":"0.4300","delta_fp":"2.25","ts_ms":1797199260000}}
{"type":"trade","sid":1,"seq":1,"sending_ts_ms":1797199290000,"recv_time":"2026-12-13T22:01:30.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","yes_price_dollars":"0.4300","no_price_dollars":"0.5700","count_fp":"2.25","taker_side":"no","trade_id":"a1","ts_ms":1797199290000}}
{"type":"orderbook_delta","sid":2,"seq":4,"sending_ts_ms":1797199320000,"recv_time":"2026-12-13T22:02:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","side":"yes","price_dollars":"0.4300","delta_fp":"-2.25","ts_ms":1797199320000}}
{"type":"orderbook_delta","sid":2,"seq":5,"sending_ts_ms":1797199380000,"recv_time":"2026-12-13T22:03:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","side":"no","price_dollars":"0.5500","delta_fp":"-7.00","ts_ms":1797199380000}}
{"type":"orderbook_delta","sid":2,"seq":6,"sending_ts_ms":1797199440000,"recv_time":"2026-12-13T22:04:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","side":"yes","price_dollars":"0.4000","delta_fp":"0.10","ts_ms":1797199440000}}
{"type":"orderbook_delta","sid":2,"seq":7,"sending_ts_ms":1797199440001,"recv_time":"2026-12-13T22:04:00.011","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","side":"yes","price_dollars":"0.4000","delta_fp":"0.10","ts_ms":1797199440001}}
{"type":"orderbook_delta","sid":2,"seq":8,"sending_ts_ms":1797199440002,"recv_time":"2026-12-13T22:04:00.012","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","side":"yes","price_dollars":"0.4000","delta_fp":"0.10","ts_ms":1797199440002}}
{"type":"orderbook_snapshot","sid":2,"seq":1,"sending_ts_ms":1797201002000,"recv_time":"2026-12-13T22:30:02.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","yes_dollars_fp":[["0.4100","4.00"]],"no_dollars_fp":[["0.5600","6.00"]]}}
{"type":"trade","sid":1,"seq":1,"sending_ts_ms":1797201600000,"recv_time":"2026-12-13T22:40:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXB-2","yes_price_dollars":"0.1000","no_price_dollars":"0.9000","count_fp":"1.00","taker_side":"yes","trade_id":"b1","ts_ms":1797201600000}}
{"type":"orderbook_delta","sid":2,"seq":2,"sending_ts_ms":1797201900000,"recv_time":"2026-12-13T22:45:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXB-2","side":"yes","price_dollars":"0.1000","delta_fp":"-50.00","ts_ms":1797201900000}}
{"type":"orderbook_snapshot","sid":2,"seq":3,"sending_ts_ms":1797202200000,"recv_time":"2026-12-13T22:50:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXB-2","yes_dollars_fp":[["0.1100","20.00"]],"no_dollars_fp":[["0.8500","1.00"]]}}
```

`test/fixtures/recording/data/multi-2026-12-13T23.jsonl`:

```
{"type":"orderbook_delta","sid":2,"seq":4,"sending_ts_ms":1797202830000,"recv_time":"2026-12-13T23:00:30.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","side":"no","price_dollars":"0.5600","delta_fp":"-6.00","ts_ms":1797202830000}}
{"type":"trade","sid":1,"seq":3,"sending_ts_ms":1797203100000,"recv_time":"2026-12-13T23:05:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","yes_price_dollars":"0.4100","no_price_dollars":"0.5900","count_fp":"1.00","taker_side":"yes","trade_id":"a2","ts_ms":1797203100000}}
```

`test/fixtures/recording/data/multi-2026-12-13T23-part2.jsonl`:

```
{"type":"orderbook_snapshot","sid":2,"seq":1,"sending_ts_ms":1797204002000,"recv_time":"2026-12-13T23:20:02.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","yes_dollars_fp":[["0.3900","8.00"]],"no_dollars_fp":[["0.5900","2.00"]]}}
{"type":"orderbook_snapshot","sid":2,"seq":2,"sending_ts_ms":1797204002100,"recv_time":"2026-12-13T23:20:02.110","recv_ts_ns":0,"msg":{"market_ticker":"KXB-2","yes_dollars_fp":[["0.1200","5.00"]],"no_dollars_fp":[["0.8700","5.00"]]}}
{"type":"orderbook_delta","sid":2,"seq":4,"sending_ts_ms":1797204600000,"recv_time":"2026-12-13T23:30:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","side":"yes","price_dollars":"0.3900","delta_fp":"1.00","ts_ms":1797204600000}}
{"type":"orderbook_snapshot","sid":2,"seq":5,"sending_ts_ms":1797205200000,"recv_time":"2026-12-13T23:40:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXB-2"}}
```

`test/fixtures/recording/data/multi-2026-12-14T00.jsonl`:

```
{"type":"orderbook_snapshot","sid":2,"seq":6,"sending_ts_ms":1797206410000,"recv_time":"2026-12-14T00:00:10.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","yes_dollars_fp":[["0.3800","1.00"]],"no_dollars_fp":[["0.6000","1.00"]]}}
{"type":"orderbook_delta","sid":2,"seq":7,"sending_ts_ms":1797206460000,"recv_time":"2026-12-14T00:01:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXA-1","side":"yes","price_dollars":"0.3800","delta_fp":"-2.00","ts_ms":1797206460000}}
{"type":"orderbook_delta","sid":2,"seq":8,"sending_ts_ms":1797206520000,"recv_time":"2026-12-14T00:02:00.010","recv_ts_ns":0,"msg":{"market_ticker":"KXB-2","side":"yes","price_dollars":"0.2000","delta_fp":"3.00","ts_ms":1797206520000}}
```

- [ ] **Step 2: Add `recording_fixture()` to `test/setup.jl`.** It copies `FIXTURES/recording` into a new `mktempdir()` and returns the copy's path, after changing the copy to look like a folder the recorder is still writing:
  1. Compress `data/multi-2026-12-13T22.jsonl` and `data/multi-2026-12-13T23.jsonl` with ``run(`gzip $(file)`)``, which replaces each with its `.gz`.
  2. Append the half-written line `{"type":"orderbook_delta","sid":2,"seq":9,"msg":{"delta_fp":"1.00","ts_ms` to `data/multi-2026-12-14T00.jsonl` with no newline after it.
  3. Compress `data/multi-2026-12-14T00.jsonl` with ``read(`gzip -c $(file)`)``, and write the first 20 bytes of the result to `data/multi-2026-12-14T00.jsonl.gz`, as when `gzip` is still compressing the newest hour.

- [ ] **Step 3: Write the failing test** `test/files.jl`, and include it from `test/runtests.jl`:

```julia
@testset "files" begin
    path = recording_fixture()
    files = KalshiTools._datafiles(path)
    @test basename.(files) == ["multi-2026-12-13T22.jsonl.gz", "multi-2026-12-13T23.jsonl.gz",
        "multi-2026-12-13T23-part2.jsonl", "multi-2026-12-14T00.jsonl"]
    @test length(KalshiTools._lines(files[1])) == 13
    @test length(KalshiTools._lines(files[4])) == 4

    # a damaged archive keeps what gzip could read, and warns -
    damaged = joinpath(mktempdir(), "multi-2026-12-13T05.jsonl.gz")
    write(damaged, read(joinpath(path, "data", "multi-2026-12-14T00.jsonl.gz")))
    @test_logs (:warn, r"gzip could not read all of") KalshiTools._lines(damaged)

    @test KalshiTools._check_recording(path) === nothing
    @test_throws "no folder at" KalshiTools._check_recording(joinpath(path, "nothing-here"))
    empty = mktempdir()
    mkpath(joinpath(empty, "data"))
    write(joinpath(empty, "events.jsonl"), "")
    @test_throws "no recorder data files" KalshiTools._check_recording(empty)
    noevents = mktempdir()
    cp(joinpath(path, "data"), joinpath(noevents, "data"))
    @test_throws "no events.jsonl" KalshiTools._check_recording(noevents)
    download = mktempdir()
    write(joinpath(download, "download.json"), "{}")
    @test_throws "use load(KalshiDownload, path)" KalshiTools._check_recording(download)
end
```

- [ ] **Step 4: Run the suite to see it fail.** Expected: `UndefVarError: _datafiles`.

- [ ] **Step 5: Implement `_check_recording`, `_datafiles` and `_lines` in `src/Files.jl`** by the rules in this task, and include the file in the module.

- [ ] **Step 6: Run the suite.** Expected: `files` passes.

- [ ] **Step 7: Commit** with the message `Find and read a recorder folder's data files in the order they were written`.

---

### Task 4: Reading a recording into memory

**Files:**
- Create: `src/Types.jl`, `src/Reading.jl`, `test/reading.jl`

**Interfaces:**
- Consumes: `_datafiles`, `_lines` (Task 3); `_price`, `_size`, `_mstime`, `_isotime` (Task 2).
- Produces:
  - The internal type in `src/Types.jl`, with fields in this order:

    ```julia
    struct BookMessage
        time::DateTime                  # Kalshi's send time, from sending_ts_ms
        recv::DateTime                  # the recorder's receive time, from recv_time
        seq::Int
        market::String
        snapshot::Bool                  # true for orderbook_snapshot, false for orderbook_delta
        side::Symbol                    # :yes or :no for a delta, :none for a snapshot
        price::Int                      # a delta's price, in $0.0001; 0 for a snapshot
        change::Int                     # a delta's signed size, in 0.01 contracts; 0 for a snapshot
        yes::Vector{Tuple{Int,Int}}     # a snapshot's YES bids as (price, size); empty for a delta
        no::Vector{Tuple{Int,Int}}      # a snapshot's NO bids as (price, size); empty for a delta
    end
    ```

    A delta's `yes` and `no` fields share one constant empty vector, `const _NOLEVELS = Tuple{Int,Int}[]`, which the package never changes. This keeps a million deltas from allocating two million empty vectors.
  - `_readrecording(path::AbstractString)`: returns the named tuple `(stream, trades, events, heartbeat, skipped)`:
    - `stream::Vector{BookMessage}`: every order book message, in reading order.
    - `trades::DataFrame`: one row per trade, in reading order, with the columns `time`, `market`, `yes_price`, `no_price`, `count`, `taker`, `id`, `seq`, and `recv`.
    - `events::Vector{Dict{String,Any}}`: the lines of `events.jsonl`, in order.
    - `heartbeat::Dict{String,Any}`: the parsed `heartbeat.json`, or an empty `Dict` when the file is missing.
    - `skipped::Int`: the number of lines skipped.

**Rules:**
- Messages are told apart by `type`. A line of any other `type` is ignored without a warning.
- A line that is not complete JSON, or whose message lacks a field this task reads, is skipped with the warning `"skipped line $(n) of $(file): not complete JSON"` or `"skipped line $(n) of $(file): $(reason)"`, and counted in `skipped`.
- A snapshot side that is missing from the message is an empty side.

- [ ] **Step 1: Write the failing test** `test/reading.jl`, and include it from `test/runtests.jl`:

```julia
@testset "reading" begin
    path = recording_fixture()
    raw = @test_logs (:warn, r"skipped line 4 of .*multi-2026-12-14T00.jsonl") KalshiTools._readrecording(path)
    @test raw.skipped == 1
    @test length(raw.stream) == 19
    @test count(m -> m.snapshot, raw.stream) == 8
    @test raw.stream[1].yes == [(4000, 1000), (4200, 550)]
    @test raw.stream[1].no == [(5500, 700), (5000, 300)]
    @test raw.stream[2].no == Tuple{Int,Int}[]
    @test raw.stream[3].side == :yes && raw.stream[3].price == 4300 && raw.stream[3].change == 225
    @test raw.stream[1].time == DateTime(2026, 12, 13, 22, 0, 2)
    @test raw.stream[1].recv == DateTime(2026, 12, 13, 22, 0, 2, 10)

    # the part2 file comes after the first file of its hour -
    @test raw.stream[12].time == DateTime(2026, 12, 13, 23, 0, 30)
    @test raw.stream[13].time == DateTime(2026, 12, 13, 23, 20, 2)

    @test raw.trades.id == ["a1", "b1", "a2"]
    @test raw.trades.count == [2.25, 1.0, 1.0]
    @test raw.trades.yes_price == [0.43, 0.10, 0.41]
    @test raw.trades.no_price == [0.57, 0.90, 0.59]
    @test raw.trades.taker == ["no", "yes", "yes"]
    @test raw.trades.seq == [1, 1, 3]
    @test raw.trades.time[1] == DateTime(2026, 12, 13, 22, 1, 30)
    @test length(raw.events) == 9
    @test raw.heartbeat["counters"]["messages_orderbook_delta"] == 11
end
```

The anonymous function in `count(m -> m.snapshot, ...)` is allowed here because the style rule covers package code only.

- [ ] **Step 2: Run the suite to see it fail.** Expected: `UndefVarError: _readrecording`.

- [ ] **Step 3: Implement `BookMessage`, `_NOLEVELS` and `_readrecording(path)`** in `src/Types.jl` and `src/Reading.jl`, and include both files in the module (`Types.jl` first). In the trade table, store `yes_price`, `no_price` and `count` as `Float64` dollars and contracts, converted through `_price` and `_size`.

- [ ] **Step 4: Run the suite.** Expected: `reading` passes.

- [ ] **Step 5: Commit** with the message `Read a recorder folder into order book messages and a trade table`.

---

### Task 5: The replay, which builds the best bid and ask table and the gap table

**Files:**
- Create: `src/Replay.jl`, `test/replay.jl`

**Interfaces:**
- Consumes: `BookMessage`, `_readrecording` (Task 4); `_dollars`, `_contracts`, `_isotime` (Task 2).
- Produces: `_replay(stream::Vector{BookMessage}, trades::DataFrame, events::Vector{Dict{String,Any}})` returns the tuple `(tops, gaps, dropped)`:
  - `tops::DataFrame`: the columns `time::DateTime`, `market::String`, `bid`, `bid_size`, `ask`, `ask_size` (each `Union{Missing,Float64}`), in the order the rows were made.
  - `gaps::DataFrame`: the columns `market::Union{Missing,String}`, `from::DateTime`, `to::Union{Missing,DateTime}`, `cause::String`, sorted by `from` and then by `market`.
  - `dropped::Int`: the number of deltas dropped because their market was in a gap.

**The replay, step by step.** These rules implement the spec's section "Gaps and inconsistencies"; where the two differ, the spec wins and the difference is a bug in this plan.

- **State.** Each market has its YES bids and NO bids (`Dict{Int,Int}` from price to size), a flag for whether it is in a gap, and the row of its open gap. The current run's market list comes from the latest `started` event. The builder may cache each side's best price.
- **Order.** Walk the stream in order. Before each message `m`, handle every event not yet handled whose `time` is at or before `m.recv`, in the order of `events.jsonl`. After the last message, handle the remaining events. Events and `recv` share the recorder's clock; that is why the merge uses `recv`, while every table row uses `time`.
- **Opening a gap** for a market at time `t` with a cause: if the market is already in a gap, do nothing, so that one stretch of missing data gives one row. Otherwise push the row `(market, t, missing, cause)` and mark the market as in a gap.
- **Events:**
  - `started`: when an earlier run exists, open `"stopped"` for every market of the earlier run. The gap starts at the earlier run's first closing event (`stopped`, `interrupted`, `duration_reached`, `stream_failed`, `record_loop_failed`, `process_exiting`) or, when it has none, at the `time` of its last message, order book or trade, received before this `started` event. Then set the run's market list to this event's `markets` and open `"start"` at this event's time for every market on the list.
  - `disconnected`: open `"disconnected"` for every market of the current run.
  - `sequence_gap`, when its `channel` is not `"trade"`: open `"sequence gap"` for every market of the current run. The replay ignores a `sequence_gap` event on the `"trade"` channel, because the trade check in this task finds the same jump.
  - `write_failed`: open `"write failed"` for every market of the current run.
  - Every other event changes nothing.
- **Each order book message `m`:**
  1. Check its `seq` against the previous order book message's `seq`. When `m.seq` is not `1` and not the previous `seq` plus 1, open `"sequence gap"` at `m.time` for every market of the current run. A `seq` of `1` starts a new count after a reconnect or a new run.
  2. A market that no `started` event listed, whose first message is a delta, gets `"start"` at that delta's `time`.
  3. A snapshot replaces the market's two sides. If the market was in a gap, the snapshot closes it: set the row's `to` to `m.time`.
  4. A delta on a market in a gap is dropped and counted in `dropped`. Otherwise add `m.change` to the size at `m.price` on `m.side`. A level whose size reaches 0 is removed. A size below 0 opens `"inconsistent"` at `m.time` for this market.
  5. If the market is not in a gap and both sides have orders, a best YES bid at or above the best YES ask opens `"inconsistent"` at `m.time` for this market.
- **Rows of `tops`.** After each event or message that touches a market, compute its four values: `missing` for every value while the market is in a gap, `missing` for a side with no orders, and otherwise the best YES bid with its size, and $1 minus the best NO bid with that NO bid's size. Push a row only when the four values differ, by `isequal`, from that market's last row, or when the market has no row yet. The row's time is the message's `time`, or, for a gap that an event opened, the gap's `from`.
- **Trade gaps.** Walk the trade table in order. A trade whose `seq` is not `1` and not the previous trade's `seq` plus 1 adds the row `(missing, previous trade's time, this trade's time, "trade gap")`.

- [ ] **Step 1: Write the failing test** `test/replay.jl`, and include it from `test/runtests.jl`. The expected tables follow from the fixture by the rules above:

```julia
@testset "replay" begin
    raw = KalshiTools._readrecording(recording_fixture())
    tops, gaps, dropped = KalshiTools._replay(raw.stream, raw.trades, raw.events)
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    @test dropped == 2
    @test isequal(gaps.market, ["KXA-1", "KXB-2", "KXA-1", "KXB-2", missing, "KXA-1", "KXB-2",
        "KXA-1", "KXB-2", "KXA-1"])
    @test gaps.from == [t(22, 0), t(22, 0), t(22, 30), t(22, 30), t(22, 40), t(23, 10), t(23, 10),
        t(23, 30), t(23, 30), t(0, 1; day = 14)]
    @test isequal(gaps.to, [t(22, 0, 2), t(22, 0, 2, 100), t(22, 30, 2), t(22, 50), t(23, 5),
        t(23, 20, 2), t(23, 20, 2, 100), t(0, 0, 10; day = 14), t(23, 40), missing])
    @test gaps.cause == ["start", "start", "disconnected", "disconnected", "trade gap", "stopped",
        "stopped", "sequence gap", "sequence gap", "inconsistent"]

    a = tops[tops.market .== "KXA-1", :]
    @test a.time == [t(22, 0), t(22, 0, 2), t(22, 1), t(22, 2), t(22, 3), t(22, 30), t(22, 30, 2),
        t(23, 0, 30), t(23, 10), t(23, 20, 2), t(23, 30), t(0, 0, 10; day = 14), t(0, 1; day = 14)]
    @test isequal(a.bid, [missing, 0.42, 0.43, 0.42, 0.42, missing, 0.41, 0.41, missing, 0.39,
        missing, 0.38, missing])
    @test isequal(a.bid_size, [missing, 5.5, 2.25, 5.5, 5.5, missing, 4.0, 4.0, missing, 8.0,
        missing, 1.0, missing])
    @test isequal(a.ask, [missing, 0.45, 0.45, 0.45, 0.50, missing, 0.44, missing, missing, 0.41,
        missing, 0.40, missing])
    @test isequal(a.ask_size, [missing, 7.0, 7.0, 7.0, 3.0, missing, 6.0, missing, missing, 2.0,
        missing, 1.0, missing])

    b = tops[tops.market .== "KXB-2", :]
    @test b.time == [t(22, 0), t(22, 0, 2, 100), t(22, 30), t(22, 50), t(23, 10), t(23, 20, 2, 100),
        t(23, 30), t(0, 2; day = 14)]
    @test isequal(b.bid, [missing, 0.10, missing, 0.11, missing, 0.12, missing, 0.20])
    @test isequal(b.ask, [missing, missing, missing, 0.15, missing, 0.13, missing, missing])

    # a crossed book: YES bid 0.60 and NO bid 0.45, so the YES ask is 0.55 -
    x = DateTime(2026, 12, 13, 22)
    crossed = [KalshiTools.BookMessage(x, x, 1, "KXZ-9", true, :none, 0, 0, [(6000, 100)], [(4500, 100)])]
    empty_trades = raw.trades[1:0, :]
    _, crossed_gaps, _ = KalshiTools._replay(crossed, empty_trades, Dict{String,Any}[])
    @test crossed_gaps.cause == ["inconsistent"]
    @test crossed_gaps.market == ["KXZ-9"]
end
```

The helper `t(...)` is a short one-line function defined inside the test set, which the style rule allows in tests.

- [ ] **Step 2: Run the suite to see it fail.** Expected: `UndefVarError: _replay`.

- [ ] **Step 3: Implement `_replay`** in `src/Replay.jl` by the rules in this task, and include it in the module. If a test value disagrees with the rules, stop and report the disagreement; do not change the test to match the code.

- [ ] **Step 4: Run the suite.** Expected: `replay` passes.

- [ ] **Step 5: Commit** with the message `Replay a recording into a best bid and ask table and a gap table`.

---

### Task 6: `load(KalshiRecording, path)` and the methods that read its tables

**Files:**
- Create: `src/Recording.jl`, `test/recording.jl`
- Modify: `src/Types.jl` (add `KalshiRecording`), `src/KalshiTools.jl` (exports)

**Interfaces:**
- Consumes: `_check_recording` (Task 3), `_readrecording` (Task 4), `_replay` (Task 5).
- Produces:
  - The exported type, with fields in this order:

    ```julia
    struct KalshiRecording
        path::String
        markets::Vector{String}             # sorted: every started event's markets and every ticker seen
        stream::Vector{BookMessage}
        index::Dict{String,Vector{Int}}     # market => the positions of its messages in stream
        trades::DataFrame                   # the trade table of _readrecording, with seq and recv
        tops::DataFrame
        gaps::DataFrame
        events::Vector{Dict{String,Any}}
        heartbeat::Dict{String,Any}
        counts::Dict{String,Int}            # "snapshots", "deltas", "trades", "skipped", "dropped"
        first_time::DateTime                # the earliest message time, order book or trade
        last_time::DateTime                 # the latest message time, order book or trade
    end
    ```

  - `load(::Type{KalshiRecording}, path::AbstractString)::KalshiRecording`: throws `ArgumentError("the data files in $(path) hold no messages")` when nothing was read.
  - `markets(r::KalshiRecording)::Vector{String}`.
  - `trades(r::KalshiRecording; market = nothing, from = nothing, to = nothing)::DataFrame`: returns the columns `time, market, yes_price, no_price, count, taker, id`.
  - `book(r::KalshiRecording; market = nothing, from = nothing, to = nothing)::DataFrame`: returns the columns `time, market, bid, bid_size, ask, ask_size`.
  - `gaps(r::KalshiRecording; market = nothing)::DataFrame`.
  - `Base.show(io::IO, ::MIME"text/plain", r::KalshiRecording)`.
  - The internal helper `_window(x, market, from, to)` checks the keywords and throws, for every method that takes them:
    - for a ticker not in `markets(x)`: `ArgumentError("no market named $(market); markets(x) lists the markets")`
    - when `from` is after `to`: `ArgumentError("from ($(from)) is after to ($(to))")`

**Rules:**
- The keyword `market` keeps that market's rows. The keywords `from` and `to` keep the rows whose `time` is at or after `from` and at or before `to`.
- **The start of a `book` window:** when `from` is given, each market's rows begin with one row at time `from` that holds the market's values in force at `from`, which are those of its last row at or before `from`. Leave this row out when the market has no row before `from`, or has a row exactly at `from`. This is a call made in this plan, so that a plot of the window starts at `from`; the docstring of `book` states it.
- The call `gaps(r; market = m)` keeps the market's rows and every row whose `market` is `missing`.
- The `show` method prints exactly these lines, where the last line reads `the recorder's counts: none (no heartbeat.json)` when `heartbeat.json` is missing:

  ```
  KalshiRecording of <path>
    markets: 2
    from 2026-12-13T22:00:02 to 2026-12-14T00:02:00 (UTC)
    messages: 11 deltas, 8 snapshots, 3 trades
    lines skipped: 1, deltas dropped in gaps: 2
    gaps: 10
    the recorder's counts: 11 deltas, 8 snapshots, 3 trades, 1 gaps, 0 write errors
  ```

- [ ] **Step 1: Write the failing test** `test/recording.jl`, and include it from `test/runtests.jl`:

```julia
@testset "recording" begin
    path = recording_fixture()
    r = @test_logs (:warn,) match_mode = :any load(KalshiRecording, path)
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    @test r isa KalshiRecording
    @test markets(r) == ["KXA-1", "KXB-2"]
    @test names(trades(r)) == ["time", "market", "yes_price", "no_price", "count", "taker", "id"]
    @test trades(r; market = "KXB-2").id == ["b1"]
    @test trades(r; from = t(22, 30)).id == ["b1", "a2"]
    @test nrow(book(r; market = "KXA-1")) == 13
    @test nrow(book(r)) == 21

    # a window that starts between two changes starts with the values in force -
    w = book(r; market = "KXA-1", from = t(22, 2, 30), to = t(22, 31))
    @test w.time == [t(22, 2, 30), t(22, 3), t(22, 30), t(22, 30, 2)]
    @test isequal(w.bid, [0.42, 0.42, missing, 0.41])
    @test isequal(w.ask, [0.45, 0.50, missing, 0.44])

    @test nrow(gaps(r)) == 10
    @test isequal(gaps(r; market = "KXB-2").market, ["KXB-2", "KXB-2", missing, "KXB-2", "KXB-2"])

    @test_throws "markets(x) lists the markets" book(r; market = "KXA-9")
    @test_throws "markets(x) lists the markets" trades(r; market = "KXA-9")
    @test_throws "is after to" trades(r; from = t(0, 0; day = 14), to = t(22, 0))

    text = sprint(show, MIME"text/plain"(), r)
    @test occursin("markets: 2", text)
    @test occursin("from 2026-12-13T22:00:02 to 2026-12-14T00:02:00 (UTC)", text)
    @test occursin("messages: 11 deltas, 8 snapshots, 3 trades", text)
    @test occursin("lines skipped: 1, deltas dropped in gaps: 2", text)
    @test occursin("gaps: 10", text)
    @test occursin("the recorder's counts: 11 deltas, 8 snapshots, 3 trades, 1 gaps, 0 write errors", text)

    folder = mktempdir()
    write(joinpath(folder, "download.json"), "{}")
    @test_throws "use load(KalshiDownload, path)" load(KalshiRecording, folder)
end
```

- [ ] **Step 2: Run the suite to see it fail.** Expected: `UndefVarError: KalshiRecording`.

- [ ] **Step 3: Implement the type, the methods and `_window`.** Add the `load` method as `function load(::Type{KalshiRecording}, path::AbstractString)`; the module's `import FileIO: load` makes it a method of FileIO's function. Add `include("Recording.jl")` and the line `export KalshiRecording, markets, trades, book, gaps` to the module. Write each docstring in the user's voice, and in the docstring of `book` state the rule for the start of a window.

- [ ] **Step 4: Run the suite.** Expected: `recording` passes, and every earlier test set still passes.

- [ ] **Step 5: Commit** with the message `Load a recorder folder and read its trades, best bid and ask, and gaps`.

---

### Task 7: Acceptance checks 1 and 2 on the real recordings (before 16:30 UTC on 2026-12-18)

**Files:**
- Create: `/Users/jdv27/Desktop/julia_work/kalshi-notebooks/checks/check_recordings.jl` (outside the package; the folder does not exist yet, so create it, and do not make it a git repository)

**Interfaces:**
- Consumes: `load`, `markets`, `gaps`, and the fields `counts`, `heartbeat` and `markets` of `KalshiRecording` (Task 6).

**What the script does.** It runs both checks, prints every result with the expected value next to it, and ends with one line per check: `CHECK 1 PASSED`, `CHECK 1 FAILED: <what>`, and the same for check 2.

1. **Check 1, the Oracle recording.** Load `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/recordings` and time the load. Expect:
   - 14 markets
   - `counts["deltas"] == 208850`, `counts["snapshots"] == 14`, `counts["trades"] == 955`
   - `counts["skipped"] == 0`
   - exactly 14 gap rows, all with the cause `"start"`, and each row's `to` equal to the time of that market's first snapshot

   Print the load time and `Base.summarysize(r)` in MB.
2. **Check 2, this week's recording, which is still being written.**
   1. Note the time with `now(UTC)` and confirm that process 92978 is alive with ``run(`kill -0 92978`)``, which only checks that the process exists.
   2. Load `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/recordings/earnings-2026-12-17` and note the time again as the load's end.
   3. Every 5 seconds, for at most 120 seconds, read `heartbeat.json` until its `time` is after the load's end. The recorder flushes its data file each time it writes the heartbeat, so a heartbeat newer than the load counts every line the load read.
   4. Expect each of the three message counts to be at most the matching counter of that heartbeat (`messages_orderbook_delta`, `messages_orderbook_snapshot`, `messages_trade`).
   5. Expect `"disconnected"` gap rows starting at 2026-12-17T08:29:06.127 and at 2026-12-17T08:41:38.520, one for every market of the run at that time (115 at each).
   6. Print the number of gap rows for each cause, `counts["skipped"]` (0 or 1 is expected, for the line being written), `counts["dropped"]`, the load time, and `Base.summarysize(r)`.
   7. Confirm again that process 92978 is alive.

- [ ] **Step 1: Write the script.**
- [ ] **Step 2: Run it.** `julia +release --project=/Users/jdv27/Desktop/julia_work/kalshi-tools-package --startup-file=no /Users/jdv27/Desktop/julia_work/kalshi-notebooks/checks/check_recordings.jl`. Expected: `CHECK 1 PASSED` and `CHECK 2 PASSED`.
- [ ] **Step 3: Report.** Give the user the printed results. For any failure, find the cause in the data before changing package code; do not change the expected numbers in the script.

---

### Task 8: `snapshot(r, market, time)`

**Files:**
- Modify: `src/Recording.jl`, `src/KalshiTools.jl` (export `snapshot`)
- Create: `test/snapshot.jl`

**Interfaces:**
- Consumes: the fields `stream`, `index`, `gaps`, `first_time` and `last_time` of `KalshiRecording` (Task 6).
- Produces: `snapshot(r::KalshiRecording, market::AbstractString, time::DateTime)::DataFrame` with the columns `side::String`, `price::Float64`, `size::Float64`, `yes_price::Float64`. The YES rows come first, from the highest price down, then the NO rows, from the highest price down.

**Rules:**
- Throw an `ArgumentError` in each of these cases:
  - an unknown market: the same message as `_window`
  - a time before `first_time` or after `last_time`: `"$(time) is outside the recording, which runs from $(first_time) to $(last_time)"`
  - a time inside one of the market's gaps (from `from` up to, but not including, `to`; or from `from` on when `to` is `missing`): `"$(time) falls in a gap of $(market) ($(cause)) from $(from) to $(to)"`
  - A trade gap does not count, because it does not blank any order book.
- Otherwise rebuild the book from the market's last snapshot at or before `time` (by position in the stream), and apply that market's later deltas whose `time` is at or before `time`. Because `time` is not in a gap, every earlier gap has ended with a snapshot that this rebuild starts from.

- [ ] **Step 1: Write the failing test** `test/snapshot.jl`, and include it from `test/runtests.jl`:

```julia
@testset "snapshot" begin
    r = @test_logs (:warn,) match_mode = :any load(KalshiRecording, recording_fixture())
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    s = snapshot(r, "KXA-1", t(22, 5))
    @test s.side == ["yes", "yes", "no"]
    @test s.price == [0.42, 0.40, 0.50]
    @test s.size == [5.5, 10.3, 3.0]
    @test s.yes_price == [0.42, 0.40, 0.50]

    # the end of a gap is outside it; one millisecond earlier is inside -
    fresh = snapshot(r, "KXA-1", t(22, 30, 2))
    @test fresh.side == ["yes", "no"]
    @test fresh.yes_price == [0.41, 0.44]
    @test_throws "falls in a gap of KXA-1 (disconnected)" snapshot(r, "KXA-1", t(22, 30, 1, 999))

    # an empty book is not a gap -
    @test nrow(snapshot(r, "KXB-2", t(23, 50))) == 0

    @test_throws "outside the recording" snapshot(r, "KXA-1", t(21, 0))
    @test_throws "markets(x) lists the markets" snapshot(r, "KXA-9", t(22, 5))
    @test_throws "(inconsistent)" snapshot(r, "KXA-1", t(0, 1, 30; day = 14))
end
```

- [ ] **Step 2: Run the suite to see it fail.** Expected: `UndefVarError: snapshot`.
- [ ] **Step 3: Implement `snapshot`** by the rules in this task, and export it.
- [ ] **Step 4: Run the suite.** Expected: `snapshot` passes.
- [ ] **Step 5: Commit** with the message `Rebuild one market's full order book at one moment`.

---

### Task 9: `candles(r; market, minutes, from, to)` for a recording

**Files:**
- Create: `src/Candles.jl`, `test/candles.jl`
- Modify: `src/KalshiTools.jl` (export `candles`)

**Interfaces:**
- Consumes: the fields `tops`, `trades`, `first_time` and `last_time` of `KalshiRecording` (Task 6), and `_window` (Task 6).
- Produces: `candles(r::KalshiRecording; market = nothing, minutes::Int = 1, from = nothing, to = nothing)::DataFrame` with the columns `time, market, open, high, low, close, volume, bid_open, bid_high, bid_low, bid_close, ask_open, ask_high, ask_low, ask_close, interest`. The column `time` is a `DateTime`, `market` a `String`, and `volume` a `Float64`; every other column is `Union{Missing,Float64}`. Task 10 returns the same columns for a download.

**Rules:**
- A period of `minutes` minutes ends at a whole multiple of `minutes × 60000` milliseconds since 1970, and covers the time after the previous period's end up to and including its own end. A time `x` falls in the period that ends at `cld(ms(x), P) × P`, where `P` is the period length in milliseconds.
- Each market gets one row for every period from the one holding `first_time` to the one holding `last_time`. The keywords `from` and `to` then keep the rows whose `time` (the period's end) lies from `from` to `to`, both included.
- The columns `open`, `high`, `low` and `close` are the first, highest, lowest and last `yes_price` of the market's trades in the period, in reading order; they are `missing` when the period has no trade. The column `volume` is the sum of `count`, and `0.0` with no trade.
- The bid columns come from the market's `tops` rows:
  - The column `bid_open` holds the value in force at the period's start (the last row at or before the start).
  - The columns `bid_high` and `bid_low` hold the highest and lowest values among `bid_open` and the rows inside the period, with `missing` values skipped; they are `missing` when every value is `missing`.
  - The column `bid_close` holds the value in force at the period's end.
- The ask columns follow the same rules.
- The column `interest` is always `missing`.
- A value of `minutes` below 1 throws `ArgumentError("minutes must be a whole number of at least 1")`.

- [ ] **Step 1: Write the failing test** `test/candles.jl`, and include it from `test/runtests.jl`:

```julia
@testset "candles from a recording" begin
    r = @test_logs (:warn,) match_mode = :any load(KalshiRecording, recording_fixture())
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    c = candles(r; market = "KXA-1", from = t(22, 1), to = t(22, 5))
    @test c.time == [t(22, 1), t(22, 2), t(22, 3), t(22, 4), t(22, 5)]
    @test isequal(c.bid_open, [missing, 0.43, 0.42, 0.42, 0.42])
    @test isequal(c.bid_high, [0.43, 0.43, 0.42, 0.42, 0.42])
    @test isequal(c.bid_low, [0.42, 0.42, 0.42, 0.42, 0.42])
    @test isequal(c.bid_close, [0.43, 0.42, 0.42, 0.42, 0.42])
    @test isequal(c.ask_open, [missing, 0.45, 0.45, 0.50, 0.50])
    @test isequal(c.ask_high, [0.45, 0.45, 0.50, 0.50, 0.50])
    @test isequal(c.ask_low, [0.45, 0.45, 0.45, 0.50, 0.50])
    @test isequal(c.ask_close, [0.45, 0.45, 0.50, 0.50, 0.50])
    @test isequal(c.open, [missing, 0.43, missing, missing, missing])
    @test isequal(c.close, [missing, 0.43, missing, missing, missing])
    @test c.volume == [0.0, 2.25, 0.0, 0.0, 0.0]
    @test all(ismissing, c.interest)

    five = candles(r; market = "KXA-1", minutes = 5, from = t(22, 5), to = t(22, 5))
    @test nrow(five) == 1
    @test isequal((five.bid_open[1], five.bid_high[1], five.bid_low[1], five.bid_close[1]),
        (missing, 0.43, 0.42, 0.42))
    @test five.ask_close[1] == 0.50
    @test five.volume[1] == 2.25

    # every minute from 22:01 to 00:02 is a row, with or without data -
    @test nrow(candles(r; market = "KXA-1")) == 122
    @test_throws "minutes must be" candles(r; minutes = 0)
end
```

- [ ] **Step 2: Run the suite to see it fail.** Expected: `UndefVarError: candles`.
- [ ] **Step 3: Implement `candles` for `KalshiRecording`** in `src/Candles.jl`, include the file, and export `candles`.
- [ ] **Step 4: Run the suite.** Expected: `candles from a recording` passes.
- [ ] **Step 5: Commit** with the message `Build candlesticks of any length from a recording`.

---

### Task 10: Download folders: `load(KalshiDownload, path)`, `markets`, `trades`, `candles`, `show`

**Files:**
- Create: `src/Download.jl`, `test/download.jl`, and the fixture files `test/fixtures/download/download.json`, `test/fixtures/download/candles/KXC-3.json`, `test/fixtures/download/candles/KXD-4.json`, `test/fixtures/download/trades/KXC-3.json`, `test/fixtures/download/trades/KXD-4.json`
- Modify: `src/Types.jl` (add `KalshiDownload`), `src/Files.jl` (add `_check_download`), `src/Candles.jl` (add the download method), `src/KalshiTools.jl` (export `KalshiDownload`)

**Interfaces:**
- Consumes: `_price`, `_size`, `_isotime` (Task 2); `_window` (Task 6); the candle columns (Task 9).
- Produces:
  - The exported type, with fields in this order:

    ```julia
    struct KalshiDownload
        path::String
        info::Dict{String,Any}      # download.json
        markets::Vector{String}     # sorted tickers of download.json
        trades::DataFrame           # the trades columns, sorted by time
        candles::DataFrame          # the candles columns, skipped periods filled in
    end
    ```

  - `_check_download(path::AbstractString)::Nothing`: throws `ArgumentError` with these messages:
    - when `path` is not a folder: `"no folder at $(path)"`
    - when `path` holds `data/` and `events.jsonl`: `"this folder holds a Kalshi recording; use load(KalshiRecording, path)"`
    - when `download.json` is missing: `"no download.json in $(path); a folder without download.json is an unfinished download"`
    - when neither `candles/` nor `trades/` holds a `.json` file: `"no candles/ or trades/ files in $(path)"`
  - `load(::Type{KalshiDownload}, path::AbstractString)::KalshiDownload`, `markets(d::KalshiDownload)`, `trades(d::KalshiDownload; market, from, to)`, `candles(d::KalshiDownload; market, minutes = nothing, from, to)`, and `Base.show(io::IO, ::MIME"text/plain", d::KalshiDownload)`.

**Rules:**
- **Trades.** Each trade's `time` comes from `created_time` through `_isotime`, and its `market` is the ticker in the file name. The table is sorted by `time`, keeping file order for equal times.
- **Candlesticks:**
  - The column `time` comes from `end_period_ts`.
  - `open`, `high`, `low` and `close` come from `price.open_dollars`, `price.high_dollars`, `price.low_dollars` and `price.close_dollars`; each is `missing` when absent.
  - The bid and ask columns come from `yes_bid.*_dollars` and `yes_ask.*_dollars`.
  - The column `volume` comes from `volume_fp`, and the column `interest` from `open_interest_fp`.
  - Between a market's first and last candlestick, every skipped period is filled in: its four bid columns equal the previous row's `bid_close`, its four ask columns equal the previous row's `ask_close`, `volume` is `0.0`, `open` to `close` are `missing`, and `interest` equals the previous row's.
- **The keyword `minutes`.** When it is given and differs from `period_interval`, throw `ArgumentError("this download holds $(n)-minute candlesticks; use minutes = $(n), or leave minutes out")`.
- **`show`** prints exactly these lines:

  ```
  KalshiDownload of <path>
    markets: 2
    from 2026-12-13T22:00:00 to 2026-12-13T22:05:00 (UTC), 1-minute candlesticks
    trades: 2, candlesticks: 3
    downloaded from https://demo-api.kalshi.co at 2026-12-17T20:00:00
  ```

  The candlestick count is the number of candlesticks in the files, before skipped periods are filled in.

- [ ] **Step 1: Write the fixture.** These files hold one market, KXC-3, with 1-minute candlesticks at 22:01, 22:02 and 22:05 (22:03 and 22:04 skipped) and two trades listed newest first, as Kalshi lists them. A second market, KXD-4, has no data.

`download.json`:

```
{"tickers":["KXC-3","KXD-4"],"start_ts":1797199200,"end_ts":1797199500,"period_interval":1,"host":"https://demo-api.kalshi.co","fetched_at":"2026-12-17T20:00:00"}
```

`candles/KXC-3.json`:

```
{"ticker":"KXC-3","candlesticks":[
{"end_period_ts":1797199260,"yes_bid":{"open_dollars":"0.3000","high_dollars":"0.3100","low_dollars":"0.3000","close_dollars":"0.3100"},"yes_ask":{"open_dollars":"0.3500","high_dollars":"0.3500","low_dollars":"0.3400","close_dollars":"0.3400"},"price":{"open_dollars":"0.3300","high_dollars":"0.3300","low_dollars":"0.3300","close_dollars":"0.3300","mean_dollars":"0.3300","previous_dollars":"0.3200"},"volume_fp":"4.00","open_interest_fp":"10.00"},
{"end_period_ts":1797199320,"yes_bid":{"open_dollars":"0.3100","high_dollars":"0.3100","low_dollars":"0.3100","close_dollars":"0.3100"},"yes_ask":{"open_dollars":"0.3400","high_dollars":"0.3400","low_dollars":"0.3400","close_dollars":"0.3400"},"price":{"previous_dollars":"0.3300"},"volume_fp":"0.00","open_interest_fp":"10.00"},
{"end_period_ts":1797199500,"yes_bid":{"open_dollars":"0.3100","high_dollars":"0.3200","low_dollars":"0.3100","close_dollars":"0.3200"},"yes_ask":{"open_dollars":"0.3400","high_dollars":"0.3400","low_dollars":"0.3400","close_dollars":"0.3400"},"price":{"open_dollars":"0.3400","high_dollars":"0.3400","low_dollars":"0.3400","close_dollars":"0.3400","mean_dollars":"0.3400","previous_dollars":"0.3300"},"volume_fp":"1.50","open_interest_fp":"11.50"}]}
```

`trades/KXC-3.json`:

```
{"cursor":"","trades":[
{"trade_id":"t2","ticker":"KXC-3","yes_price_dollars":"0.3400","no_price_dollars":"0.6600","count_fp":"1.50","taker_side":"yes","created_time":"2026-12-13T22:04:30.250000Z"},
{"trade_id":"t1","ticker":"KXC-3","yes_price_dollars":"0.3300","no_price_dollars":"0.6700","count_fp":"4.00","taker_side":"no","created_time":"2026-12-13T22:00:40.123456Z"}]}
```

The file `candles/KXD-4.json` holds `{"ticker":"KXD-4","candlesticks":[]}`, and the file `trades/KXD-4.json` holds `{"cursor":"","trades":[]}`.

- [ ] **Step 2: Write the failing test** `test/download.jl`, and include it from `test/runtests.jl`:

```julia
@testset "download folders" begin
    path = joinpath(FIXTURES, "download")
    d = load(KalshiDownload, path)
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    @test markets(d) == ["KXC-3", "KXD-4"]
    @test trades(d).id == ["t1", "t2"]
    @test trades(d).time[1] == t(22, 0, 40, 123)
    @test trades(d).count == [4.0, 1.5]
    @test trades(d).taker == ["no", "yes"]

    c = candles(d; market = "KXC-3")
    @test c.time == [t(22, 1), t(22, 2), t(22, 3), t(22, 4), t(22, 5)]
    @test c.bid_close == [0.31, 0.31, 0.31, 0.31, 0.32]
    @test c.bid_open == [0.30, 0.31, 0.31, 0.31, 0.31]
    @test c.ask_close == [0.34, 0.34, 0.34, 0.34, 0.34]
    @test c.volume == [4.0, 0.0, 0.0, 0.0, 1.5]
    @test c.interest == [10.0, 10.0, 10.0, 10.0, 11.5]
    @test isequal(c.open, [0.33, missing, missing, missing, 0.34])

    # a market with no data gives empty tables with the usual columns -
    @test nrow(candles(d; market = "KXD-4")) == 0
    @test nrow(trades(d; market = "KXD-4")) == 0

    # both types give the same columns -
    r = @test_logs (:warn,) match_mode = :any load(KalshiRecording, recording_fixture())
    @test names(candles(d)) == names(candles(r))
    @test names(trades(d)) == names(trades(r))

    @test_throws "1-minute candlesticks" candles(d; minutes = 5)
    @test_throws "markets(x) lists the markets" trades(d; market = "KXC-9")

    text = sprint(show, MIME"text/plain"(), d)
    @test occursin("markets: 2", text)
    @test occursin("trades: 2, candlesticks: 3", text)
    @test occursin("1-minute candlesticks", text)

    unfinished = joinpath(mktempdir(), "unfinished")
    cp(path, unfinished)
    rm(joinpath(unfinished, "download.json"))
    @test_throws "unfinished download" load(KalshiDownload, unfinished)
    @test_throws "use load(KalshiRecording, path)" load(KalshiDownload, recording_fixture())
end
```

- [ ] **Step 3: Run the suite to see it fail.** Expected: `UndefVarError: KalshiDownload`.
- [ ] **Step 4: Implement** the type, `_check_download`, the `load` method, `markets`, `trades`, `candles` for downloads, and `show`. Add `include("Download.jl")` and export `KalshiDownload`.
- [ ] **Step 5: Run the suite.** Expected: `download folders` passes, and every earlier test set still passes.
- [ ] **Step 6: Commit** with the message `Load Kalshi download folders and read their trades and candlesticks`.

---

### Task 11: `download(KalshiDownload, path; client, markets, from, to, minutes)`

**Files:**
- Create: `src/Fetch.jl`, `test/fetch.jl`, `test/network.jl`

**Interfaces:**
- Consumes: `load(KalshiDownload, path)` (Task 10); `_isotime` (Task 2); from KalshiSDK (all exported): `api`, `build`, `KalshiClient`, `KalshiError`, `MyKalshiGetHistoricalCutoffEndpointModel`, `MyKalshiGetMarketEndpointModel`, `MyKalshiGetEventEndpointModel`, `MyKalshiGetMarketCandlesticksEndpointModel`, `MyKalshiGetMarketCandlesticksHistoricalEndpointModel`, `MyKalshiGetTradesEndpointModel`, `MyKalshiGetTradesHistoricalEndpointModel`, and, in the network test, `MyKalshiGetHistoricalMarketsEndpointModel`. Call them as `KalshiSDK.api(...)` and so on, because the module imports KalshiSDK without `using`.
- Produces:
  - `download(::Type{KalshiDownload}, path::AbstractString; client::KalshiSDK.KalshiClient, markets::Vector{String}, from::DateTime, to::DateTime, minutes::Int = 1)::KalshiDownload`.
  - Internal helpers:
    - `_raw(model_type, body::String) = JSON.parse(body)`: the handler for `api`, which keeps every field of Kalshi's answer.
    - `_chunks(start_ts::Int, end_ts::Int, minutes::Int)::Vector{Tuple{Int,Int}}`: the window cut into pieces of at most `4000 × minutes × 60` seconds. Each piece starts where the previous one ended.
    - `_regular(candle::Dict)::Dict`: converts one historical candlestick to the shape of the regular endpoint.

**What Kalshi answers.** These shapes were read from production on 2026-12-17:
- The endpoint `GetHistoricalCutoff` returns `{"market_settled_ts": "2026-10-18T00:00:00Z", "trades_created_ts": "2026-10-18T00:00:00Z", "orders_updated_ts": ..., "market_positions_last_updated_ts": ...}`. These are ISO times, not one timestamp.
- The endpoint `GetMarket` returns `{"market": {...}}`, with `event_ticker`, `close_time`, and, once settled, `settlement_ts`. It still answers for archived markets.
- The endpoint `GetEvent` returns `{"event": {"series_ticker": ...}, "markets": [...]}`.
- Historical trades have the same fields as regular trades.
- Historical candlesticks use other field names: `volume` instead of `volume_fp`, `open_interest` instead of `open_interest_fp`, and `open`, `high`, `low`, `close` (and, under `price`, `mean` and `previous`) without the `_dollars` suffix, with `null` for absent values. For example:

  ```
  {"open_interest":"8.00","price":{"mean":null,"high":null,"open":null,"previous":"0.0100","low":null,"close":null},"volume":"0.00","end_period_ts":1792281120,"yes_ask":{"high":"0.0100","open":"0.0100","low":"0.0100","close":"0.0100"},"yes_bid":{"high":"0.0000","open":"0.0000","low":"0.0000","close":"0.0000"}}
  ```

**Steps of `download(...)`.** The spec's section "The package interface" lists these steps; this task adds what Kalshi's answers require.
1. Check the arguments before sending any request:
   - `minutes` not 1, 60 or 1440: `"minutes must be 1, 60, or 1440, the lengths Kalshi offers"`
   - `from` not before `to`: `"from must be before to"`
   - an empty `markets`: `"markets is empty"`
   - a folder that holds any entry: `"$(path) already holds files; a download never overwrites, so pick a new folder"`

   Each is an `ArgumentError`. Then create `path/candles` and `path/trades`.
2. Read the cutoff once.
3. For each market:
   - Read the market.
   - It is archived when it has a `settlement_ts` before `market_settled_ts`. For an archived market, read its candlesticks from the historical endpoint and convert each one with `_regular`. Otherwise read the series ticker from the market's event, and use the regular endpoint.
   - Request each piece of `_chunks(...)`, keep one candlestick per `end_period_ts`, and sort by it.
   - For trades, ask the historical endpoint for the part of the window before `trades_created_ts`, and the regular endpoint for the rest, with `limit = 1000`.
   - Keep one trade per `trade_id`.
   - Write `candles/<ticker>.json` as `{"ticker": ..., "candlesticks": [...]}` and `trades/<ticker>.json` as `{"trades": [...], "cursor": ""}`.
4. Write `download.json` last, with `tickers`, `start_ts` and `end_ts` (unix seconds), `period_interval`, `host` (the client's `base_url`), and `fetched_at` (`string(now(UTC))`).
5. Return `load(KalshiDownload, path)`.

- [ ] **Step 1: Write the failing offline test** `test/fetch.jl`, and include it from `test/runtests.jl`. The client is built the way KalshiSDK's own tests build one, with an empty key file and no network:

```julia
@testset "download, offline" begin
    @test KalshiTools._chunks(0, 100, 1) == [(0, 100)]
    @test KalshiTools._chunks(0, 1_000_000, 1) ==
        [(0, 240000), (240000, 480000), (480000, 720000), (720000, 960000), (960000, 1000000)]
    @test KalshiTools._chunks(0, 1_000_000, 60) == [(0, 1_000_000)]

    old = JSON.parse("""{"open_interest":"8.00","price":{"mean":null,"high":null,"open":null,"previous":"0.0100","low":null,"close":null},"volume":"0.00","end_period_ts":1792281120,"yes_ask":{"high":"0.0100","open":"0.0100","low":"0.0100","close":"0.0100"},"yes_bid":{"high":"0.0000","open":"0.0000","low":"0.0000","close":"0.0000"}}""")
    new = KalshiTools._regular(old)
    @test new["open_interest_fp"] == "8.00"
    @test new["volume_fp"] == "0.00"
    @test new["end_period_ts"] == 1792281120
    @test new["price"] == Dict("previous_dollars" => "0.0100")
    @test new["yes_ask"]["close_dollars"] == "0.0100"
    @test new["yes_bid"]["open_dollars"] == "0.0000"

    key = tempname() * ".pem"
    write(key, "not a key")
    client = KalshiSDK.KalshiClient(KalshiSDK.KALSHI_DEMO_BASE_URL, KalshiSDK.KALSHI_DEMO_STREAM_URL,
        "test-key-id", key, :ed25519)
    from = DateTime(2026, 12, 14, 20, 30)
    to = DateTime(2026, 12, 14, 21, 30)
    full = mktempdir()
    write(joinpath(full, "note.txt"), "keep me")
    @test_throws "a download never overwrites" download(KalshiDownload, full; client = client,
        markets = ["KXORCLEPS-27Q2-148"], from = from, to = to)
    @test read(joinpath(full, "note.txt"), String) == "keep me"
    @test_throws "1, 60, or 1440" download(KalshiDownload, mktempdir(); client = client,
        markets = ["KXORCLEPS-27Q2-148"], from = from, to = to, minutes = 5)
    @test_throws "from must be before to" download(KalshiDownload, mktempdir(); client = client,
        markets = ["KXORCLEPS-27Q2-148"], from = to, to = from)
end
```

- [ ] **Step 2: Write the network test** `test/network.jl`. It runs only when `get(ENV, "KALSHITOOLS_NETWORK", "") == "1"`, and it loads the client with `KalshiSDK.load_client(ENV["KALSHITOOLS_CONFIG"])`. It does two downloads, each into a new folder from `mktempdir()`:
   1. **A recent market.** Download `KXORCLEPS-27Q2-148` from 2026-12-14T20:30 to 2026-12-14T21:30, with `minutes = 1`. Check that:
      - the file `download.json` lists exactly that ticker, with `period_interval == 1`
      - every candlestick's `end_period_ts` lies within the window, and every candlestick has `volume_fp`
      - `markets(d) == ["KXORCLEPS-27Q2-148"]`
      - a second `download(...)` into the same folder throws `"a download never overwrites"`
   2. **An archived market.** Find one by asking `GetHistoricalMarkets` with `limit = 1`, `mve_filter = "exclude"`, and `max_pages = 1`. Download the 30 minutes before its `close_time`, and check that every candlestick in the file has `volume_fp` and `open_interest_fp`.

   Include `network.jl` from `test/runtests.jl`; when the variable is not set, it prints one line saying the network test was skipped.
- [ ] **Step 3: Run the suite to see it fail.** Expected: `UndefVarError: _chunks`.
- [ ] **Step 4: Implement `download`, `_raw`, `_chunks` and `_regular`** in `src/Fetch.jl`, and include the file. The module's `import Base: download` makes the method part of Julia's `download` function.
- [ ] **Step 5: Run the offline suite.** Expected: `download, offline` passes, and the network test prints that it was skipped.
- [ ] **Step 6: Run the network test.**

  ```
  KALSHITOOLS_NETWORK=1 KALSHITOOLS_CONFIG=/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/conf/Configuration.toml julia +release --project=. --startup-file=no -e 'using Pkg; Pkg.test()'
  ```

  Expected: every test passes. If the answers' shapes differ from the shapes in this task, report the difference before changing code.
- [ ] **Step 7: Commit** with the message `Download trades and candlesticks from Kalshi into a download folder`.

---

### Task 12: The README

**Files:**
- Create: `README.md`

- [ ] **Step 1: Write `README.md`** in the user's voice, with these sections:
  - what the package does, and what it does not do (taken from the spec's goals and non-goals)
  - installing: KalshiSDK comes from its private repository through `[sources]`, with the `JULIA_PKG_USE_CLI_GIT=true` fallback
  - the two kinds of folder
  - a table of the exported methods, each named as `name(...)`, with one line on what each returns
  - how gaps work, with the causes
  - the units: dollars, contracts, and times in UTC
  - an example that loads the Oracle recording and calls `book(...)` and `candles(...)`
  - an example of `download(...)`
  - how to run the tests, with `KALSHITOOLS_NETWORK` and `KALSHITOOLS_CONFIG`

  Name every file and quantity explicitly, and define each term at first use.
- [ ] **Step 2: Check the text.** Read every paragraph. Then scan for sentences that start with a backtick: `grep -nE '(^|[.!?] )\x60' README.md src/*.jl` must print nothing that is a sentence start. Bullet labels under `### Returns` are allowed.
- [ ] **Step 3: Check the example code.** Run each example in the README against the fixtures or the real Oracle recording.
- [ ] **Step 4: Commit** with the message `Document KalshiTools in the README`.

---

### Task 13: Acceptance checks 3 and 4, which download from Kalshi

**Files:**
- Create: `/Users/jdv27/Desktop/julia_work/kalshi-notebooks/checks/check_downloads.jl`

**Interfaces:**
- Consumes: `download`, `load`, `markets`, `trades`, `candles` (Tasks 6 to 11), and `KalshiSDK.load_client`.

**What the script does.** It runs checks 3 and 4 with the client from `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/conf/Configuration.toml`, prints every result, and ends with `CHECK 3 PASSED` or `CHECK 3 FAILED: <what>`, and the same for check 4. It refuses to start when either target folder already exists, so it never overwrites.

1. **Check 3, the Oracle KPI download.**
   - Take the 18 tickers from the file names in `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/recordings/oracle-kpi-2026-12-14/candles/`.
   - Download them into `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/recordings/oracle-kpi-2026-12-14-v2/`, with `from = DateTime(2026, 12, 13, 22, 5)`, `to = DateTime(2026, 12, 15, 1, 27)` and `minutes = 1`.
   - For each market, compare the new files with the old ones: the same set of `end_period_ts` with equal candlesticks, and the same set of `trade_id`.
   - Then expect `load(KalshiDownload, ...)` to give 18 markets and 169 trades, with `round(sum(trades(d).count); digits = 2) == 30149.08`.
   - Never change or delete `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/recordings/oracle-kpi-2026-12-14/`.
2. **Check 4, the candlesticks built from the recording against Kalshi's.**
   - Download the 14 markets of `markets(load(KalshiRecording, "/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/recordings"))` into `/Users/jdv27/Desktop/julia_work/kalshi-api-sdk/recordings/oracle-mention-2026-12-14/`, with the same window and `minutes = 1`.
   - For each market and each minute in both tables, compare `bid_close`, `ask_close` and `volume`.
   - Print the number of minutes that match, and sort the mismatches into kinds. Count at least these two kinds, and list every other kind with three example rows:
     - Kalshi's candlesticks show a side with no orders as a bid of 0.0000 and an ask of 1.0000, as the archived candlesticks read on 2026-12-17 do, where the recording gives `missing`.
     - The values agree with the neighboring minute.
   - Compare trades by `trade_id`: the number found in both, in the recording only, and at Kalshi only.
   - This check passes when it runs to the end; its numbers go to the user with an explanation of each mismatch kind, and no package code changes until the user has seen them.

- [ ] **Step 1: Write the script.**
- [ ] **Step 2: Run it.** `julia +release --project=/Users/jdv27/Desktop/julia_work/kalshi-tools-package --startup-file=no /Users/jdv27/Desktop/julia_work/kalshi-notebooks/checks/check_downloads.jl`
- [ ] **Step 3: Report** the results to the user, with every mismatch kind explained, and ask which KPI folder to keep.

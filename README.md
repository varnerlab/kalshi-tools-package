# KalshiTools

KalshiTools reads KalshiSDK recordings and downloads market data from Kalshi.
Use a recording to reconstruct the orders resting at each price, follow the best
quotes, and check when the recorder lost data. Use a download to examine trades
and candlesticks, the price and volume summaries for successive time periods.

The package reads each folder into memory. KalshiSDK handles recording.
KalshiTools makes only read requests to the exchange. Order placement, simulated
fills and plotting are outside the package.

KalshiTools is an unofficial package. Kalshi did not write it, and does not endorse or
support it. The documentation is published at
[varnerlab.org/kalshi-tools-package](https://varnerlab.org/kalshi-tools-package/dev/).

## Install

Use Julia 1.11 or later and put `gzip` on your search path. KalshiTools depends on
[KalshiSDK](https://github.com/varnerlab/kalshi-sdk), which is not in Julia's General
registry, so add KalshiSDK first and then KalshiTools.

```julia
# Add both packages from their GitHub repositories -
using Pkg  # Julia package manager
Pkg.add(url="https://github.com/varnerlab/kalshi-sdk.git")
Pkg.add(url="https://github.com/varnerlab/kalshi-tools-package.git")
```

To work on KalshiTools itself, clone its repository and install the dependencies
listed in [Project.toml](Project.toml) from the repository folder.

```sh
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

## Read a recording

A recorder folder contains `events.jsonl` and hourly files under `data/`.
Each complete line holds one JSON object. The loader reads plain and gzip-compressed
files in hour and part order. Within each file the loader preserves arrival
order. The summary compares message counts with `heartbeat.json` when available.
A warning names the file and line of each skipped record.

A market ticker identifies a market with two outcomes, YES and NO. The order book lists outstanding
bids to buy YES and NO contracts. A NO bid of 55 cents offers the other trader
a YES contract for 45 cents. The highest NO bid therefore sets the lowest
YES selling price, called the ask.

The example reads a recording of the markets on Oracle's December 2026 earnings call
from `../kalshi-api-sdk/recordings`, the folder where the KalshiSDK recorder writes by
default. Replace the path and the ticker with those of your own recording.

```julia
# Load the recording and select the Oracle market for a mention of AMD -
using KalshiTools  # market data methods
using Dates        # UTC time windows
r = load(KalshiRecording, "../kalshi-api-sdk/recordings")
ticker = "KXEARNINGSMENTIONORCL-26DEC10-AMD"
start = DateTime(2026, 12, 14, 21, 30)
stop = start + Hour(1)

# Compare the full book at the start with the best quotes during the hour -
levels = snapshot(r, ticker, start)
quotes = book(r; market=ticker, from=start, to=stop)
interruptions = gaps(r; market=ticker)

# Select the twelve five-minute periods ending after the start of the hour -
bars = candles(r; market=ticker, minutes=5, from=start + Minute(5), to=stop)
```

## Methods and units

The two `load(...)` methods extend `FileIO.load(...)`. The method
`download(...)` extends `Base.download(...)`. Each table is a DataFrame.
Prices are in dollars, and sizes and volumes are in contracts. The replay adds
changes in integer hundredths of a contract at prices in ten-thousandths of
a dollar. The tables report dollar and contract values as `Float64`.

| Call | Result |
| --- | --- |
| `load(KalshiRecording, path)` | A recording with reconstructed quotes and gaps. |
| `load(KalshiDownload, path)` | A download with trades, candlesticks or both. |
| `markets(x)` | A sorted vector of tickers, including markets with no trades. |
| `trades(x)` | One row per execution with YES and NO prices, count, initiating side and trade ID. |
| `book(r)` | The best YES bid, ask and sizes each time any of those four values changes. |
| `snapshot(r, ticker, time)` | Each resting bid, highest first on each side, with its equivalent YES price. |
| `gaps(r)` | The market, start time, recovery time and cause of each interruption. |
| `candles(x)` | Trade, bid and ask prices at the open, high, low and close, plus volume and open interest. |
| `download(KalshiDownload, path; ...)` | A new download saved on disk and loaded into memory. |

The argument `r` denotes a recording and `x` accepts either source. For
`snapshot(...)`, pass the ticker as the second argument. For the other tables,
use the keyword `market` to select a ticker. The optional `from` and `to` bounds on
`trades(...)`, `book(...)` and `candles(...)` include both endpoints. A quote
window starting between changes includes the prevailing quote at `from` while
the recording lasts.

Supply UTC times as Julia `DateTime` values. Recordings use the exchange's
send time for messages and the recorder's clock for logged events. Downloads
use the trade creation time. Times retain millisecond precision.

Use `trades(r; quotes=true)` to compare each recorded execution with its
market's last observation in `book(r)` strictly before the trade's millisecond.
The result includes `quote_time`, `bid`, `ask` and the YES trade price's
`location` relative to those prices. The flag `tied` marks trades that share a
millisecond with a book observation in that market. The earlier quote can
differ from the one available at execution. Downloads lack the individual
quote updates needed for this comparison.

## Gaps and empty books

A snapshot replaces all resting orders in a market. A delta changes the
quantity at one price. During an order book gap, the replay discards deltas for the
affected market until a valid snapshot arrives. The summary counts the
discarded deltas. A gap includes its start and ends just before recovery.
A missing `to` means recovery was never observed.

| Cause | What happened |
| --- | --- |
| `start` | The recorder was waiting for the market's first snapshot. |
| `disconnected` | The connection to the exchange ended. |
| `sequence gap` | The order book message numbers broke sequence. |
| `write failed` | The recorder could not save a message. |
| `stopped` | One recording run ended before another began. |
| `inconsistent` | A size became negative, a snapshot contained an invalid level, or the best bid reached or exceeded the ask. |
| `trade gap` | Trade message numbers broke sequence. The gap applies to all markets and leaves the order books unchanged. |

The method `book(...)` reports `missing` for an empty side and for both sides
during an order book gap. Check `gaps(...)` to tell the cases apart. A call to
`snapshot(...)` returns zero rows for a known empty book and raises an error
during an order book gap or outside the recording. The market filter keeps
trade gaps, whose `market` value is `missing`.

## Download market data

A client from `KalshiSDK.load_client(...)` selects the demo or production exchange.
The example uses
the production configuration in the neighboring SDK directory and a fresh temporary directory.
Choose a new permanent directory to keep the files after Julia exits.

```julia
# Select a market and a one-hour window using the configured exchange -
using KalshiTools  # download and query methods
using Dates        # UTC timestamps
import KalshiSDK
client = KalshiSDK.load_client("../kalshi-api-sdk/conf/Configuration.toml")
folder = mktempdir()
d = download(KalshiDownload, folder; client, markets=["KXORCLEPS-27Q2-148"],
    from=DateTime(2026, 12, 14, 20, 30), to=DateTime(2026, 12, 14, 21, 30), minutes=1)

# Read the saved trades and one-minute candles without contacting Kalshi again -
saved = load(KalshiDownload, folder)
executions = trades(saved)
bars = candles(saved)
```

The downloader accepts a new or empty folder. Each ticker gets a file under
`trades/` and one under `candles/`. The SDK follows all trade pages. Kalshi's
[historical data cutoffs](https://docs.kalshi.com/getting_started/historical_data)
use market settlement time for candles and trade creation time for trades.
The downloader checks the saved data before writing `download.json`, which
records the tickers, UTC window, interval, host and fetch time. If a download
stops before that file appears, retry in a new folder.

## Compare candlesticks

Each candle is labeled by its ending time. A recorded candle covers the time
after the preceding boundary through its own end. For example, the one-minute
candle ending at 22:06 includes a trade at 22:06:00.000 and excludes one at
22:05:00.000. The time filter selects whole rows by end time. The first and
last periods of a recording may contain only part of the period.

For recordings, set `minutes` to any positive whole number. The default is one
minute. Periods align with midnight UTC on January 1, 1970. Opening quotes
carry forward the preceding close. A period without observed trades has
zero volume and missing trade prices. Check for gaps before interpreting
volume. The recording cannot tell how many contracts remain open, so open
interest is `missing`.

A download uses Kalshi's interval of 1, 60 or 1440 minutes. Leave `minutes`
out when reading the table or supply the saved interval. Between a market's
first and last candles, the loader fills skipped periods with the previous
closing quotes and open interest, zero volume and missing trade prices.
The download summary counts only candles in the files. When comparing sources,
check for a downloaded bid of zero or ask of one dollar where the recorded
side is empty.

## Run the tests

After installation, the default tests use local fixtures. The optional network
test reads one Oracle market and one archived market into temporary folders.
Set `KALSHITOOLS_CONFIG` to a production SDK configuration for the Oracle example.

```sh
julia --project=. --startup-file=no -e 'using Pkg; Pkg.test()'
KALSHITOOLS_NETWORK=1 KALSHITOOLS_CONFIG="$PWD/../kalshi-api-sdk/conf/Configuration.toml" \
    julia --project=. --startup-file=no -e 'using Pkg; Pkg.test()'
```

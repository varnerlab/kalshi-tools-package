"""
### Arguments
Supply a price or quote object from a downloaded candle.

### Returns
The four prices in dollars follow open, high, low and close order. Absent prices are missing.

### Throws
An `ArgumentError` identifies an invalid price.
"""
function _prices(fields)

    # A previous trade price does not count as an execution in this period -
    prices = _Value[]
    for key in ("open_dollars", "high_dollars", "low_dollars", "close_dollars")

        # The API may omit a value or send an explicit null -
        value = get(fields, key, nothing)
        if isnothing(value)
            push!(prices, missing)
        else
            push!(prices, _dollars(_price(value)))
        end
    end
    return Tuple(prices)
end

"""
### Arguments
Supply the result table, one ticker, its raw candles and the period in minutes.

### Returns
The method adds observed candles and fills skipped periods between observations.

### Throws
An `ArgumentError` identifies repeated times, irregular spacing or invalid prices.
"""
function _appendcandles!(table, ticker, rows, minutes)

    # Keep empty markets empty and sort sparse observations by period end -
    previous = nothing
    step = Minute(minutes)
    for i in sortperm([c["end_period_ts"] for c in rows])

        # Only interpolate between observations for the same market -
        row = rows[i]
        time = unix2datetime(row["end_period_ts"])
        if !isnothing(previous)

            # Reject duplicate or off-grid periods before filling skips -
            elapsed = Dates.value(time - previous)
            if elapsed <= 0 || elapsed % (minutes * 60_000) != 0
                throw(ArgumentError("invalid candle spacing for $ticker at $time"))
            end

            # Hold the last quotes and open interest through quiet periods -
            for skipped in (previous + step):step:(time - step)
                bid, ask = table.bid_close[end], table.ask_close[end]
                push!(table, (skipped, ticker, missing, missing, missing, missing, 0.0,
                    bid, bid, bid, bid, ask, ask, ask, ask, table.interest[end]))
            end
        end

        # Preserve the observed quotes even when no contracts traded -
        prices = _prices(get(row, "price", Dict()))
        bid = _prices(row["yes_bid"])
        ask = _prices(row["yes_ask"])
        volume = _contracts(_size(row["volume_fp"]))
        interest = _contracts(_size(row["open_interest_fp"]))
        push!(table, (time, ticker, prices..., volume, bid..., ask..., interest))
        previous = time
    end
    return nothing
end

"""
### Arguments
Supply a download directory and parsed metadata.

### Returns
The loaded download includes sorted trades, a filled candle table and the observed candle count.

### Throws
Missing files, mismatched tickers and incomplete trade pages raise an `ArgumentError`.
"""
function _read_download(path, info)

    # Validate the metadata before interpreting any market file -
    for key in ("tickers", "period_interval", "start_ts", "end_ts", "host", "fetched_at")
        if !haskey(info, key)
            throw(ArgumentError("download.json is missing $key"))
        end
    end
    tickers = sort!(_tickers(info["tickers"]))
    minutes = info["period_interval"]
    if !(minutes isa Int) || !(minutes in (1, 60, 1440)) || info["start_ts"] > info["end_ts"]
        throw(ArgumentError("invalid period or time window in download.json"))
    end

    # Read each market's available data and keep the raw candle count -
    tape = _tradetable()
    table = _candletable()
    observed = 0
    for ticker in tickers

        # A market can have either kind of file or both -
        quotes = joinpath(path, "candles", ticker * ".json")
        trades = joinpath(path, "trades", ticker * ".json")
        if !isfile(quotes) && !isfile(trades)
            throw(ArgumentError("no data file for $ticker in $path"))
        end

        # Reject a candle file belonging to another market -
        if isfile(quotes)
            data = JSON.parsefile(quotes)
            if data["ticker"] != ticker
                throw(ArgumentError("wrong ticker in $quotes"))
            end
            observed += length(data["candlesticks"])
            _appendcandles!(table, ticker, data["candlesticks"], minutes)
        end

        # A remaining cursor indicates that the file lacks at least one page -
        if isfile(trades)
            data = JSON.parsefile(trades)
            if !isempty(something(get(data, "cursor", nothing), ""))
                throw(ArgumentError("unfinished trade history in $trades"))
            end

            # Preserve page order until all markets have been read -
            for trade in data["trades"]

                # Assign the file's ticker only to matching executions -
                if get(trade, "ticker", ticker) != ticker
                    throw(ArgumentError("wrong ticker in $trades"))
                end
                push!(tape, _trade(_isotime(trade["created_time"]), ticker, trade))
            end
        end
    end

    # Preserve file order for millisecond ties -
    sort!(tape, :time, alg=Base.Sort.MergeSort)
    return KalshiDownload(path, info, tickers, tape, table, observed)
end

"""
    load(KalshiDownload, path)

### Arguments
Supply a directory containing `download.json` and market files in the
subdirectories `candles/`, `trades/` or both.

### Returns
The download holds every trade and the available candles in memory.

### Throws
An `ArgumentError` identifies the wrong folder or missing market files. A missing response field can raise a `KeyError`.
Invalid JSON raises a parsing error.
"""
function load(::Type{KalshiDownload}, path::AbstractString)

    # Use only the markets declared by the completion marker -
    _check_download(path)
    return _read_download(path, JSON.parsefile(joinpath(path, "download.json")))
end

"""
    candles(d::KalshiDownload; market=nothing, minutes=nothing, from=nothing, to=nothing)

### Arguments
Optionally select one market and inclusive UTC period ends. The download fixes
the period length, so `minutes` can be omitted.

### Returns
The table fills skipped periods between observed candles with the preceding
closing quotes and open interest, zero volume and missing trade prices.

### Throws
An `ArgumentError` identifies an unknown market, invalid window or different period.
"""
function candles(d::KalshiDownload; market=nothing, minutes=nothing, from=nothing, to=nothing)

    # Keep the downloaded interval and filter by period end -
    _window(d, market, from, to)
    n = d.info["period_interval"]
    if !isnothing(minutes) && minutes != n
        throw(ArgumentError("this download holds $n-minute candlesticks. Use minutes = $n or leave minutes out"))
    end
    return d.candles[_rows(d.candles, market, from, to), :]
end

"""
### Arguments
Supply a text stream, the plain text format and a download.

### Returns
The summary reports the requested UTC range and observed counts before filling skipped periods.

### Throws
Output errors propagate to the caller.
"""
function Base.show(io::IO, ::MIME"text/plain", d::KalshiDownload)

    # Report the requested time range, including markets that had no trades -
    info = d.info
    println(io, "KalshiDownload of ", d.path)
    println(io, "  markets: ", length(d.markets))
    println(io, "  from ", unix2datetime(info["start_ts"]), " to ", unix2datetime(info["end_ts"]),
        " (UTC), ", info["period_interval"], "-minute candlesticks")
    println(io, "  trades: ", nrow(d.trades), ", candlesticks: ", d.observed)
    print(io, "  downloaded from ", info["host"], " at ", info["fetched_at"])
end

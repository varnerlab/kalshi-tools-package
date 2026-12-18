"""
### Arguments
Supply the SDK endpoint type and one JSON response body.

### Returns
The parsed object retains all fields for the SDK to merge across pages.

### Throws
Invalid JSON raises a parsing error.
"""
_raw(model_type, body::String) = JSON.parse(body)

"""
### Arguments
Supply a KalshiSDK client and a read-only endpoint model.

### Returns
The SDK returns the response after following every page.

### Throws
SDK request and response errors propagate.
"""
_request(client::KalshiSDK.KalshiClient, model) = KalshiSDK.api(client, model; handler=_raw)

"""
### Arguments
Supply inclusive Unix second bounds and the candle length in minutes.

### Returns
The pairs cover the requested seconds once with at most 4,000 period ends per pair.

### Throws
A zero length raises an `ArgumentError` when constructing the range of request times.
"""
function _chunks(start_ts::Int, end_ts::Int, minutes::Int)

    # Subtract one second because both endpoints are included -
    span = 4000 * minutes * 60
    return [(start, min(start + span - 1, end_ts)) for start in start_ts:span:end_ts]
end

"""
### Arguments
Supply one historical candlestick.

### Returns
The result uses the regular endpoint's dollar price and fixed-point quantity fields.

### Throws
Missing required fields raise a `KeyError`.
"""
function _regular(candle)

    # Some responses already use the regular endpoint's field names -
    if haskey(candle, "volume_fp")
        return candle
    end
    result = Dict{String,Any}("end_period_ts"=>candle["end_period_ts"],
        "volume_fp"=>candle["volume"], "open_interest_fp"=>candle["open_interest"])

    # Omit null prices, including the open and close of periods without trades -
    for side in ("price", "yes_bid", "yes_ask")
        fields = Dict{String,Any}()

        # Convert each price component, including the mean and previous price -
        for (name, value) in candle[side]

            # Historical prices are dollar strings without a unit suffix -
            if !isnothing(value)
                fields[name * "_dollars"] = value
            end
        end
        result[side] = fields
    end
    return result
end

"""
### Arguments
Supply a client, a ticker and the market settlement cutoff in UTC.

### Returns
The series ticker selects regular candles. A result of `nothing` selects the archive.

### Throws
Missing markets and failed requests propagate the SDK error.
"""
function _series(client, ticker, cutoff)

    # Archived markets can disappear from the regular lookup -
    params = (; ticker)
    local market
    try
        regular = KalshiSDK.build(KalshiSDK.MyKalshiGetMarketEndpointModel, params)
        market = _request(client, regular)["market"]
        settled = get(market, "settlement_ts", nothing)
        if !isnothing(settled) && _isotime(settled) < cutoff
            return nothing
        end
    catch err

        # Confirm an archived ticker before treating a 404 as a historical market -
        if !(err isa KalshiSDK.KalshiError && err.status == 404)
            rethrow()
        end
        archive = KalshiSDK.build(KalshiSDK.MyKalshiGetHistoricalMarketEndpointModel, params)
        _request(client, archive)["market"]
        return nothing
    end

    # The regular endpoint identifies the series through the market's event -
    event = KalshiSDK.build(KalshiSDK.MyKalshiGetEventEndpointModel, (event_ticker=market["event_ticker"],))
    return _request(client, event)["event"]["series_ticker"]
end

"""
### Arguments
Supply a client, ticker, optional series, Unix second bounds and period length in minutes.

### Returns
The response contains one candle per observed period end in chronological order.

### Throws
Inconsistent data and SDK request failures propagate.
"""
function _fetchcandles(client, ticker, series, start, stop, minutes)

    # A market's settlement time selects one candle endpoint for its entire history -
    unique = Dict{Int,Any}()
    for (lo, hi) in _chunks(start, stop, minutes)

        # Build a per-market request to avoid truncation across event markets -
        params = (; ticker, start_ts=lo, end_ts=hi, period_interval=minutes)
        if isnothing(series)
            model = KalshiSDK.build(KalshiSDK.MyKalshiGetMarketCandlesticksHistoricalEndpointModel, params)
        else
            model = KalshiSDK.build(KalshiSDK.MyKalshiGetMarketCandlesticksEndpointModel,
                (; params..., series_ticker=series))
        end

        # Preserve all real period ends and remove repeated responses -
        response = _request(client, model)
        if get(response, "ticker", ticker) != ticker
            throw(ArgumentError("unexpected candle ticker for $ticker"))
        end

        # Use period ends as unique keys across all requests -
        for candle in response["candlesticks"]

            # Keep only period ends inside the requested window -
            time = candle["end_period_ts"]
            if start <= time <= stop
                unique[time] = _regular(candle)
            end
        end
    end

    # Return candles in ascending order of period end -
    rows = [unique[time] for time in sort!(collect(keys(unique)))]
    return Dict("ticker"=>ticker, "candlesticks"=>rows)
end

"""
### Arguments
Supply a client, ticker, inclusive UTC bounds and the trade creation cutoff.

### Returns
All pages from both applicable endpoints contribute one row per unique trade ID.

### Throws
Incomplete pagination and SDK errors interrupt the download.
"""
function _fetchtrades(client, ticker, from, to, cutoff)

    # Query each tier that intersects the window, including the cutoff second -
    ranges = Tuple{DataType,DateTime,DateTime}[]
    if from < cutoff
        push!(ranges, (KalshiSDK.MyKalshiGetTradesHistoricalEndpointModel, from, min(to, cutoff)))
    end

    # The regular endpoint owns the cutoff instant -
    if to >= cutoff
        push!(ranges, (KalshiSDK.MyKalshiGetTradesEndpointModel, max(from, cutoff), to))
    end

    # Round the API bounds outward and filter the result at millisecond precision -
    seen = Set{String}()
    rows = Any[]
    for (endpoint, lo, hi) in ranges
        params = (; ticker, min_ts=floor(Int, datetime2unix(lo)), max_ts=ceil(Int, datetime2unix(hi)), limit=1000)
        page = _request(client, KalshiSDK.build(endpoint, params))
        if !isempty(something(get(page, "cursor", nothing), ""))
            throw(ArgumentError("unfinished trade history for $ticker"))
        end

        # Inspect every page merged by the SDK -
        for trade in page["trades"]

            # The same trade can occur on both sides of a cutoff request -
            id = trade["trade_id"]
            if !(id in seen) && from <= _isotime(trade["created_time"]) <= to
                push!(seen, id)
                push!(rows, trade)
            end
        end
    end
    return Dict("trades"=>rows, "cursor"=>"")
end

"""
### Arguments
Supply the destination path and a JSON-compatible response.

### Returns
A complete file appears under its final name after the write closes.

### Throws
An existing file or failed write raises a filesystem error.
"""
function _publishfile(path, data)

    # Keep a partial write away from the final name, especially download.json -
    temp, io = mktemp(dirname(path))
    try
        JSON.print(io, data)
    finally
        close(io)
    end
    mv(temp, path; force=false)
end

"""
### Arguments
Supply the destination, SDK client, market list, UTC bounds and period length.

### Returns
The validated download is returned after publishing the completion marker.

### Throws
Invalid parameters, a nonempty folder or a failed request stop publication.
"""
function _download(path, client, markets, from, to, minutes)

    # Reject invalid requests before creating a folder or contacting Kalshi -
    if !(minutes isa Int) || !(minutes in (1, 60, 1440))
        throw(ArgumentError("minutes must be 1, 60, or 1440, the lengths Kalshi offers"))
    elseif from >= to
        throw(ArgumentError("from must be before to"))
    elseif from < _EPOCH
        throw(ArgumentError("from must be at or after the Unix epoch"))
    elseif islink(path) || (ispath(path) && (!isdir(path) || !isempty(readdir(path))))
        throw(ArgumentError("$path already holds files or is a link. Since a download never overwrites, pick a new folder"))
    end
    tickers = _tickers(markets)

    # Claim new subdirectories before sending the first request -
    mkpath(path)
    mkdir(joinpath(path, "candles"))
    mkdir(joinpath(path, "trades"))
    model = KalshiSDK.build(KalshiSDK.MyKalshiGetHistoricalCutoffEndpointModel, NamedTuple())
    limits = _request(client, model)
    settlement = _isotime(limits["market_settled_ts"])
    creation = _isotime(limits["trades_created_ts"])

    # Candle end times are whole seconds within the requested bounds -
    start = ceil(Int, datetime2unix(from))
    stop = floor(Int, datetime2unix(to))
    for ticker in tickers

        # Settlement selects the candle source while creation time partitions trades -
        series = _series(client, ticker, settlement)
        bars = _fetchcandles(client, ticker, series, start, stop, minutes)
        tape = _fetchtrades(client, ticker, from, to, creation)
        _publishfile(joinpath(path, "candles", ticker * ".json"), bars)
        _publishfile(joinpath(path, "trades", ticker * ".json"), tape)
    end

    # Parse every file before the folder can be mistaken for a complete download -
    info = Dict{String,Any}("tickers"=>tickers, "start_ts"=>datetime2unix(from),
        "end_ts"=>datetime2unix(to), "period_interval"=>minutes, "host"=>client.base_url,
        "fetched_at"=>string(now(UTC)))
    result = _read_download(path, info)
    _publishfile(joinpath(path, "download.json"), info)
    return result
end

"""
    download(KalshiDownload, path; client, markets, from, to, minutes=1)

Read Kalshi trades and candlesticks into a new or empty directory.

### Arguments
Use a client from `KalshiSDK.load_client(...)` and a vector of market tickers.
Supply inclusive UTC `DateTime` bounds and a period of 1, 60 or 1440 minutes.
The client selects the production or demo exchange.

### Returns
The download holds the saved trades and candles. The file `download.json`
appears only after the market files have been read successfully.

### Throws
An `ArgumentError` identifies invalid settings or an occupied destination.
Network and file errors leave any partial download without a completion marker.

### Example
    d = download(KalshiDownload, mktempdir(); client, markets=["KXORCLEPS-27Q2-148"],
        from=DateTime(2026, 12, 14, 20, 30), to=DateTime(2026, 12, 14, 21, 30))
"""
function download(::Type{KalshiDownload}, path::AbstractString; client::KalshiSDK.KalshiClient,
    markets, from::DateTime, to::DateTime, minutes=1)

    # Keep the public method restricted to authenticated SDK clients -
    return _download(path, client, markets, from, to, minutes)
end

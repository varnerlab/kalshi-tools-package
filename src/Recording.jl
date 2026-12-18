"""
    load(KalshiRecording, path)

Read all hourly files and replay both subscriptions in arrival order.

### Arguments
Supply the folder containing `data/` and `events.jsonl`.

### Returns
The recording holds quote changes, trades and gaps in memory. The loader warns
about unreadable lines and includes their count in the summary.

### Throws
An `ArgumentError` identifies a missing folder, an incorrect folder type or a
recording without any readable messages.

### Example
    r = load(KalshiRecording, "recordings")
"""
function load(::Type{KalshiRecording}, path::AbstractString)

    # Read both subscriptions before checking for an empty recording -
    _check_recording(path)
    raw = _readrecording(path)
    if isempty(raw.stream) && isempty(raw.trades)
        throw(ArgumentError("the data files in $path hold no messages"))
    end

    # Include markets that never received a message -
    tickers = Set(raw.trades.market)
    for event in raw.events

        # Each run can subscribe to a different group of markets -
        if event["event"] == "started"
            union!(tickers, event["markets"])
        end
    end

    # Index book messages by market and take extrema over both subscriptions -
    index = Dict(m => Int[] for m in tickers)
    first = minimum(raw.trades.time; init=typemax(DateTime))
    last = maximum(raw.trades.time; init=typemin(DateTime))
    snapshots = 0
    for (i, m) in enumerate(raw.stream)

        # A ticker absent from the start event can still have messages -
        push!(get!(Vector{Int}, index, m.market), i)
        first = min(first, m.time)
        last = max(last, m.time)
        snapshots += m.snapshot
    end

    # Keep the replay counts separate from the recorder's heartbeat -
    tops, losses, dropped = _replay(raw.stream, raw.trades, raw.events; positions=raw.positions)
    counts = Dict("snapshots"=>snapshots, "deltas"=>length(raw.stream)-snapshots,
        "trades"=>nrow(raw.trades), "skipped"=>raw.skipped, "dropped"=>dropped)
    return KalshiRecording(path, sort!(collect(keys(index))), raw.stream, index, raw.trades,
        tops, losses, raw.events, raw.heartbeat, counts, first, last, raw.units)
end

"""
    markets(x)

### Arguments
Supply a recording or download.

### Returns
A sorted copy of the ticker list includes markets with no trades.

### Example
    tickers = markets(r)
"""
markets(x::_Dataset) = copy(x.markets)

"""
### Arguments
Supply a dataset, an optional ticker and optional inclusive UTC bounds.

### Returns
The result is `nothing` for a valid request.

### Throws
An `ArgumentError` identifies an unknown ticker or invalid bounds.
"""
function _window(x, market, from, to)

    # Distinguish a misspelled ticker from a market without observations -
    if !isnothing(market) && !(market in x.markets)
        throw(ArgumentError("no market named $market. The call markets(x) lists the markets"))
    end

    # Times use one UTC convention for both sources -
    if !(from isa Union{Nothing,DateTime}) || !(to isa Union{Nothing,DateTime})
        throw(ArgumentError("use UTC DateTime values for from and to"))
    elseif !isnothing(from) && !isnothing(to) && from > to
        throw(ArgumentError("from ($from) is after to ($to)"))
    end
    return nothing
end

"""
### Arguments
Supply a time series, an optional market and inclusive time bounds.

### Returns
The result selects rows in their original order.

### Throws
A missing market or time column raises an `ArgumentError`.
"""
function _rows(table, market, from, to)

    # Combine the requested ticker and timestamp limits -
    keep = trues(nrow(table))
    if !isnothing(market)
        keep .&= table.market .== market
    end
    if !isnothing(from)
        keep .&= table.time .>= from
    end
    if !isnothing(to)
        keep .&= table.time .<= to
    end
    return keep
end

"""
    trades(x; market=nothing, from=nothing, to=nothing, quotes=false)

### Arguments
Supply a recording or download. Optionally select one ticker and inclusive UTC
bounds. Recordings use the exchange send time and downloads use the trade creation time.
For a recording, set `quotes=true` to compare executions with earlier YES quotes.

### Returns
Each row gives the time, market, YES and NO prices in dollars, contract count,
side taken by the initiating trader and trade ID.

With `quotes=true`, the columns `bid`, `ask` and `quote_time` describe the
market's last observation in `book(r)` strictly before the trade's millisecond,
even if it precedes the requested window. The flag `tied` indicates an observation
in the same market and millisecond as the trade. Timestamps alone cannot establish
the order of events within a tie.

For two-sided quotes, `location` compares the YES trade price with the earlier
bid and ask. Its values are `below bid`, `at bid`, `inside`, `at ask` and
`above ask`. The labels `one side` and `no quote` identify incomplete quotes.

### Throws
An `ArgumentError` identifies an unknown market, invalid window or a request
for quote updates from a download.
"""
function trades(x::_Dataset; market=nothing, from=nothing, to=nothing, quotes::Bool=false)

    # Only recordings have the individual observations needed to match quotes -
    _window(x, market, from, to)
    if quotes && !(x isa KalshiRecording)
        throw(ArgumentError("quotes=true requires a KalshiRecording"))
    end

    # Omit the recorder's receive clock and subscription count -
    columns = [:time, :market, :yes_price, :no_price, :count, :taker, :id]
    tape = x.trades[_rows(x.trades, market, from, to), columns]

    # Include observations before the selected window in the comparison -
    if quotes
        _quotes!(tape, x.tops)
    end
    return tape
end

"""
    book(r; market=nothing, from=nothing, to=nothing)

### Arguments
Supply a recording and optionally one ticker and inclusive UTC bounds.

### Returns
The table gives the initial observation and each change in the best YES bid,
ask or size. A missing side has no orders or falls in a gap. Use `gaps(...)` to distinguish the cases.
When the window starts between changes, the first row for each known market
gives the quote in force at `from`, up to the last recorded message.

### Throws
An `ArgumentError` identifies an unknown market or invalid window.
"""
function book(r::KalshiRecording; market=nothing, from=nothing, to=nothing)

    # Select genuine changes, including all changes exactly at the start -
    _window(r, market, from, to)
    table = r.tops
    result = table[_rows(table, market, from, to), :]
    if isnothing(from) || from > r.last_time
        return result
    end

    # Retain one earlier observation per ticker, in arrival order -
    previous = Dict{String,Int}()
    for i in eachindex(table.time)

        # Track the last observation strictly before the start -
        ticker = table.market[i]
        if table.time[i] < from && (isnothing(market) || ticker == market)
            previous[ticker] = i
        end
    end

    # Suppress a carried quote if a genuine observation is present -
    for i in eachindex(result.time)

        # Keep every genuine change at the boundary, even with equal times -
        if result.time[i] == from
            delete!(previous, result.market[i])
        end
    end

    # Label only the carried quotes with the requested start time -
    initial = table[sort!(collect(values(previous))), :]
    initial.time .= from
    return vcat(initial, result)
end

"""
    gaps(r; market=nothing)

### Arguments
Supply a recording and optionally one market ticker.

### Returns
Each row gives the market, the start, the recovery time and the cause of a gap.
A missing recovery time means the interruption remained open. A missing market
identifies a trade gap shared by all markets.

### Throws
An `ArgumentError` identifies an unknown ticker.
"""
function gaps(r::KalshiRecording; market=nothing)

    # Global trade gaps remain visible under every market filter -
    _window(r, market, nothing, nothing)
    if isnothing(market)
        return copy(r.gaps)
    end
    return r.gaps[ismissing.(r.gaps.market) .| isequal.(r.gaps.market, market), :]
end

"""
### Arguments
Supply a text stream, the plain text format and a recording.

### Returns
The summary compares the replay with the optional heartbeat.

### Throws
Output errors propagate to the caller.
"""
function Base.show(io::IO, ::MIME"text/plain", r::KalshiRecording)

    # Report the observed interval, message totals and lost data -
    c = r.counts
    println(io, "KalshiRecording of ", r.path)
    println(io, "  markets: ", length(r.markets))
    println(io, "  from ", r.first_time, " to ", r.last_time, " (UTC)")
    println(io, "  messages: ", c["deltas"], " deltas, ", c["snapshots"], " snapshots, ", c["trades"], " trades")
    println(io, "  lines skipped: ", c["skipped"], ", deltas dropped in gaps: ", c["dropped"])
    println(io, "  gaps: ", nrow(r.gaps))

    # The recorder may omit counters whose values are zero -
    print(io, "  the recorder's counts: ")
    if haskey(r.heartbeat, "counters")
        h = r.heartbeat["counters"]
        print(io, get(h, "messages_orderbook_delta", 0), " deltas, ",
            get(h, "messages_orderbook_snapshot", 0), " snapshots, ", get(h, "messages_trade", 0),
            " trades, ", get(h, "gaps", 0), " gaps, ", get(h, "write_errors", 0), " write errors")
    else
        print(io, "none (no heartbeat.json)")
    end
end

"""
    snapshot(r, market, time)

### Arguments
Supply a recording, a market ticker and a UTC `DateTime`. Updates at exactly
the requested millisecond are included in file order.

### Returns
The table lists YES bids and then NO bids in descending price order on each
side. The column `yes_price` expresses a NO bid as a YES ask. A known empty
book has no rows.

### Throws
An `ArgumentError` identifies an unknown ticker, a time outside the recording
or an unavailable book. A recovery snapshot is usable at its send time.
"""
function snapshot(r::KalshiRecording, market::AbstractString, time::DateTime)

    # A trade gap has no bearing on the resting orders -
    _window(r, market, nothing, nothing)
    if !(r.first_time <= time <= r.last_time)
        throw(ArgumentError("$time is outside the recording, which runs from $(r.first_time) to $(r.last_time)"))
    end

    # Reject only interruptions of this market's order book -
    for row in eachrow(r.gaps)

        # A gap includes its starting instant and excludes the next valid snapshot -
        if isequal(row.market, market) && row.from <= time && (ismissing(row.to) || time < row.to)
            throw(ArgumentError("$time falls in a gap of $market ($(row.cause)) from $(row.from) to $(row.to)"))
        end
    end

    # Search in reverse file order because exchange timestamps can tie -
    indices = r.index[market]
    start = 0
    for j in reverse(eachindex(indices))

        # Skip later messages even when an exchange clock has moved backwards -
        m = r.stream[indices[j]]
        if m.snapshot && m.time <= time
            start = j
            break
        end
    end

    # Trades alone cannot establish the initial book -
    if start == 0
        throw(ArgumentError("$time falls in a gap of $market before its first snapshot"))
    end

    # Use the same integer update and consistency rules as the original replay -
    b = _Book()
    for j in start:length(indices)

        # Apply every eligible change in arrival order -
        m = r.stream[indices[j]]
        if m.time <= time && !_apply!(b, m)
            throw(ArgumentError("inconsistent order book for $market at $(m.time)"))
        end
    end

    # Express both sides as prices for a YES contract -
    levels = DataFrame(side=String[], price=Float64[], size=Float64[], yes_price=Float64[])
    for (side, bids) in (("yes", b.yes), ("no", b.no))

        # Present the best bid on each side first -
        for price in sort!(collect(keys(bids)), rev=true)

            # Only a NO bid needs to be converted to an ask -
            yes = price
            if side == "no"
                yes = _DOLLAR - price
            end
            push!(levels, (side, _dollars(price), _contracts(bids[price]), _dollars(yes)))
        end
    end
    return levels
end

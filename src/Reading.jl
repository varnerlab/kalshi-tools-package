"""
### Arguments
Supply the message body and the name of one side of the order book.

### Returns
Each pair holds an integer price and resting size. An absent side is empty.

### Throws
An `ArgumentError` identifies a malformed level or decimal.
"""
function _levels(body, key)

    # A snapshot can omit one side or both sides -
    levels = Tuple{Int,Int}[]
    for pair in get(body, key, ())

        # Check the length before indexing the price and quantity -
        if length(pair) != 2
            throw(ArgumentError("expected a price and size in $key"))
        end
        push!(levels, (_price(pair[1]), _size(pair[2])))
    end
    return levels
end

"""
### Arguments
No arguments are needed.

### Returns
The empty table has the public trade columns and their types.
"""
function _tradetable()

    # Keep the same schema even when a market has no trades -
    return DataFrame(time=DateTime[], market=String[], yes_price=Float64[], no_price=Float64[],
        count=Float64[], taker=String[], id=String[])
end

"""
### Arguments
Supply a UTC time, ticker and trade body. The optional quantity is in hundredths of a contract.

### Returns
The tuple gives the seven public trade fields in table order.

### Throws
Missing or invalid fields raise a `KeyError` or `ArgumentError`.
"""
function _trade(time, market, body, count=_size(body["count_fp"]))

    # Both sources quote prices in dollars and quantities in contracts -
    yes = _price(body["yes_price_dollars"])
    no = _price(body["no_price_dollars"])
    taker = get(body, "taker_side", get(body, "taker_outcome_side", nothing))
    if !(taker in ("yes", "no")) || count <= 0 || yes + no != _DOLLAR
        throw(ArgumentError("invalid taker, size or complementary trade prices"))
    end
    return (time, market, _dollars(yes), _dollars(no), _contracts(count), taker, body["trade_id"]::String)
end

"""
### Arguments
Supply the two message collections, trade positions, integer quantities and one decoded record.

### Returns
The method appends a recognized message in file order.

### Throws
Incomplete messages and invalid fields raise parsing errors.
"""
function _record!(stream, tape, positions, units, record)

    # Ignore subscriptions unrelated to trades and order books -
    kind = record["type"]
    if !(kind in ("trade", "orderbook_snapshot", "orderbook_delta"))
        return nothing
    end

    # Read both clocks before separating the two subscriptions -
    time = _mstime(record["sending_ts_ms"])
    recv = _isotime(record["recv_time"])
    seq = Int(record["seq"])
    body = record["msg"]
    market = body["market_ticker"]::String

    # Remember how many book messages preceded each trade, even for tied times -
    if kind == "trade"
        count = _size(body["count_fp"])
        push!(tape, (_trade(time, market, body, count)..., seq, recv))
        push!(units, count)
        push!(positions, length(stream))
    elseif kind == "orderbook_snapshot"

        # A snapshot replaces both sides of the market -
        yes = _levels(body, "yes_dollars_fp")
        no = _levels(body, "no_dollars_fp")
        push!(stream, BookMessage(time, recv, seq, market, true, :none, 0, 0, yes, no))
    else

        # A delta adds a signed quantity to one side -
        side = body["side"]
        if !(side in ("yes", "no"))
            throw(ArgumentError("invalid order book side $side"))
        end
        push!(stream, BookMessage(time, recv, seq, market, false, Symbol(side),
            _price(body["price_dollars"]), _size(body["delta_fp"]), _NOLEVELS, _NOLEVELS))
    end
    return nothing
end

"""
### Arguments
Supply a caught error, file name and one-based line number.

### Returns
A warning locates the rejected record.

### Throws
Unexpected exceptions and interrupts propagate to the caller.
"""
function _skipped(err, file, number)

    # Separate JSON syntax errors from missing fields and conversion failures -
    if err isa ErrorException || err isa EOFError
        reason = "not complete JSON"
    elseif err isa Union{ArgumentError,KeyError,MethodError,TypeError,InexactError,BoundsError}
        reason = sprint(showerror, err)
    else
        rethrow(err)
    end
    @warn "skipped line $number of $file. $reason"
end

"""
### Arguments
Supply a checked recorder folder.

### Returns
The result holds book messages, trades, trade positions and quantities, events, heartbeat and skipped line count.

### Throws
File errors propagate. Malformed lines emit warnings.
"""
function _readrecording(path::AbstractString)

    # Allocate separate tables while preserving the relative order of messages -
    stream = BookMessage[]
    tape = _tradetable()
    tape.seq = Int[]
    tape.recv = DateTime[]
    positions = Int[]
    units = Int[] # hundredths of a contract before conversion for display
    skipped = 0

    # Read each hour once, including any continuation files -
    for file in _datafiles(path)

        # A truncated line can occur in the middle of an earlier run -
        for (number, line) in enumerate(_lines(file))

            # Count a rejected line once, with its original location -
            try
                _record!(stream, tape, positions, units, JSON.parse(line))
            catch err
                _skipped(err, file, number)
                skipped += 1
            end
        end
    end

    # Read the event log after the last data file to include recent disconnects -
    events = Dict{String,Any}[]
    file = joinpath(path, "events.jsonl")
    for (number, line) in enumerate(_lines(file))

        # Validate event fields before the merge uses the recorder clock -
        try
            event = JSON.parse(line)::Dict{String,Any}
            _isotime(event["time"])

            # Only a start event declares the full subscription list -
            if event["event"] == "started"
                Vector{String}(event["markets"])
            end
            push!(events, event)
        catch err
            _skipped(err, file, number)
            skipped += 1
        end
    end

    # The optional heartbeat is the recorder's independent count -
    heartbeat = Dict{String,Any}()
    file = joinpath(path, "heartbeat.json")
    if isfile(file)

        # A damaged status file cannot supply independent counts -
        try
            heartbeat = JSON.parsefile(file)::Dict{String,Any}
        catch err
            _skipped(err, file, 1)
            skipped += 1
        end
    end
    return (; stream, trades=tape, positions, units, events, heartbeat, skipped)
end

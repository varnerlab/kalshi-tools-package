# Each side maps a price in ten-thousandths of a dollar to a size in hundredths -
const _Side = Dict{Int,Int}
const _CLOSING = ("stopped", "interrupted", "duration_reached", "stream_failed",
    "record_loop_failed", "process_exiting")

"""One market's resting bids, open gap row and last published quote."""
Base.@kwdef mutable struct _Book
    yes::_Side = _Side()
    no::_Side = _Side()
    gap::Int = 0
    blank::Int = 0 # position of the missing quote published when this gap opened
    last::Union{Nothing,NTuple{4,_Value}} = nothing
end

"""State shared by the subscriptions, the current run and the two output tables."""
Base.@kwdef mutable struct _Replay
    books::Dict{String,_Book} = Dict{String,_Book}()
    active::Set{String} = Set{String}()
    tops::DataFrame = DataFrame(time=DateTime[], market=String[], bid=_Value[], bid_size=_Value[],
        ask=_Value[], ask_size=_Value[])
    gaps::DataFrame = DataFrame(market=Union{Missing,String}[], from=DateTime[],
        to=Union{Missing,DateTime}[], cause=String[])
    last::Union{Nothing,DateTime} = nothing
    closed::Union{Nothing,DateTime} = nothing
    bookseq::Union{Nothing,Int} = nothing
    tradeseq::Union{Nothing,Int} = nothing
    tradetime::Union{Nothing,DateTime} = nothing
    tradegap::Int = 0
    dropped::Int = 0
end

"""
### Arguments
Supply the resting levels for one market and its next message.

### Returns
The result is true for positive, unique levels with no crossed or locked quotes.
An empty side is valid.

### Throws
Integer overflow raises an `OverflowError`.
"""
function _apply!(b::_Book, m::BookMessage)

    # A new snapshot replaces all levels, including an omitted side -
    if m.snapshot
        empty!(b.yes)
        empty!(b.no)
        for (side, levels) in ((b.yes, m.yes), (b.no, m.no))

            # Each resting price must occur once with positive size -
            for (price, amount) in levels

                # Duplicate levels have no unambiguous resting quantity -
                if amount <= 0 || haskey(side, price)
                    return false
                end
                side[price] = amount
            end
        end
    else

        # Apply the signed change to the named side only -
        side = b.yes
        if m.side == :no
            side = b.no
        end
        amount = Base.checked_add(get(side, m.price, 0), m.change)

        # A fully removed level must no longer participate in the best quote -
        if amount < 0
            return false
        elseif amount == 0
            delete!(side, m.price)
        else
            side[m.price] = amount
        end
    end

    # A NO bid at p is a YES ask at one dollar minus p -
    return isempty(b.yes) || isempty(b.no) || maximum(keys(b.yes)) + maximum(keys(b.no)) < _DOLLAR
end

"""
### Arguments
Supply the replay, market, its book and the UTC time of a change.

### Returns
The quote table receives the initial observation and each later change in price or size.
"""
function _publish!(state, market, b::_Book, time)

    # Leave the price and size of each unavailable side missing -
    bid = sizebid = ask = sizeask = missing
    if b.gap == 0 && !isempty(b.yes)
        best = maximum(keys(b.yes))
        bid, sizebid = _dollars(best), _contracts(b.yes[best])
    end

    # Complement the price before conversion to dollars to preserve exact ticks -
    if b.gap == 0 && !isempty(b.no)
        best = maximum(keys(b.no))
        ask, sizeask = _dollars(_DOLLAR - best), _contracts(b.no[best])
    end

    # Compare missing values as equal across consecutive observations -
    values = (bid, sizebid, ask, sizeask)
    if !isequal(values, b.last)
        push!(state.tops, (time, market, values...))
        b.last = values
    end
    return nothing
end

"""
### Arguments
Supply the replay, market, start time and cause of missing book data.

### Returns
Each continuous interruption has one row and blanks any published quote.
"""
function _gap!(state, market, time, cause)

    # Preserve the first cause until a valid snapshot restores the book -
    b = get!(_Book, state.books, market)
    if b.gap == 0
        push!(state.gaps, (market, time, missing, cause))
        b.gap = nrow(state.gaps)

        # Remember whether this interruption actually changed the quote -
        previous = nrow(state.tops)
        _publish!(state, market, b, time)
        b.blank = 0
        if nrow(state.tops) > previous
            b.blank = nrow(state.tops)
        end
    end
    return nothing
end

"""
### Arguments
Supply the replay, start time and cause shared by the current run.

### Returns
Every active market enters a gap unless it already has one.
"""
function _interrupt!(state, time, cause)

    # An unlocated loss can affect every market on the subscription -
    for market in sort!(collect(state.active))
        _gap!(state, market, time, cause)
    end
end

"""
### Arguments
Supply the replay and the time of a reported or inferred trade loss.

### Returns
One row covers all markets from the preceding trade until the next trade.

If no preceding trade exists, the reported event time starts the interval.
"""
function _tradegap!(state, time)

    # A logged gap can precede a detected jump in the same subscription -
    if state.tradegap == 0
        push!(state.gaps, (missing, something(state.tradetime, time), missing, "trade gap"))
        state.tradegap = nrow(state.gaps)
    end
end

"""
### Arguments
Supply the replay, one recorder event and its UTC time.

### Returns
The event updates run membership, connection counts and open gaps.

### Throws
A malformed start event raises a `KeyError`.
"""
function _event!(state, event, time)

    # A closing event marks a gap only if a later run exists -
    kind = event["event"]
    if kind == "started"
        _interrupt!(state, something(state.closed, state.last, time), "stopped")
        state.active = Set{String}(event["markets"])
        state.closed = state.last = nothing
        _interrupt!(state, time, "start")
    elseif kind in _CLOSING && isnothing(state.closed)
        state.closed = time
    elseif kind == "disconnected"
        _interrupt!(state, time, "disconnected")
    elseif kind == "write_failed"
        _interrupt!(state, time, "write failed")
    elseif kind == "sequence_gap"

        # A trade gap never invalidates resting orders -
        if get(event, "channel", "") == "trade"
            _tradegap!(state, time)
        else
            _interrupt!(state, time, "sequence gap")
        end
    end

    # Subscriptions start independent counts on a new connection -
    if kind in ("started", "connected", "disconnected")
        state.bookseq = state.tradeseq = state.tradetime = nothing
    end
    return nothing
end

"""
### Arguments
Supply the replay and the next trade's market, time and sequence number.

### Returns
The trade closes any pending trade gap and updates the last message time.

The first trade on a connection establishes the sequence count.
"""
function _execution!(state, market, time, seq)

    # A missing trade affects the interval since the previous observed trade -
    push!(state.active, market)
    if !isnothing(state.tradeseq) && seq != state.tradeseq + 1
        _tradegap!(state, time)
    end

    # A logged jump and an inferred jump share the same end time -
    if state.tradegap != 0
        state.gaps.from[state.tradegap] = min(state.gaps.from[state.tradegap], time)
        state.gaps.to[state.tradegap] = time
        state.tradegap = 0
    end
    state.tradeseq = seq
    state.last = state.tradetime = time
end

"""
### Arguments
Supply the replay and the next book message in arrival order.

### Returns
A valid update changes the book. The replay counts deltas discarded in a gap.

### Throws
Integer overflow raises an `OverflowError`.
"""
function _update!(state, m::BookMessage)

    # A jump anywhere on the book subscription affects all active markets -
    push!(state.active, m.market)
    if !isnothing(state.bookseq) && m.seq != state.bookseq + 1
        _interrupt!(state, m.time, "sequence gap")
    end
    state.bookseq = m.seq
    state.last = m.time

    # Even an unlisted market needs a snapshot before its first delta -
    b = get!(_Book, state.books, m.market)
    if !m.snapshot && isnothing(b.last)
        _gap!(state, m.market, m.time, "start")
    end

    # Apply only usable messages and keep invalid snapshots from ending a gap -
    if !m.snapshot && b.gap != 0
        state.dropped += 1
        return nothing
    elseif !_apply!(b, m)
        _gap!(state, m.market, m.time, "inconsistent")
        return nothing
    elseif b.gap != 0

        # A send time can slightly precede the local event that requested recovery -
        if state.gaps.from[b.gap] > m.time
            state.gaps.from[b.gap] = m.time

            # Keep the blank quote from appearing after the restored quote -
            if b.blank != 0
                state.tops.time[b.blank] = m.time
            end
        end
        state.gaps.to[b.gap] = m.time
        b.gap = 0
    end
    _publish!(state, m.market, b, m.time)
    return nothing
end

"""
### Arguments
Supply book messages, trades and recorder events. Optional positions give the number of book messages before each trade.

### Returns
The result contains quote changes, sorted gaps and the discarded delta count.

### Throws
Malformed event times raise an `ArgumentError`.
"""
function _replay(stream, tape, events; positions=nothing)

    # Decode each recorder timestamp only once -
    state = _Replay()
    times = [_isotime(event["time"]) for event in events]
    i = j = k = 1  # next book message, trade and event

    # Merge by file position, falling back to receive times for separate input tables -
    while i <= length(stream) || j <= nrow(tape)

        # The last trade can follow every book message -
        istrade = i > length(stream)
        if !istrade && j <= nrow(tape)

            # A file position disambiguates equal receive times -
            if isnothing(positions)
                istrade = tape.recv[j] < stream[i].recv
            else
                istrade = positions[j] < i
            end
        end

        # Only the receive clock is comparable to event times -
        if istrade
            recv = tape.recv[j]
        else
            recv = stream[i].recv
        end

        # Apply every event preceding this message exactly once -
        while k <= length(events) && times[k] <= recv
            _event!(state, events[k], times[k])
            k += 1
        end

        # Exchange times label the resulting observations -
        if istrade
            _execution!(state, tape.market[j], tape.time[j], tape.seq[j])
            j += 1
        else
            _update!(state, stream[i])
            i += 1
        end
    end

    # Include losses reported after the last complete data line -
    for n in k:length(events)
        _event!(state, events[n], times[n])
    end
    sort!(state.gaps, [:from, :market])
    return state.tops, state.gaps, state.dropped
end

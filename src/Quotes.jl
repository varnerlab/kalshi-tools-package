"""
### Arguments
Supply an execution price and the earlier YES bid and ask, all in dollars.

### Returns
The label locates the price relative to a two-sided quote. An incomplete
quote gets a separate label regardless of the execution price.
"""
function _location(price, bid, ask)

    # Compare only complete quotes so a missing side cannot imply a price -
    if ismissing(bid) && ismissing(ask)
        return "no quote"
    elseif ismissing(bid) || ismissing(ask)
        return "one side"
    elseif price == bid
        return "at bid"
    elseif price == ask
        return "at ask"
    elseif price < bid
        return "below bid"
    elseif price > ask
        return "above ask"
    end
    return "inside"
end

"""
### Arguments
Supply a copy of the selected trades and the recording's full quote history.

### Returns
The trade table gains the last strictly earlier quote, its timestamp, a flag
for coincident updates and the price location. Trade order stays unchanged.
"""
function _quotes!(tape, tops)

    # Leave the earlier quote unavailable until the first observation -
    n = nrow(tape)
    tape.quote_time = Vector{Union{Missing,DateTime}}(missing, n)
    tape.bid = Vector{_Value}(missing, n)
    tape.ask = Vector{_Value}(missing, n)
    tape.tied = falses(n)
    tape.location = fill("no quote", n)

    # Return the same columns for windows without trades -
    if n == 0
        return tape
    end

    # Index only the requested markets, including observations before the window -
    indices = Dict(m => Int[] for m in unique(tape.market))
    for i in eachindex(tops.market)

        # Market tickers identify independent order books -
        market = tops.market[i]

        # Skip markets outside the selected trades -
        if haskey(indices, market)
            push!(indices[market], i)
        end
    end

    # Order lookup positions by time and break ties in replay order -
    for rows in values(indices)

        # Read only the times for this market -
        times = tops.time[rows]

        # Sort the index without changing the order of the original recording -
        if !issorted(times)
            rows[:] = rows[sortperm(times, alg=Base.Sort.MergeSort)]
        end
    end

    # Exclude every update sharing the execution's millisecond -
    for trade in eachrow(tape)

        # Locate the first observation at or after the trade time -
        rows = indices[trade.market]
        times = view(tops.time, rows)
        next = searchsortedfirst(times, trade.time)
        trade.tied = next <= length(times) && times[next] == trade.time

        # The preceding position holds the last change strictly before the trade -
        if next > 1
            i = rows[next - 1] # map the market position to the full quote table
            trade.quote_time = tops.time[i]
            trade.bid, trade.ask = tops.bid[i], tops.ask[i]
            trade.location = _location(trade.yes_price, trade.bid, trade.ask)
        end
    end
    return tape
end

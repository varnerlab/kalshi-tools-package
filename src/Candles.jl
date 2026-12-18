"""
### Arguments
No arguments are needed.

### Returns
The empty table defines the common candlestick columns for both sources.
"""
function _candletable()

    # Trade prices, quotes and open interest can all be unavailable -
    return DataFrame(time=DateTime[], market=String[], open=_Value[], high=_Value[],
        low=_Value[], close=_Value[], volume=Float64[], bid_open=_Value[], bid_high=_Value[],
        bid_low=_Value[], bid_close=_Value[], ask_open=_Value[], ask_high=_Value[],
        ask_low=_Value[], ask_close=_Value[], interest=_Value[])
end

"""
### Arguments
Supply a UTC time and the period length in milliseconds.

### Returns
The period number counts intervals from the Unix epoch. A timestamp on a boundary belongs to the period ending there.

### Throws
A zero period length raises a `DivideError` when computing a period number.
"""
_period(time, width) = cld(Dates.value(time - _EPOCH), width)

"""
### Arguments
Supply a quote or trade table, an optional market and a period width in milliseconds.

### Returns
Each market and period maps to its row positions in file order.

### Throws
A zero period length raises a `DivideError` when computing a period number.
"""
function _groups(table, market, width)

    # Index once so each market can visit its own rows without rescanning the table -
    groups = Dict{Tuple{String,Int},Vector{Int}}()
    times, tickers = table.time, table.market
    for i in eachindex(times)

        # Tied timestamps retain their arrival order within the period -
        ticker = tickers[i]
        if isnothing(market) || market == ticker
            key = (ticker, _period(times[i], width))
            push!(get!(Vector{Int}, groups, key), i)
        end
    end
    return groups
end

"""
### Arguments
Supply a price column, row positions for one period and its opening value.

### Returns
The tuple contains the open, high, low and close. Missing values do not contribute to extrema.

### Throws
Row positions outside the column raise a `BoundsError`.
"""
function _ohlc(column, rows, opening)

    # Include a known opening price even when the period has no updates -
    high = low = closing = opening
    for i in rows

        # A missing price clears the close and leaves the observed extremes intact -
        closing = column[i]
        if !ismissing(closing)
            high = max(coalesce(high, closing), closing)
            low = min(coalesce(low, closing), closing)
        end
    end
    return opening, high, low, closing
end

"""
    candles(r::KalshiRecording; market=nothing, minutes=1, from=nothing, to=nothing)

### Arguments
Supply a recording and a positive whole number of minutes. Optional inclusive
UTC bounds select period ends. Omit the ticker to include every market.

### Returns
Each period excludes its start and includes its end. Periods align to the Unix
epoch. Opening quotes carry forward the preceding closing quotes. Trade prices
are missing without executions and volume counts only observed contracts.
Open interest is unavailable. The first and last periods can be partial.

### Throws
An `ArgumentError` identifies an unknown market, invalid bounds or an invalid length.
"""
function candles(r::KalshiRecording; market=nothing, minutes=1, from=nothing, to=nothing)

    # Group changes before filtering so the first requested open has its history -
    _window(r, market, from, to)
    if !(minutes isa Integer) || minutes isa Bool || minutes < 1 || minutes > typemax(Int) ÷ 60_000
        throw(ArgumentError("minutes must be a whole number of at least 1"))
    end
    width = Int(minutes) * 60_000 # milliseconds per period
    quotes = _groups(r.tops, market, width)
    executions = _groups(r.trades, market, width)
    periods = _period(r.first_time, width):_period(r.last_time, width)
    result = _candletable()
    emptyrows = Int[]

    # Carry forward quotes independently for each market -
    for ticker in r.markets

        # Leave other markets out of a single-market request -
        if !isnothing(market) && ticker != market
            continue
        end

        # The first observed period has no prior closing quotes -
        bid = ask = missing
        for number in periods

            # An observed missing quote clears the price until orders return -
            time = _mstime(Base.checked_mul(number, width))
            rows = get(quotes, (ticker, number), emptyrows)
            bids = _ohlc(r.tops.bid, rows, bid)
            asks = _ohlc(r.tops.ask, rows, ask)
            bid, ask = last(bids), last(asks)

            # Apply the time window after carrying the closing quotes forward -
            if (!isnothing(from) && time < from) || (!isnothing(to) && time > to)
                continue
            end

            # Trade prices have no opening observation until the first execution -
            tape = get(executions, (ticker, number), emptyrows)
            opening = missing
            if !isempty(tape)
                opening = r.trades.yes_price[first(tape)]
            end
            prices = _ohlc(r.trades.yes_price, tape, opening)

            # Add quantities as integer hundredths to avoid cumulative roundoff -
            volume = 0
            for i in tape

                # Each index refers to one execution in the current period -
                volume = Base.checked_add(volume, r.trade_units[i])
            end
            push!(result, (time, ticker, prices..., _contracts(volume), bids..., asks..., missing))
        end
    end
    return result
end

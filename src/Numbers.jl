# Keep all price levels and sizes exact until a table needs display units -
const _DOLLAR = 10_000
const _CONTRACT = 100
const _EPOCH = DateTime(1970)

"""
### Arguments
Supply a decimal string and its maximum number of fractional digits.

### Returns
The signed integer counts units of the last decimal place.

### Throws
An ArgumentError identifies malformed or oversized values.
"""
function _fixed(s::AbstractString, digits::Int)

    # Validate the decimal point and sign before removing them -
    parts = match(r"\A(-?)([0-9]+)(?:\.([0-9]+))?\z", s)
    if isnothing(parts)
        throw(ArgumentError("invalid decimal $(repr(s))"))
    end

    # Pad the fractional part to the precision of the requested unit -
    sign, whole, fraction = parts.captures
    tail = something(fraction, "")
    if length(tail) > digits
        throw(ArgumentError("more than $digits decimal places in $(repr(s))"))
    end

    # Parse the scaled value once so overflow cannot wrap around -
    value = tryparse(Int, string(sign, whole, rpad(tail, digits, '0')))
    if isnothing(value)
        throw(ArgumentError("decimal outside the integer range $(repr(s))"))
    end
    return value
end

"""
### Arguments
Supply a binary contract price in dollars.

### Returns
The integer price counts ten-thousandths of a dollar.

### Throws
An ArgumentError identifies invalid prices or excess precision.
"""
function _price(s::AbstractString)

    # A binary contract pays at most one dollar -
    price = _fixed(s, 4)
    if !(0 <= price <= _DOLLAR)
        throw(ArgumentError("price outside zero to one dollar $(repr(s))"))
    end
    return price
end

"""
### Arguments
Supply a signed quantity in contracts.

### Returns
The integer quantity counts hundredths of a contract.

### Throws
An ArgumentError identifies invalid quantities or excess precision.
"""
_size(s::AbstractString) = _fixed(s, 2)

"""
### Arguments
Supply the price in ten-thousandths of a dollar.

### Returns
The price is in dollars.

### Throws
All integer prices are accepted.
"""
_dollars(price::Int) = price / _DOLLAR

"""
### Arguments
Supply the quantity in hundredths of a contract.

### Returns
The quantity is in contracts.

### Throws
All integer quantities are accepted.
"""
_contracts(amount::Int) = amount / _CONTRACT

"""
### Arguments
Supply milliseconds since the Unix epoch.

### Returns
The timestamp is a UTC DateTime.

### Throws
An InexactError signals a value too large for a Millisecond.
"""
_mstime(ms::Integer) = _EPOCH + Millisecond(ms)

"""
### Arguments
Supply a UTC timestamp with optional fractional seconds and a trailing Z.

### Returns
The DateTime retains the first three fractional digits.

### Throws
An ArgumentError identifies an invalid UTC timestamp.
"""
function _isotime(s::AbstractString)

    # Match the whole timestamp to avoid silently dropping a time zone offset -
    parts = match(r"\A(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(?:\.([0-9]+))?Z?\z", s)
    if isnothing(parts)
        throw(ArgumentError("invalid UTC time $(repr(s))"))
    end

    # Julia stores times to the millisecond -
    fraction = something(parts[2], "")
    return DateTime(parts[1]) + Millisecond(parse(Int, rpad(first(fraction, 3), 3, '0')))
end

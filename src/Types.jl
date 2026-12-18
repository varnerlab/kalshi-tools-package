# A delta changes one price level and needs no vectors of its own -
const _NOLEVELS = Tuple{Int,Int}[]
const _Value = Union{Missing,Float64}

"""One exchange message with integer prices and quantities and both UTC clocks."""
struct BookMessage
    time::DateTime
    recv::DateTime
    seq::Int
    market::String
    snapshot::Bool
    side::Symbol
    price::Int
    change::Int
    yes::Vector{Tuple{Int,Int}}
    no::Vector{Tuple{Int,Int}}
end

"""A recording or download held in memory."""
abstract type _Dataset end

"""
A KalshiSDK recording loaded by `load(KalshiRecording, path)`.

### Fields
The folder `path` contains the files for the sorted `markets`.
The vector `stream` holds order book messages in arrival order and `index` gives
their positions by market. The tables `trades`, `tops` and `gaps` hold executions,
best quotes and intervals of missing data. The recorder supplies `events` and
`heartbeat`. The loader supplies `counts` and the earliest and latest message
times in UTC, `first_time` and `last_time`.
"""
struct KalshiRecording <: _Dataset
    path::String
    markets::Vector{String}
    stream::Vector{BookMessage}
    index::Dict{String,Vector{Int}}
    trades::DataFrame
    tops::DataFrame
    gaps::DataFrame
    events::Vector{Dict{String,Any}}
    heartbeat::Dict{String,Any}
    counts::Dict{String,Int}
    first_time::DateTime
    last_time::DateTime
end

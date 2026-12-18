module KalshiTools

# Use the same table, clock and file interfaces as the calling notebook -
using DataFrames    # trade, quote and candlestick tables
using Dates         # UTC timestamps and periods
import FileIO: load
import Base: download
import JSON
import KalshiSDK

export load, download


# Parse fixed-point values and locate recorder files -
include("Numbers.jl")
include("Files.jl")


# Read the recorder's two subscriptions -
include("Types.jl")
include("Reading.jl")


include("Replay.jl")


include("Recording.jl")
export KalshiRecording, markets, trades, book, gaps

end

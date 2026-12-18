module KalshiTools

# Use the same table, clock and file interfaces as the calling notebook -
using DataFrames    # trade, quote and candlestick tables
using Dates         # UTC timestamps and periods
import FileIO: load
import Base: download
import JSON
import KalshiSDK

# Decode files and replay both recorder subscriptions -
include("Numbers.jl")
include("Files.jl")
include("Types.jl")
include("Reading.jl")
include("Replay.jl")
include("Recording.jl")
include("Quotes.jl")

# Aggregate observations and read or create download folders -
include("Candles.jl")
include("Download.jl")
include("Fetch.jl")

# Present the same trade and candle methods for both sources -
export KalshiRecording, KalshiDownload, load, download
export markets, trades, book, snapshot, candles, gaps

end

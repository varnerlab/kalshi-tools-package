# Load the public interface and the dependencies used to check it -
using KalshiTools   # recording and download methods
using DataFrames    # table comparisons
using Dates         # UTC windows
using Test          # assertions
import FileIO       # shared load function
import JSON         # fixture files
import KalshiSDK    # read-only API client

include("setup.jl")

@testset "KalshiTools" begin

    # Check that Julia and FileIO still own the two shared functions -
    @test KalshiTools.load === FileIO.load
    @test KalshiTools.download === Base.download

    # Check numbers, files, reading, replay, recording -
    include("numbers.jl")
    include("files.jl")
    include("reading.jl")
    include("replay.jl")
    include("recording.jl")
    include("quotes.jl")

    # Check snapshot, candles, download, fetch -
    include("snapshot.jl")
    include("candles.jl")
    include("download.jl")
    include("fetch.jl")

    # Run the optional read-only API check -
    include("network.jl")
end

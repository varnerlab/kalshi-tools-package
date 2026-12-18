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
end

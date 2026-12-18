const FIXTURES = joinpath(@__DIR__, "fixtures")

"""Copy the recorder fixture and simulate compression and an unfinished write."""
function recording_fixture()

    # Archive two completed hours in a private copy -
    path = joinpath(mktempdir(), "recording")
    cp(joinpath(FIXTURES, "recording"), path)
    for hour in (22, 23)

        # Leave the second run of hour 23 uncompressed -
        file = joinpath(path, "data", "multi-2026-12-13T$hour.jsonl")
        run(`gzip $file`)
    end

    # Simulate the newest hour with an incomplete line and an incomplete archive -
    file = joinpath(path, "data", "multi-2026-12-14T00.jsonl")
    partial = """{"type":"orderbook_delta","sid":2,"seq":9,"msg":{"delta_fp":"1.00","ts_ms"""
    write(file, read(file, String) * partial)
    write(file * ".gz", read(`gzip -c $file`)[1:20]) # retain only the header
    return path
end

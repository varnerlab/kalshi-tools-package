@testset "files" begin

    # Check hour order, compression and continuation files -
    path = recording_fixture()
    files = KalshiTools._datafiles(path)
    @test basename.(files) == ["multi-2026-12-13T22.jsonl.gz", "multi-2026-12-13T23.jsonl.gz",
        "multi-2026-12-13T23-part2.jsonl", "multi-2026-12-14T00.jsonl"]
    @test length(KalshiTools._lines(files[1])) == 13
    @test length(KalshiTools._lines(files[4])) == 4

    # a damaged archive keeps what gzip could read, and warns -
    damaged = joinpath(mktempdir(), "multi-2026-12-13T05.jsonl.gz")
    write(damaged, read(joinpath(path, "data", "multi-2026-12-14T00.jsonl.gz")))
    @test_logs (:warn, r"gzip could not read all of") KalshiTools._lines(damaged)

    @test KalshiTools._check_recording(path) === nothing
    @test_throws "no folder at" KalshiTools._check_recording(joinpath(path, "nothing-here"))
    empty = mktempdir()
    mkpath(joinpath(empty, "data"))
    write(joinpath(empty, "events.jsonl"), "")
    @test_throws "no recorder data files" KalshiTools._check_recording(empty)
    noevents = mktempdir()
    cp(joinpath(path, "data"), joinpath(noevents, "data"))
    @test_throws "no events.jsonl" KalshiTools._check_recording(noevents)
    download = mktempdir()
    write(joinpath(download, "download.json"), "{}")
    @test_throws "use load(KalshiDownload, path)" KalshiTools._check_recording(download)
end

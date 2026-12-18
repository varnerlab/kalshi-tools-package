@testset "recording" begin

    # Check the public tables against the recorder fixture -
    path = recording_fixture()
    r = @test_logs (:warn,) match_mode = :any load(KalshiRecording, path)
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    @test r isa KalshiRecording
    @test markets(r) == ["KXA-1", "KXB-2"]
    @test names(trades(r)) == ["time", "market", "yes_price", "no_price", "count", "taker", "id"]
    @test trades(r; market = "KXB-2").id == ["b1"]
    @test trades(r; from = t(22, 30)).id == ["b1", "a2"]
    @test nrow(book(r; market = "KXA-1")) == 13
    @test nrow(book(r)) == 21
    @test isempty(book(r; from=r.last_time + Millisecond(1)))

    # a window that starts between two changes starts with the values in force -
    w = book(r; market = "KXA-1", from = t(22, 2, 30), to = t(22, 31))
    @test w.time == [t(22, 2, 30), t(22, 3), t(22, 30), t(22, 30, 2)]
    @test isequal(w.bid, [0.42, 0.42, missing, 0.41])
    @test isequal(w.ask, [0.45, 0.50, missing, 0.44])

    @test nrow(gaps(r)) == 10
    @test isequal(gaps(r; market = "KXB-2").market, ["KXB-2", "KXB-2", missing, "KXB-2", "KXB-2"])

    @test_throws "markets(x) lists the markets" book(r; market = "KXA-9")
    @test_throws "markets(x) lists the markets" trades(r; market = "KXA-9")
    @test_throws "is after to" trades(r; from = t(0, 0; day = 14), to = t(22, 0))

    text = sprint(show, MIME"text/plain"(), r)
    @test occursin("markets: 2", text)
    @test occursin("from 2026-12-13T22:00:02 to 2026-12-14T00:02:00 (UTC)", text)
    @test occursin("messages: 11 deltas, 8 snapshots, 3 trades", text)
    @test occursin("lines skipped: 1, deltas dropped in gaps: 2", text)
    @test occursin("gaps: 10", text)
    @test occursin("the recorder's counts: 11 deltas, 8 snapshots, 3 trades, 1 gaps, 0 write errors", text)

    folder = mktempdir()
    write(joinpath(folder, "download.json"), "{}")
    @test_throws "use load(KalshiDownload, path)" load(KalshiRecording, folder)
end

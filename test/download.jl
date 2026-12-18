@testset "download folders" begin

    # Read a sparse market and an empty market -
    path = joinpath(FIXTURES, "download")
    d = load(KalshiDownload, path)
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    @test markets(d) == ["KXC-3", "KXD-4"]
    @test trades(d).id == ["t1", "t2"]
    @test trades(d).time[1] == t(22, 0, 40, 123)
    @test trades(d).count == [4.0, 1.5]
    @test trades(d).taker == ["no", "yes"]

    c = candles(d; market = "KXC-3")
    @test c.time == [t(22, 1), t(22, 2), t(22, 3), t(22, 4), t(22, 5)]
    @test c.bid_close == [0.31, 0.31, 0.31, 0.31, 0.32]
    @test c.bid_open == [0.30, 0.31, 0.31, 0.31, 0.31]
    @test c.ask_close == [0.34, 0.34, 0.34, 0.34, 0.34]
    @test c.volume == [4.0, 0.0, 0.0, 0.0, 1.5]
    @test c.interest == [10.0, 10.0, 10.0, 10.0, 11.5]
    @test isequal(c.open, [0.33, missing, missing, missing, 0.34])

    # a market with no data gives empty tables with the usual columns -
    @test nrow(candles(d; market = "KXD-4")) == 0
    @test nrow(trades(d; market = "KXD-4")) == 0

    # both types give the same columns -
    r = @test_logs (:warn,) match_mode = :any load(KalshiRecording, recording_fixture())
    @test names(candles(d)) == names(candles(r))
    @test names(trades(d)) == names(trades(r))

    @test_throws "1-minute candlesticks" candles(d; minutes = 5)
    @test_throws "markets(x) lists the markets" trades(d; market = "KXC-9")

    text = sprint(show, MIME"text/plain"(), d)
    @test occursin("markets: 2", text)
    @test occursin("trades: 2, candlesticks: 3", text)
    @test occursin("1-minute candlesticks", text)

    unfinished = joinpath(mktempdir(), "unfinished")
    cp(path, unfinished)
    rm(joinpath(unfinished, "download.json"))
    @test_throws "unfinished download" load(KalshiDownload, unfinished)
    @test_throws "use load(KalshiRecording, path)" load(KalshiDownload, recording_fixture())
end

@testset "single-source and incomplete folders" begin

    # Check the error for each missing folder or missing set of files -
    source = joinpath(FIXTURES, "download")
    path = mktempdir()
    @test_throws "no folder at" load(KalshiDownload, joinpath(path, "absent"))
    cp(joinpath(source, "download.json"), joinpath(path, "download.json"))
    @test_throws "no candles/ or trades/ files" load(KalshiDownload, path)

    # Each source alone provides both table schemas -
    for kind in ("trades", "candles")

        # Keep one complete set of files for all declared tickers -
        copydir = mktempdir()
        cp(joinpath(source, "download.json"), joinpath(copydir, "download.json"))
        cp(joinpath(source, kind), joinpath(copydir, kind))
        data = load(KalshiDownload, copydir)
        @test isempty(candles(data)) == (kind == "trades")
        @test isempty(trades(data)) == (kind == "candles")
        @test markets(data) == ["KXC-3", "KXD-4"]
    end
end

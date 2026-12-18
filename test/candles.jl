@testset "candles from a recording" begin

    # Check every price, quantity and missing observation -
    r = @test_logs (:warn,) match_mode = :any load(KalshiRecording, recording_fixture())
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    c = candles(r; market = "KXA-1", from = t(22, 1), to = t(22, 5))
    @test c.time == [t(22, 1), t(22, 2), t(22, 3), t(22, 4), t(22, 5)]
    @test isequal(c.bid_open, [missing, 0.43, 0.42, 0.42, 0.42])
    @test isequal(c.bid_high, [0.43, 0.43, 0.42, 0.42, 0.42])
    @test isequal(c.bid_low, [0.42, 0.42, 0.42, 0.42, 0.42])
    @test isequal(c.bid_close, [0.43, 0.42, 0.42, 0.42, 0.42])
    @test isequal(c.ask_open, [missing, 0.45, 0.45, 0.50, 0.50])
    @test isequal(c.ask_high, [0.45, 0.45, 0.50, 0.50, 0.50])
    @test isequal(c.ask_low, [0.45, 0.45, 0.45, 0.50, 0.50])
    @test isequal(c.ask_close, [0.45, 0.45, 0.50, 0.50, 0.50])
    @test isequal(c.open, [missing, 0.43, missing, missing, missing])
    @test isequal(c.close, [missing, 0.43, missing, missing, missing])
    @test c.volume == [0.0, 2.25, 0.0, 0.0, 0.0]
    @test all(ismissing, c.interest)

    five = candles(r; market = "KXA-1", minutes = 5, from = t(22, 5), to = t(22, 5))
    @test nrow(five) == 1
    @test isequal((five.bid_open[1], five.bid_high[1], five.bid_low[1], five.bid_close[1]),
        (missing, 0.43, 0.42, 0.42))
    @test five.ask_close[1] == 0.50
    @test five.volume[1] == 2.25

    # every minute from 22:01 to 00:02 is a row, with or without data -
    @test nrow(candles(r; market = "KXA-1")) == 122
    @test_throws "minutes must be" candles(r; minutes = 0)
end

@testset "replay" begin

    # Compare replay with hand-calculated quotes and gaps -
    raw = @test_logs (:warn, r"skipped line 4") KalshiTools._readrecording(recording_fixture())
    tops, gaps, dropped = KalshiTools._replay(raw.stream, raw.trades, raw.events)
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    @test dropped == 2
    @test isequal(gaps.market, ["KXA-1", "KXB-2", "KXA-1", "KXB-2", missing, "KXA-1", "KXB-2",
        "KXA-1", "KXB-2", "KXA-1"])
    @test gaps.from == [t(22, 0), t(22, 0), t(22, 30), t(22, 30), t(22, 40), t(23, 10), t(23, 10),
        t(23, 30), t(23, 30), t(0, 1; day = 14)]
    @test isequal(gaps.to, [t(22, 0, 2), t(22, 0, 2, 100), t(22, 30, 2), t(22, 50), t(23, 5),
        t(23, 20, 2), t(23, 20, 2, 100), t(0, 0, 10; day = 14), t(23, 40), missing])
    @test gaps.cause == ["start", "start", "disconnected", "disconnected", "trade gap", "stopped",
        "stopped", "sequence gap", "sequence gap", "inconsistent"]

    a = tops[tops.market .== "KXA-1", :]
    @test a.time == [t(22, 0), t(22, 0, 2), t(22, 1), t(22, 2), t(22, 3), t(22, 30), t(22, 30, 2),
        t(23, 0, 30), t(23, 10), t(23, 20, 2), t(23, 30), t(0, 0, 10; day = 14), t(0, 1; day = 14)]
    @test isequal(a.bid, [missing, 0.42, 0.43, 0.42, 0.42, missing, 0.41, 0.41, missing, 0.39,
        missing, 0.38, missing])
    @test isequal(a.bid_size, [missing, 5.5, 2.25, 5.5, 5.5, missing, 4.0, 4.0, missing, 8.0,
        missing, 1.0, missing])
    @test isequal(a.ask, [missing, 0.45, 0.45, 0.45, 0.50, missing, 0.44, missing, missing, 0.41,
        missing, 0.40, missing])
    @test isequal(a.ask_size, [missing, 7.0, 7.0, 7.0, 3.0, missing, 6.0, missing, missing, 2.0,
        missing, 1.0, missing])

    b = tops[tops.market .== "KXB-2", :]
    @test b.time == [t(22, 0), t(22, 0, 2, 100), t(22, 30), t(22, 50), t(23, 10), t(23, 20, 2, 100),
        t(23, 30), t(0, 2; day = 14)]
    @test isequal(b.bid, [missing, 0.10, missing, 0.11, missing, 0.12, missing, 0.20])
    @test isequal(b.ask, [missing, missing, missing, 0.15, missing, 0.13, missing, missing])

    # A YES bid of 0.60 crosses the 0.55 ask implied by a NO bid of 0.45 -
    x = DateTime(2026, 12, 13, 22)
    crossed = [KalshiTools.BookMessage(x, x, 1, "KXZ-9", true, :none, 0, 0, [(6000, 100)], [(4500, 100)])]
    empty_trades = raw.trades[1:0, :]
    _, crossed_gaps, _ = KalshiTools._replay(crossed, empty_trades, Dict{String,Any}[])
    @test crossed_gaps.cause == ["inconsistent"]
    @test crossed_gaps.market == ["KXZ-9"]
end

@testset "connection boundaries and missing messages" begin

    # A repeated sequence number on one connection invalidates all active books -
    raw = KalshiTools._readrecording(joinpath(FIXTURES, "recording"))
    a, b = raw.stream[1:2]
    t = b.time + Second(1)
    reset = KalshiTools.BookMessage(t, t, 1, a.market, true, :none, 0, 0, a.yes, a.no)
    tape = raw.trades[1:0, :]
    _, loss, _ = KalshiTools._replay([a, b, reset], tape, [])
    @test loss.cause == ["sequence gap", "sequence gap"]
    @test isequal(loss.to, [t, missing])

    # A logged trade gap remains visible even when the next trade never arrives -
    event = Dict("event"=>"sequence_gap", "channel"=>"trade", "time"=>string(t))
    _, loss, _ = KalshiTools._replay([a, b], tape, [event])
    @test only(loss.cause) == "trade gap"
    @test ismissing(only(loss.to))

    # A logged trade jump and the next observed sequence jump give one interval -
    tape = raw.trades[[2, 3], :]
    event["time"] = string(tape.time[2])
    _, loss, _ = KalshiTools._replay([a, b], tape, [event])
    @test only(loss.from) == tape.time[1]
    @test only(loss.to) == tape.time[2]

    # A hard stop can follow a trade with no closing event -
    _, loss, _ = KalshiTools._replay([a, b], raw.trades[1:1, :], raw.events[[1, 7]])
    @test loss.from[3:4] == fill(raw.trades.time[1], 2)
    @test loss.cause[3:4] == fill("stopped", 2)

    # A locked snapshot cannot restore a book after a failed write -
    failure = Dict("event"=>"write_failed", "time"=>string(t))
    bad = KalshiTools.BookMessage(t, t, 3, a.market, true, :none, 0, 0, [(4500, 100)], [(5500, 100)])
    _, loss, _ = KalshiTools._replay([a, b, bad], raw.trades[1:0, :], [failure])
    @test loss.cause == fill("write failed", 2)
    @test all(ismissing, loss.to)
end

@testset "recorder clock leads the exchange" begin

    # Simulate a new snapshot sent just before the recorder wrote the local event -
    raw = KalshiTools._readrecording(joinpath(FIXTURES, "recording"))
    a = first(raw.stream)
    time = a.time + Minute(1)
    snapshot = KalshiTools.BookMessage(time, time + Millisecond(5), 3, a.market,
        true, :none, 0, 0, a.yes, a.no)
    event = Dict("event"=>"sequence_gap", "channel"=>"orderbook_delta", "time"=>string(time + Millisecond(2)))
    tops, loss, _ = KalshiTools._replay([a, snapshot], raw.trades[1:0, :], [event])

    # The blank quote must never reappear after the snapshot restored the book -
    @test only(loss.from) == only(loss.to) == time
    @test tops.time == [a.time, time, time]
    @test isequal(tops.bid, [0.42, missing, 0.42])
end

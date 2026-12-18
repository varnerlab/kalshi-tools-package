@testset "trade prices against earlier quotes" begin

    # Compare each execution with its own ticker, including gaps and empty sides -
    r = load(KalshiRecording, joinpath(FIXTURES, "recording"))
    tape = trades(r; quotes=true)
    @test tape.location == ["at bid", "no quote", "one side"]
    @test isequal(tape.bid, [0.43, missing, 0.41])
    @test isequal(tape.ask, [0.45, missing, missing])
    @test !any(tape.tied)
    @test isequal(trades(r), tape[:, names(trades(r))])

    # The first trade in a window needs the quote prevailing before the window -
    time = tape.time[1]
    one = trades(r; market="KXA-1", from=time, to=time, quotes=true)
    @test only(one.quote_time) == time - Second(30)
    @test only(one.bid) == 0.43
    # Empty comparisons retain the full quote schema -
    empty_tape = trades(r; quotes=true, to=time - Hour(1))
    @test isempty(empty_tape)
    @test names(empty_tape) == names(tape)

    # A download has no best quote history -
    d = load(KalshiDownload, joinpath(FIXTURES, "download"))
    @test_throws "requires a KalshiRecording" trades(d; quotes=true)

    # Leave the trade order intact with tied timestamps and out-of-order observations -
    quotes = DataFrame(market=fill("A", 4), time=time .+ Millisecond.([2, 0, 0, 2]),
        bid=[0.40, 0.41, 0.42, 0.45], ask=[0.50, 0.51, 0.52, 0.55])
    sample = DataFrame(market=fill("A", 7), time=time .+ Millisecond.([2, 1, 0, 1, 1, 1, 3]),
        yes_price=[0.42, 0.52, 0.41, 0.44, 0.40, 0.53, 0.45])
    KalshiTools._quotes!(sample, quotes)
    @test sample.tied == [true, false, true, false, false, false, false]
    @test sample.location == ["at bid", "at ask", "no quote", "inside", "below bid", "above ask", "at bid"]
    @test ismissing(sample.quote_time[3])
    @test sample.quote_time[1] == time
    @test quotes.bid == [0.40, 0.41, 0.42, 0.45]
end

@testset "reading" begin

    # Verify both clocks and all messages in the fixture -
    path = recording_fixture()
    raw = @test_logs (:warn, r"skipped line 4 of .*multi-2026-12-14T00.jsonl") KalshiTools._readrecording(path)
    @test raw.skipped == 1
    @test length(raw.stream) == 19
    @test count(m -> m.snapshot, raw.stream) == 8
    @test raw.stream[1].yes == [(4000, 1000), (4200, 550)]
    @test raw.stream[1].no == [(5500, 700), (5000, 300)]
    @test raw.stream[2].no == Tuple{Int,Int}[]
    @test raw.stream[3].side == :yes && raw.stream[3].price == 4300 && raw.stream[3].change == 225
    @test raw.stream[1].time == DateTime(2026, 12, 13, 22, 0, 2)
    @test raw.stream[1].recv == DateTime(2026, 12, 13, 22, 0, 2, 10)

    # the part2 file comes after the first file of its hour -
    @test raw.stream[12].time == DateTime(2026, 12, 13, 23, 0, 30)
    @test raw.stream[13].time == DateTime(2026, 12, 13, 23, 20, 2)

    @test raw.trades.id == ["a1", "b1", "a2"]
    @test raw.trades.count == [2.25, 1.0, 1.0]
    @test raw.trades.yes_price == [0.43, 0.10, 0.41]
    @test raw.trades.no_price == [0.57, 0.90, 0.59]
    @test raw.trades.taker == ["no", "yes", "yes"]
    @test raw.trades.seq == [1, 1, 3]
    @test raw.trades.time[1] == DateTime(2026, 12, 13, 22, 1, 30)
    @test length(raw.events) == 9
    @test raw.heartbeat["counters"]["messages_orderbook_delta"] == 11
end

@testset "partial recorder input" begin

    # Use one hour without a heartbeat and verify the empty-folder diagnostic -
    path = mktempdir()
    mkdir(joinpath(path, "data"))
    write(joinpath(path, "events.jsonl"), "")
    file = joinpath(path, "data", "example-2026-12-13T22.jsonl")
    write(file, "")
    @test_throws "hold no messages" load(KalshiRecording, path)

    # Keep the snapshot after a malformed message and ignore unrelated subscriptions -
    firstline = readline(joinpath(FIXTURES, "recording", "data", "multi-2026-12-13T22.jsonl"))
    write(file, """{"type":"trade"}
    {"type":"ticker"}
    $firstline
    """)
    data = @test_logs (:warn, r"skipped line 1") load(KalshiRecording, path)
    @test data.counts["skipped"] == 1
    @test data.counts["snapshots"] == 1
    @test occursin("no heartbeat.json", sprint(show, MIME"text/plain"(), data))
end

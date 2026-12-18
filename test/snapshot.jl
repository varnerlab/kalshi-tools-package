@testset "snapshot" begin

    # Reconstruct the resting levels after the fractional changes -
    r = @test_logs (:warn,) match_mode = :any load(KalshiRecording, recording_fixture())
    t(h, m, s = 0, ms = 0; day = 13) = DateTime(2026, 12, day, h, m, s, ms)

    s = snapshot(r, "KXA-1", t(22, 5))
    @test s.side == ["yes", "yes", "no"]
    @test s.price == [0.42, 0.40, 0.50]
    @test s.size == [5.5, 10.3, 3.0]
    @test s.yes_price == [0.42, 0.40, 0.50]

    # The recovery time is usable and one millisecond earlier is inside the gap -
    fresh = snapshot(r, "KXA-1", t(22, 30, 2))
    @test fresh.side == ["yes", "no"]
    @test fresh.yes_price == [0.41, 0.44]
    @test_throws "falls in a gap of KXA-1 (disconnected)" snapshot(r, "KXA-1", t(22, 30, 1, 999))

    # An empty snapshot establishes a valid book with zero levels -
    @test nrow(snapshot(r, "KXB-2", t(23, 50))) == 0

    @test_throws "outside the recording" snapshot(r, "KXA-1", t(21, 0))
    @test_throws "markets(x) lists the markets" snapshot(r, "KXA-9", t(22, 5))
    @test_throws "(inconsistent)" snapshot(r, "KXA-1", t(0, 1, 30; day = 14))
end

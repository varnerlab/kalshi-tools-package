@testset "numbers" begin

    # Check exact prices and signed quantities -
    @test KalshiTools._price("0.2900") == 2900
    @test KalshiTools._price("1.0000") == 10000
    @test KalshiTools._price("0.45") == 4500
    @test KalshiTools._size("15.23") == 1523
    @test KalshiTools._size("-20.00") == -2000
    @test KalshiTools._size("30154.38") == 3015438
    @test KalshiTools._size("1") == 100
    @test_throws ArgumentError KalshiTools._price("0.12345")
    @test_throws ArgumentError KalshiTools._size("1.005")
    @test_throws ArgumentError KalshiTools._size("abc")

    # Check that 10.00 + 3 × 0.10 gives exactly 10.30 contracts -
    total = KalshiTools._size("10.00")
    for k in 1:3

        # Add ten hundredths of a contract -
        total = total + KalshiTools._size("0.10")
    end
    @test KalshiTools._contracts(total) == 10.3
    @test KalshiTools._dollars(4200) == 0.42

    # Compare Unix milliseconds with ISO timestamps of varying precision -
    @test KalshiTools._mstime(1797199515652) == DateTime(2026, 12, 13, 22, 5, 15, 652)
    @test KalshiTools._isotime("2026-12-13T22:00:00") == DateTime(2026, 12, 13, 22)
    @test KalshiTools._isotime("2026-12-13T22:05:15.874") == DateTime(2026, 12, 13, 22, 5, 15, 874)
    @test KalshiTools._isotime("2026-12-14T21:22:21.568941Z") == DateTime(2026, 12, 14, 21, 22, 21, 568)
    @test KalshiTools._isotime("2026-10-18T00:00:00Z") == DateTime(2026, 10, 18)
end

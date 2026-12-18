# Only an explicit opt-in enables the read-only requests -
if get(ENV, "KALSHITOOLS_NETWORK", "") == "1"

    @testset "Kalshi API" begin

        # Load the SDK configuration and download a settled Oracle market -
        client = KalshiSDK.load_client(ENV["KALSHITOOLS_CONFIG"])
        path = mktempdir()
        ticker = "KXORCLEPS-27Q2-148"
        from = DateTime(2026, 12, 14, 20, 30)
        to = from + Hour(1)
        d = download(KalshiDownload, path; client, markets=[ticker], from, to)
        info = JSON.parsefile(joinpath(path, "download.json"))
        @test info["tickers"] == markets(d) == [ticker]
        @test info["period_interval"] == 1
        @test !isempty(trades(d))
        @test_throws "a download never overwrites" download(KalshiDownload, path;
            client, markets=[ticker], from, to)

        # Check every observed period against the requested time bounds -
        rows = JSON.parsefile(joinpath(path, "candles", ticker * ".json"))["candlesticks"]
        @test !isempty(rows)
        for row in rows
            @test from <= unix2datetime(row["end_period_ts"]) <= to
            @test haskey(row, "volume_fp")
        end

        # Check the last half hour of an archived market -
        model = KalshiSDK.build(KalshiSDK.MyKalshiGetHistoricalMarketsEndpointModel,
            (limit=1, mve_filter="exclude"))
        page = KalshiSDK.api(client, model; handler=KalshiTools._raw, max_pages=1)
        market = only(page["markets"])
        closed = KalshiTools._isotime(market["close_time"])
        path = mktempdir()
        old = download(KalshiDownload, path; client, markets=[market["ticker"]],
            from=closed - Minute(30), to=closed)
        rows = JSON.parsefile(joinpath(path, "candles", market["ticker"] * ".json"))["candlesticks"]
        @test markets(old) == [market["ticker"]]
        @test length(rows) == old.observed
        for row in rows
            @test haskey(row, "volume_fp") && haskey(row, "open_interest_fp")
        end
        println("Historical check found ", length(rows), " candles for ", market["ticker"])
    end
else
    println("Skipped the Kalshi network test. Set KALSHITOOLS_NETWORK=1 to run it.")
end

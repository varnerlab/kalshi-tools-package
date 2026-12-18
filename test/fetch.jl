@testset "download, offline" begin

    # Check inclusive request bounds and historical candle fields -
    @test KalshiTools._chunks(0, 100, 1) == [(0, 100)]
    @test KalshiTools._chunks(0, 1_000_000, 1) ==
        [(0, 239999), (240000, 479999), (480000, 719999), (720000, 959999), (960000, 1000000)]
    @test KalshiTools._chunks(0, 1_000_000, 60) == [(0, 1_000_000)]

    old = JSON.parse("""{"open_interest":"8.00","price":{"mean":null,"high":null,"open":null,"previous":"0.0100","low":null,"close":null},"volume":"0.00","end_period_ts":1792281120,"yes_ask":{"high":"0.0100","open":"0.0100","low":"0.0100","close":"0.0100"},"yes_bid":{"high":"0.0000","open":"0.0000","low":"0.0000","close":"0.0000"}}""")
    new = KalshiTools._regular(old)
    @test new["open_interest_fp"] == "8.00"
    @test new["volume_fp"] == "0.00"
    @test new["end_period_ts"] == 1792281120
    @test new["price"] == Dict("previous_dollars" => "0.0100")
    @test new["yes_ask"]["close_dollars"] == "0.0100"
    @test new["yes_bid"]["open_dollars"] == "0.0000"

    key = tempname() * ".pem"
    write(key, "not a key")
    client = KalshiSDK.KalshiClient(KalshiSDK.KALSHI_DEMO_BASE_URL, KalshiSDK.KALSHI_DEMO_STREAM_URL,
        "test-key-id", key, :ed25519)
    from = DateTime(2026, 12, 14, 20, 30)
    to = DateTime(2026, 12, 14, 21, 30)
    full = mktempdir()
    write(joinpath(full, "note.txt"), "keep me")
    @test_throws "a download never overwrites" download(KalshiDownload, full; client = client,
        markets = ["KXORCLEPS-27Q2-148"], from = from, to = to)
    @test read(joinpath(full, "note.txt"), String) == "keep me"
    @test_throws "1, 60, or 1440" download(KalshiDownload, mktempdir(); client = client,
        markets = ["KXORCLEPS-27Q2-148"], from = from, to = to, minutes = 5)
    @test_throws "from must be before to" download(KalshiDownload, mktempdir(); client = client,
        markets = ["KXORCLEPS-27Q2-148"], from = to, to = from)
end

"""Supply fixed exchange responses and retain every model for inspection."""
struct TestClient
    base_url::String
    requests::Vector{Any}
end

"""Return fixture responses for read-only SDK models, including overlapping trades."""
function KalshiTools._request(client::TestClient, model)

    # Give market settlement and trade creation different cutoff times -
    push!(client.requests, model)
    if model isa KalshiSDK.MyKalshiGetHistoricalCutoffEndpointModel
        return Dict("market_settled_ts"=>"2026-12-12T00:00:00Z", "trades_created_ts"=>"2026-12-13T22:02:00Z")
    elseif model isa KalshiSDK.MyKalshiGetMarketEndpointModel

        # Exercise a failed second market, an archived lookup and a recent event -
        if model.ticker == "FAIL"
            error("simulated interruption")
        elseif model.ticker == "ARCHIVE"
            throw(KalshiSDK.KalshiError(404, nothing, "archived", ""))
        elseif model.ticker == "SETTLED"
            return Dict("market"=>Dict("settlement_ts"=>"2026-12-11T00:00:00Z"))
        end
        return Dict("market"=>Dict("event_ticker"=>"KXC", "settlement_ts"=>nothing))
    elseif model isa KalshiSDK.MyKalshiGetHistoricalMarketEndpointModel
        return Dict("market"=>Dict("ticker"=>model.ticker))
    elseif model isa KalshiSDK.MyKalshiGetEventEndpointModel
        return Dict("event"=>Dict("series_ticker"=>"KX"))
    elseif model isa KalshiSDK.MyKalshiGetMarketCandlesticksEndpointModel
        return JSON.parsefile(joinpath(FIXTURES, "download", "candles", "KXC-3.json"))
    elseif model isa KalshiSDK.MyKalshiGetMarketCandlesticksHistoricalEndpointModel
        bar = Dict("end_period_ts"=>1797199260, "price"=>Dict(), "volume"=>"0.00",
            "open_interest"=>"3.00", "yes_bid"=>Dict("close"=>"0.40"), "yes_ask"=>Dict("close"=>"0.45"))
        return Dict("candlesticks"=>[bar, bar])
    elseif model isa Union{KalshiSDK.MyKalshiGetTradesHistoricalEndpointModel,KalshiSDK.MyKalshiGetTradesEndpointModel}

        # Return the same IDs on both endpoints to test deduplication -
        if model.ticker == "KXC-3"
            return JSON.parsefile(joinpath(FIXTURES, "download", "trades", "KXC-3.json"))
        end
        return Dict("cursor"=>"", "trades"=>[])
    end
    error("unexpected request $(typeof(model))")
end

@testset "download routing and publication" begin

    # Reject unsafe file names before any filesystem or network changes -
    client = TestClient("https://example.invalid", Any[])
    from = DateTime(2026, 12, 13, 22)
    to = from + Minute(5)
    path = joinpath(mktempdir(), "data")
    for tickers in (String[], ["../../x"], ["KXC-3", "kxc-3"], ["a/b"])
        @test_throws ArgumentError KalshiTools._download(path, client, tickers, from, to, 1)
    end
    @test !ispath(path) && isempty(client.requests)

    # Verify the route, exact UTC bounds and overlap across the cutoff -
    d = KalshiTools._download(path, client, ["KXC-3"], from, to, 1)
    @test trades(d).id == ["t1", "t2"]
    @test client.requests[4].series_ticker == "KX"
    @test client.requests[5] isa KalshiSDK.MyKalshiGetTradesHistoricalEndpointModel
    @test client.requests[6] isa KalshiSDK.MyKalshiGetTradesEndpointModel
    @test client.requests[5].max_ts == client.requests[6].min_ts == 1797199320
    @test isequal(candles(d), candles(load(KalshiDownload, path)))

    # Both a missing regular market and an old settlement use historical candles -
    old = KalshiTools._download(mktempdir(), client, ["ARCHIVE", "SETTLED"], from, to, 1)
    @test old.observed == 2
    @test candles(old).ask_close == [0.45, 0.45]

    # Preserve completed market files after a failure and refuse a retry in place -
    incomplete = mktempdir()
    @test_throws "simulated interruption" KalshiTools._download(incomplete, client, ["KXC-3","FAIL"], from, to, 1)
    @test !isfile(joinpath(incomplete, "download.json"))
    @test isfile(joinpath(incomplete, "trades", "KXC-3.json"))
    @test_throws "unfinished download" load(KalshiDownload, incomplete)
    @test_throws "never overwrites" KalshiTools._download(incomplete, client, ["KXC-3"], from, to, 1)
end

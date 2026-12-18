# KalshiTools.jl

KalshiTools reads KalshiSDK recordings and downloads market data from Kalshi.
Use a recording to reconstruct the orders resting at each price, follow the best
quotes, and check when the recorder lost data. Use a download to examine trades
and candlesticks, the price and volume summaries for successive time periods.

The package reads each folder into memory. KalshiSDK handles recording.
KalshiTools makes only read requests to the exchange. Order placement, simulated
fills and plotting are outside the package.

KalshiTools is an unofficial package. Kalshi did not write it, and does not endorse or
support it. The source code is at
[github.com/varnerlab/kalshi-tools-package](https://github.com/varnerlab/kalshi-tools-package).

The Guide page shows how to read a recording, find its gaps, download market data and
compare candlesticks. The Reference page documents each exported type and method, and the
Internals page documents the functions the package uses internally.

## Install

Use Julia 1.11 or later and put `gzip` on your search path. KalshiTools depends on
[KalshiSDK](https://github.com/varnerlab/kalshi-sdk), which is not in Julia's General
registry, so add KalshiSDK first and then KalshiTools.

```julia
# Add both packages from their GitHub repositories -
using Pkg  # Julia package manager
Pkg.add(url="https://github.com/varnerlab/kalshi-sdk.git")
Pkg.add(url="https://github.com/varnerlab/kalshi-tools-package.git")
```

To work on KalshiTools itself, clone its repository and install the dependencies
listed in [Project.toml](https://github.com/varnerlab/kalshi-tools-package/blob/main/Project.toml) from the repository folder.

```sh
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

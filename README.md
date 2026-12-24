# Groat

[![Build](https://github.com/JayPrIO/groat-app/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/JayPrIO/groat-app/actions/workflows/build.yml) [![CodeQL](https://github.com/JayPrIO/groat-app/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/JayPrIO/groat-app/actions/workflows/codeql.yml)

A native macOS market terminal in Swift: markets, charts, BTC order flow and signals, a paper trading bot, an S&P 500 scanner, a strategy lab, company research, a stock screener, QuantConnect backtests and AI-written stock reports. No login. It cannot place real orders.

**[Download](https://github.com/JayPrIO/groat-app/releases)** for Apple Silicon Macs with macOS 15 or later. macOS will probably block the first launch: open System Settings, Privacy & Security, and click Open Anyway.

## Build

    Packaging/helpers.sh     # once: fetches Ollama and builds QuantConnect's LEAN into build/
    ./package.sh             # makes dist/Groat.app and the .dmg in dist/

Needs an Apple Silicon Mac, macOS 15 or later, and the Xcode Command Line Tools. Full Xcode is not needed.

To share it without security warnings, join the Apple Developer Program, then:

    xcrun notarytool store-credentials groat
    SIGN_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=groat ./package.sh

## Layout

| Folder | What |
|---|---|
| `Sources/GroatCore` | Data feeds, indicators, engines. No interface code |
| `Sources/Groat` | The app |
| `Sources/groattest` | Checks against saved results from the original Python tools |
| `Engine` | Strategies for QuantConnect's LEAN, in C# |
| `Resources` | Bundled data: forecast weights, scanner model, stock lists, map |

## Test

    swift build -c release --product groattest && .build/release/groattest      # offline
    .build/release/groattest live                                              # every data feed
    .build/release/groattest report gemma4:12b NVDA                            # a real AI report
    .build/release/groattest lean                                              # three backtest studies

## Branches and versions

Every branch is compiled, tested and analysed. These also publish an installer to Releases:

| Push to | Version | Kind |
|---|---|---|
| tag `1.2.3` on `main` | `1.2.3` | stable |
| `main` | `1.2.3-beta.N` | pre-release |
| `release` or `release/*` | `1.2.3-release.N` | pre-release |
| `canary` | `1.2.3-canary.N` | pre-release |
| any other branch | none | no build |

`1.2.3` is the next version. It comes from the `VERSION` file, or is one patch above the newest stable tag if that is higher. Raise `VERSION` for a new minor or major version. To release a stable version:

    git checkout main && git pull
    git tag 1.0.0 && git push origin 1.0.0

Run the same checks locally with `scripts/analyze.sh` and `scripts/version-test.sh`.

## Data and licences

Prices are fetched by each user's own Mac from Yahoo Finance's unofficial feeds and public exchange APIs, under each source's terms. That suits personal use, not a commercial product.

Copyright (c) 2026 Jay Prajapati. Groat is source available, not open source: under the [PolyForm Strict License with extra permissions](LICENSE), you may use it for noncommercial purposes and make separate extensions for it, but not change it or share copies. Bundled parts keep their own licences, in `Licenses/`: QuantConnect LEAN (Apache-2.0), Ollama, .NET, Kronos, FinanceDatabase (all MIT). Formulas follow Microsoft Qlib and smart-money-concepts (both MIT). Not connected with Bloomberg L.P.

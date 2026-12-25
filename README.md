<div align="center">

# Groat Terminal

**G**raphs, **R**esearch, **O**rder-flow & **A**nalytics **T**erminal

**A market terminal for your Mac, named after an old English silver coin.**

Markets, charts, Bitcoin order flow, stock research, backtests and AI-written reports in one native app.<br>
No account. No tracking. No real orders.

[![Release](https://img.shields.io/github/v/release/JayPrIO/groat-app?include_prereleases&label=release&color=e2b07a)](https://github.com/JayPrIO/groat-app/releases)
[![Build](https://github.com/JayPrIO/groat-app/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/JayPrIO/groat-app/actions/workflows/build.yml)
[![CodeQL](https://github.com/JayPrIO/groat-app/actions/workflows/codeql.yml/badge.svg?branch=main)](https://github.com/JayPrIO/groat-app/actions/workflows/codeql.yml)

**[Download](https://github.com/JayPrIO/groat-app/releases)** · **[Documentation](https://groat.docs.jaypr.io/)** · **[Report a problem](https://github.com/JayPrIO/groat-app/issues)**

<img src=".github/images/dashboard.png" alt="A dashboard of widgets: a watchlist, a price chart, a quote, price alerts, news, world indices and the day's movers" width="100%">

</div>

## Install

You need an Apple Silicon Mac with macOS 15 or later.

```sh
brew install --cask jayprio/groat/groat@beta
```

Or download the `.dmg` from the [releases page](https://github.com/JayPrIO/groat-app/releases) and drag Groat to Applications.

> [!NOTE]
> macOS will probably block the first launch, because the app is not registered with Apple. Open **System Settings > Privacy & Security** and click **Open Anyway**. You only do this once.

Then press `⌘K` and type `NVDA GP` for a chart, `NVDA OMON` for its options, `NVDA ALRT 130` for a price alert, or `FLOW` for the order book.

## What is inside

| | Tool | What it does |
|---|---|---|
| **Markets** | Dashboard | Your own pages, built from 47 widgets you can move, resize and link to a ticker |
| | Markets | World indices, your stocks, crypto, rates and currencies, with news and a map |
| | Charts | Two years of daily candles for any ticker Yahoo Finance knows |
| **Crypto** | Order flow | Bitcoin's order book as a heatmap, large orders, funding and liquidations |
| | Signals | Three indicators and a score, next to how often they have been right |
| | Paper bot | A dip-buying bot with $5,000 of pretend money |
| **Stocks** | Scanner | A daily machine-learning ranking of the S&P 500 |
| | Strategy lab | Automatic trendlines and patterns, and a breakout test on unseen data |
| | Research | Financials, margins, cash flow and valuation for US companies |
| | Screener | Filters over about 4,700 US stocks, and a map of the S&P 500 |
| **Studies** | Backtests | Three Bitcoin strategies in QuantConnect's LEAN engine, on your Mac |
| | Reports | Stock reports written by an AI model you choose |
| **Anywhere** | Price alerts | A notification when a price reaches your level, while Groat is running |

### Widgets

Everything on a dashboard can follow one ticker: click a row in a watchlist, and the chart, news and financials change with it. Three colours let you follow three tickers at once.

- **One ticker:** quote, chart, description, news, financials, earnings, analyst ratings, dividends, options chain, holders, fund holdings, peers, technicals, seasonality, volatility, risk, order book and trades
- **Lists and markets:** watchlist, comparison, correlation, movers, sectors, market map, world map, indices, currencies, yield curve, commodities and crypto
- **Calendars:** economic releases, company earnings and new listings
- **Bitcoin:** forecast, order book heatmap, funding, liquidations, signals and the paper bot
- **Yours:** portfolio, price alerts, alert log, AI reports, scanner, notes, market hours and a converter

<table>
  <tr>
    <td width="50%"><img src=".github/images/flow-hour.png" alt="Bitcoin candles with unusual hours marked, above a pane of buying minus selling"><br><b>Order flow.</b> Which hours were unusual, and why</td>
    <td width="50%"><img src=".github/images/screener.png" alt="A map of S&P 500 companies, sized by market value and coloured by today's change"><br><b>Screener.</b> The S&P 500 at a glance</td>
  </tr>
  <tr>
    <td><img src=".github/images/research-nvda.png" alt="Nvidia's price, valuation and annual financials"><br><b>Research.</b> Price, valuation and annual figures</td>
    <td><img src=".github/images/backtests.png" alt="A backtest study comparing a strategy with holding Bitcoin, including six unseen months"><br><b>Backtests.</b> Judged on months the strategy never saw</td>
  </tr>
</table>

## Why it is different

**It shows its own record.** Most of the signals in this app have no proven edge, and it says so. The stock scanner made 3.8% a year before costs in testing and lost 27.2% after them, while the average S&P 500 stock made 20.1%. That result is printed at the top of the scanner's page. [Read the evidence](https://groat.docs.jaypr.io/methods/evidence/).

**It checks its AI.** The app collects the facts, and the model writes from them. A sentence is removed if it cites no source or contains a number that is not in its sources. You can see everything that was cut, and why.

**It stays on your Mac.** There is no server behind it. Your Mac asks each data source directly, API keys stay in the Keychain, and local AI models run without sending your reports anywhere. Cloud models are optional.

**It cannot trade.** There is no code to place an order, and it never asks for exchange keys.

## How it is made

Groat is made by [Jay Prajapati](https://github.com/KaiHiwatari8) and Claude, Anthropic's AI model.

**Jay** is a software engineer who builds backend and cloud systems in financial services. He chose what to build and set the rules it follows: paper trading only, no accounts, and AI that can run on your own Mac.

**Claude** wrote most of the code, tests and documentation, working from Jay's direction. It is credited as co-author in the commits.

You do not have to take either of us on trust:

- Every change to the app is compiled, tested and analysed before it is released.
- The main calculations are checked against saved results from the Python tools they are based on.
- Each release is installed and started automatically before it is published.
- The code is here to read, and the app [shows where its own signals fail](https://groat.docs.jaypr.io/methods/evidence/).

Groat is a personal project. It is not connected with or endorsed by Jay's employer.

## Data

Prices, filings and headlines come from Yahoo Finance, Kraken, OKX, Gate, Deribit, Hyperliquid, the SEC and public news feeds. Some stock prices are up to 15 minutes late. Free keys for Finnhub and FRED are optional. See [every source](https://groat.docs.jaypr.io/data/sources/) and [how fresh each number is](https://groat.docs.jaypr.io/data/freshness/).

Yahoo's feeds are unofficial and meant for personal use, so they can change or stop without notice.

## Build it yourself

You need the Xcode Command Line Tools. Full Xcode is not needed.

```sh
Packaging/helpers.sh   # once: fetches Ollama and builds QuantConnect's LEAN into build/
./package.sh           # makes the app and a .dmg in dist/
```

<details>
<summary><b>Layout</b></summary>

| Folder | What |
|---|---|
| `Sources/GroatCore` | Data feeds, indicators, engines. No interface code |
| `Sources/Groat` | The app |
| `Sources/groattest` | Checks against saved results from the original Python tools |
| `Engine` | Strategies for QuantConnect's LEAN, in C# |
| `Resources` | Bundled data: forecast weights, scanner model, stock lists, map |

</details>

<details>
<summary><b>Tests</b></summary>

```sh
swift build -c release --product groattest && .build/release/groattest   # offline
.build/release/groattest live                                           # every data feed
.build/release/groattest report gemma4:12b NVDA                         # a real AI report
.build/release/groattest lean                                           # three backtest studies
scripts/analyze.sh                                                      # static analysis
scripts/version-test.sh                                                 # version rules
```

</details>

<details>
<summary><b>Branches and versions</b></summary>

Every branch is analysed, and compiled and tested if it changes the app or how it is built. These also publish an installer to Releases:

| Push to | Version | Kind |
|---|---|---|
| tag `1.2.3` on `main` | `1.2.3` | stable |
| `main` | `1.2.3-beta.N` | pre-release |
| `release` or `release/*` | `1.2.3-release.N` | pre-release |
| `canary` | `1.2.3-canary.N` | pre-release |
| any other branch | none | no build |

A push to a branch publishes nothing if only this README, other top-level Markdown files, `.github` or `scripts` changed since the last version, because the app would be the same. If only text or pictures changed, the Mac build is skipped too.

`1.2.3` is the next version. It comes from the `VERSION` file, or is one patch above the newest stable tag if that is higher. Raise `VERSION` for a new minor or major version. To release a stable version:

```sh
git checkout main && git pull
git tag 1.0.0 && git push origin 1.0.0
```

</details>

<details>
<summary><b>Signing</b></summary>

To share a build without security warnings, join the Apple Developer Program, then:

```sh
xcrun notarytool store-credentials groat
SIGN_ID="Developer ID Application: Your Name (TEAMID)" NOTARY_PROFILE=groat ./package.sh
```

</details>

## Licence

Copyright © 2026 Jay Prajapati. Groat Terminal is source available, not open source. Under the [PolyForm Strict License with extra permissions](LICENSE), you may:

- use it for noncommercial purposes, including following your own investments
- read the code and build your own copy from it
- make and share separate extensions that contain none of its code

You may not change it, share copies, or use it in a business without a separate licence.

Bundled parts keep their own licences, in [`Licenses`](Licenses): QuantConnect LEAN (Apache 2.0), and Ollama, .NET, Kronos and FinanceDatabase (MIT). The libraries that come with LEAN are listed in [`LEAN-Libraries.txt`](Licenses/LEAN-Libraries.txt). Some formulas follow Microsoft Qlib and smart-money-concepts (both MIT).

---

<sub>Nothing in Groat is financial advice. Not connected with Bloomberg L.P. or with any exchange, company or data source named here.</sub>

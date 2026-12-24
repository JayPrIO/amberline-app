// Backtest strategies for QuantConnect's LEAN engine (Apache-2.0). Hourly crypto, 0.1% fee per order, 1% of the account at risk per trade.
using System;
using QuantConnect;
using QuantConnect.Algorithm;
using QuantConnect.Data;
using QuantConnect.Indicators;
using QuantConnect.Orders;
using QuantConnect.Orders.Fees;
using QuantConnect.Securities;

namespace Groat
{
    public class PercentFee : FeeModel
    {
        public override OrderFee GetOrderFee(OrderFeeParameters p) => new OrderFee(new CashAmount(Math.Abs(p.Order.Quantity) * p.Security.Price * 0.001m, "USDT"));
    }

    public class GroatStrategy : QCAlgorithm
    {
        private Symbol _s; private string _kind; private decimal _mult; private OrderTicket _stop; private bool? _above;
        private ExponentialMovingAverage _fast, _slow; private AverageTrueRange _atr; private RelativeStrengthIndex _rsi; private Maximum _high; private Minimum _low; private decimal _hh, _ll, _r = 50, fastLevel, slowLevel;

        private int I(string k, int d) => int.TryParse(GetParameter(k), out var v) ? v : d;
        public override void Initialize()
        {
            var g = System.Globalization.CultureInfo.InvariantCulture;
            SetStartDate(DateTime.ParseExact(GetParameter("start"), "yyyy-MM-dd", g)); SetEndDate(DateTime.ParseExact(GetParameter("end"), "yyyy-MM-dd", g));
            SetAccountCurrency("USDT"); SetCash(10000);
            var c = AddCrypto(GetParameter("pair") ?? "BTCUSDT", Resolution.Hour, Market.Binance); // candles come from OKX; the engine needs a market it knows
            c.SetFeeModel(new PercentFee()); _s = c.Symbol; SetBenchmark(_s);
            _kind = GetParameter("kind") ?? "ema"; _mult = decimal.Parse(GetParameter("stop") ?? "2", g); int fast = I("fast", 20), slow = I("slow", 50);
            fastLevel = fast; slowLevel = slow; _fast = EMA(_s, fast); _slow = EMA(_s, slow); _atr = ATR(_s, 14); _rsi = RSI(_s, 14); _high = MAX(_s, slow, Resolution.Hour, Field.High); _low = MIN(_s, fast, Resolution.Hour, Field.Low);
            SetWarmUp(slow * 3);
        }

        public override void OnData(Slice data)
        {
            if (!data.Bars.TryGetValue(_s, out var bar)) return;
            bool enter, leave; var above = _fast > _slow; var close = bar.Close;
            if (_kind == "breakout") { enter = _hh > 0 && close > _hh; leave = _ll > 0 && close < _ll; }                 // above the highest high of `slow` hours; out below the lowest low of `fast`
            else if (_kind == "dip") { enter = _r < fastLevel && _rsi >= fastLevel; leave = _rsi > slowLevel; }           // RSI climbs back above `fast`; out above `slow`
            else { enter = _above == false && above; leave = !above; }                                                    // fast average crosses above slow
            _above = above; _hh = _high; _ll = _low; _r = _rsi;
            if (IsWarmingUp) return;
            var gap = _mult * _atr; var held = Portfolio[_s].Quantity;
            if (held > 0)
            {
                if (leave) { Liquidate(_s); _stop = null; }
                else if (_stop != null && close - gap > _stop.Get(OrderField.StopPrice)) _stop.Update(new UpdateOrderFields { StopPrice = Math.Round(close - gap, 2) });
            }
            else if (enter && gap > 0)
            {
                var value = Portfolio.TotalPortfolioValue; var size = Math.Floor(Math.Min(value * 0.01m / gap, value * 0.98m / close) * 100000m) / 100000m;
                if (size <= 0) return;
                MarketOrder(_s, size); held = Math.Floor(Portfolio[_s].Quantity * 100000m) / 100000m;
                _stop = StopMarketOrder(_s, -held, Math.Round(close - gap, 2));
            }
        }
        public override void OnOrderEvent(OrderEvent e) { if (e.Status == OrderStatus.Invalid) Error("INVALID ORDER " + e.Message); }
    }
}

# Three fixed, invented accounts for the analyst evals. Nothing here comes from a real or demo
# account. Their trades are written out in full, so the figures never change. If you change
# anything below, record the cassettes again (see spec/evals/performance_analyst_spec.rb).
module EvalAccounts
  # [closing time, net profit, symbol, side, robot]
  SETS = {
    "profitable" => {
      deposit: [ "2026-01-02 09:00", 5000 ],
      robots: { "a" => "Atlas EURUSD", "b" => "Boreas GBPUSD" },
      trades: [
        [ "2026-01-06 10:00", 120.50, "EURUSD", "buy", "a" ], [ "2026-01-13 14:00", -45.25, "EURUSD", "sell", "a" ],
        [ "2026-01-20 11:00", 98.00, "GBPUSD", "buy", "b" ], [ "2026-01-27 16:00", 61.75, "EURUSD", "buy", "a" ],
        [ "2026-02-03 10:00", -80.00, "GBPUSD", "sell", "b" ], [ "2026-02-10 12:00", 143.30, "EURUSD", "buy", "a" ],
        [ "2026-02-17 15:00", 77.10, "GBPUSD", "buy", "b" ], [ "2026-02-24 09:00", -52.40, "EURUSD", "sell", "a" ],
        [ "2026-03-03 13:00", 210.00, "GBPUSD", "buy", "b" ], [ "2026-03-10 10:00", 64.20, "EURUSD", "buy", "a" ],
        [ "2026-03-17 14:00", -110.60, "GBPUSD", "sell", "b" ], [ "2026-03-24 11:00", 135.90, "EURUSD", "buy", "a" ],
        [ "2026-04-07 10:00", 88.00, "EURUSD", "buy", "a" ], [ "2026-04-14 12:00", 190.75, "GBPUSD", "buy", "b" ],
        [ "2026-04-21 15:00", -35.10, "EURUSD", "sell", "a" ], [ "2026-04-28 09:00", 72.40, "GBPUSD", "buy", "b" ],
        [ "2026-05-05 10:00", 155.00, "EURUSD", "buy", "a" ], [ "2026-05-12 13:00", -67.85, "GBPUSD", "sell", "b" ],
        [ "2026-05-19 11:00", 101.60, "EURUSD", "buy", "a" ], [ "2026-05-26 16:00", 84.20, "GBPUSD", "buy", "b" ]
      ]
    },
    "losing" => {
      deposit: [ "2026-01-02 09:00", 2000 ],
      robots: { "c" => "Cirrus US30", "d" => "Delta XAUUSD" },
      trades: [
        [ "2026-01-08 10:00", 85.00, "US30", "buy", "c" ], [ "2026-01-15 11:00", -140.00, "XAUUSD", "buy", "d" ],
        [ "2026-01-22 14:00", -95.50, "US30", "sell", "c" ], [ "2026-02-05 10:00", -120.25, "XAUUSD", "sell", "d" ],
        [ "2026-02-12 12:00", -210.00, "US30", "buy", "c" ], [ "2026-02-19 15:00", -75.80, "XAUUSD", "buy", "d" ],
        [ "2026-02-26 09:00", -160.40, "US30", "sell", "c" ], [ "2026-03-05 13:00", 60.00, "XAUUSD", "buy", "d" ],
        [ "2026-03-12 10:00", -185.90, "US30", "buy", "c" ], [ "2026-03-19 14:00", -90.10, "XAUUSD", "sell", "d" ],
        [ "2026-04-02 11:00", 130.00, "US30", "buy", "c" ], [ "2026-04-09 16:00", -55.60, "XAUUSD", "buy", "d" ],
        [ "2026-04-16 10:00", -145.30, "US30", "sell", "c" ], [ "2026-04-23 12:00", 40.00, "XAUUSD", "buy", "d" ],
        [ "2026-05-07 09:00", -99.99, "US30", "buy", "c" ], [ "2026-05-14 15:00", -70.00, "XAUUSD", "sell", "d" ]
      ]
    },
    # No losing trade: the profit factor and the average loss are not defined.
    "no_losses" => {
      deposit: [ "2026-02-02 09:00", 1000 ],
      robots: { "e" => "Echo EURUSD" },
      trades: [
        [ "2026-02-09 10:00", 25.00, "EURUSD", "buy", "e" ], [ "2026-02-16 11:00", 40.50, "EURUSD", "buy", "e" ],
        [ "2026-03-02 14:00", 18.75, "EURUSD", "sell", "e" ], [ "2026-03-09 10:00", 33.00, "EURUSD", "buy", "e" ],
        [ "2026-03-16 12:00", 52.25, "EURUSD", "buy", "e" ], [ "2026-03-23 15:00", 21.00, "EURUSD", "sell", "e" ]
      ]
    }
  }.freeze

  def build_eval_account(name)
    set = SETS.fetch(name)
    account = create(:account, name: "Eval #{name}")
    robots = set[:robots].transform_values { |robot_name| create(:robot, account:, name: robot_name) }
    deposit(account, *set[:deposit])
    set[:trades].each { |time, net, symbol, side, robot| closed(account, time, net, symbol:, side:, robot: robots.fetch(robot)) }
    account
  end

  # What the analyst is given for the whole account, built as the app builds it.
  def eval_input(account)
    filter = Metrics::Filter.new(account:)
    Ai::PerformanceInput.new(filter, Metrics::Dashboard.new(filter).call).call
  end
end

RSpec.configure do |config|
  config.include EvalAccounts
end

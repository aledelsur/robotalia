module Ai
  # One cap for the whole app, not per user: the demo login is shared, and so is the
  # budget. Failed calls count too; refused ones don't.
  #
  # The check and the log entry are not atomic, so calls running at the same moment can
  # pass the cap by at most the number already in flight. That is fine at this scale.
  class DailyCap
    def limit
      Ai.config.fetch(:daily_call_cap).to_i
    end

    def used
      AiCall.sent.today.count
    end

    def reached?
      used >= limit
    end
  end
end

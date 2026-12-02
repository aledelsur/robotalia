# Checks an analysis against the figures Claude was given. Used by the evals in spec/evals.
#
# A number is grounded when the same value appears anywhere in the figures. The check works
# on digits only and cannot see the context: it does not catch number words ("four months"),
# a sign that was flipped, or a real figure used for the wrong thing. It does catch the
# usual failures: a number that was calculated, rounded differently or made up.
module GroundingCheck
  NUMBER = /-?\d+(?:\.\d+)?/
  # Words with an underscore are field names from the JSON, such as return_percent.
  FIELD_NAME = /\b[a-z]+(?:_[a-z]+)+\b/

  module_function

  # Every number in the text, as values: "1,780.97" is 1780.97 and "-5.94" is 5.94.
  def numbers_in(text)
    text.to_s.gsub(/(?<=\d),(?=\d{3}(?!\d))/, "").scan(NUMBER).map { BigDecimal(_1).abs }.uniq
  end

  # The numbers in the analysis that are not in the figures.
  def ungrounded(figures, analysis)
    known = numbers_in(figures.is_a?(String) ? figures : JSON.generate(figures))

    texts(analysis).flat_map { numbers_in(_1) }.uniq.reject { |number| known.include?(number) }
  end

  def field_names(analysis)
    texts(analysis).flat_map { _1.scan(FIELD_NAME) }.uniq
  end

  # The summary and every item of every list.
  def texts(analysis)
    [ analysis.fetch("summary"), *analysis.values_at(*Ai::PerformanceAnalyst::LISTS).flatten ]
  end
end

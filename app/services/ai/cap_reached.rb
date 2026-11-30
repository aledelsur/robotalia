module Ai
  class CapReached < StandardError
    def initialize(message = "The daily limit of Claude calls has been reached. Try again tomorrow.")
      super
    end
  end
end

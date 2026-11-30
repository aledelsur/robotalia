# Everything that talks to Claude lives under this namespace.
module Ai
  def self.config
    Rails.application.config_for(:ai)
  end
end

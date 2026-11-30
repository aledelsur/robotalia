# One attempt to call Claude. It holds counts only, never prompts or answers.
class AiCall < ApplicationRecord
  STATUSES = %w[ok error capped].freeze

  validates :feature, :model, presence: true
  validates :status, inclusion: { in: STATUSES }

  # Calls that went to the API, as opposed to the ones the daily cap refused.
  scope :sent, -> { where.not(status: "capped") }
  scope :today, -> { where(created_at: Time.current.all_day) }
end

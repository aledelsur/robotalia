# One question to "Ask Robotalia" and Claude's answer. A conversation is the signed-in session
# plus the account, so visitors who share the demo login never see each other's questions, and
# signing out deletes it.
class ChatExchange < ApplicationRecord
  MAX_QUESTION = 500
  HISTORY = 3

  belongs_to :account
  belongs_to :session

  enum :status, %w[queued processing completed failed].index_by(&:itself), default: "queued", validate: true

  normalizes :question, with: -> { _1.to_s.strip }
  validates :question, presence: true, length: { maximum: MAX_QUESTION }

  scope :in_flight, -> { where(status: %w[queued processing]) }

  # The last few finished exchanges before this one, sent to Claude so follow-ups make sense.
  def history
    self.class.completed.where(session_id:, account_id:).where(id: ...id).order(:id).last(HISTORY)
  end

  def finished?
    completed? || failed?
  end
end

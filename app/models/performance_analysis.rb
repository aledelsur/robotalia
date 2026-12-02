# Claude's reading of one view of an account: its status, what it was given and what it
# answered. An analysis is reused while the figures behind it do not change.
class PerformanceAnalysis < ApplicationRecord
  belongs_to :account

  enum :status, %w[queued processing completed failed].index_by(&:itself), default: "queued", validate: true

  # input is a Ai::PerformanceInput::Result. A queued, running or finished analysis of the
  # same figures is reused; only a failed one is replaced by a new try.
  def self.request(account, input)
    active_for(account, input.digest) ||
      create!(account:, input: input.payload, input_digest: input.digest, filter_params: input.filter_params)
  rescue ActiveRecord::RecordNotUnique
    # A second request for the same figures arrived at the same moment.
    active_for(account, input.digest)
  end

  # The newest analysis of these figures, failed ones included, so the page can say why.
  def self.latest_for(account, input)
    where(account:, input_digest: input.digest).order(:created_at, :id).last
  end

  def self.active_for(account, digest)
    where(account:, input_digest: digest).where.not(status: "failed").order(:id).last
  end
  private_class_method :active_for

  def finished?
    completed? || failed?
  end
end

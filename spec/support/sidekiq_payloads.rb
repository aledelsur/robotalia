module SidekiqPayloads
  # The job Sidekiq would be given for `job_class.perform_later(*args)`, as a hash with the options
  # it will run with (`"retry"` and so on). Nothing is pushed to Redis and nothing runs.
  def sidekiq_payload_for(job_class, *args)
    Sidekiq.testing!(:fake) do
      Sidekiq::Queues.clear_all
      original_adapter = job_class.queue_adapter
      job_class.queue_adapter = :sidekiq
      begin
        job_class.perform_later(*args)
      ensure
        job_class.queue_adapter = original_adapter
      end
      Sidekiq::Queues[job_class.queue_name].sole
    ensure
      Sidekiq::Queues.clear_all
    end
  end
end

RSpec.configure do |config|
  config.include SidekiqPayloads, type: :job
end

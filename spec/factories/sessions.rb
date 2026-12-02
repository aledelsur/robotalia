FactoryBot.define do
  factory :session do
    # Robotalia has a single owner, so sessions share that one user.
    user { User.owners.first || association(:user) }
  end
end

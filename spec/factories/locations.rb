FactoryBot.define do
  # Address and pickup facts are left blank so TheaterInfo keeps reading the
  # `test:` sentinels from config/server.yml.example when this is the home.
  factory :location do
    sequence(:name) { |n| "Building #{n}" }
  end
end

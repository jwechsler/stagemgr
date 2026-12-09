FactoryBot.define do
  factory :venue do
    sequence(:name) { |n| "Space #{n}" }
    sequence(:ordinal_sort) { |n| n.to_s }
    # The house's own building unless a spec says otherwise, so a factory venue
    # is not external.
    location { Location.home || FactoryBot.create(:location, home: true) }
    transient do
      seat_map_count { 1 }
    end

    after(:create) do |venue, evaluator|
      create_list(:seat_map, evaluator.seat_map_count, venue: venue)
    end
  end
end

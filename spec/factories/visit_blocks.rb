FactoryBot.define do
  factory :visit_block do
    location
    sequence(:title) { |n| "Visit block #{n}" }
    body { 'Some **markdown** about the visit.' }

    trait :seating_policy do
      kind { VisitBlock::SEATING_POLICY }
      body { nil }
    end
  end
end

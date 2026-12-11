FactoryBot.define do
  factory :visit_block do
    location
    sequence(:title) { |n| "Visit block #{n}" }
    body { 'Some **markdown** about the visit.' }

    trait :seating_policy do
      kind { VisitBlock::SEATING_POLICY }
      body { nil }
    end

    trait :digital_ticket do
      kind { VisitBlock::DIGITAL_TICKET }
      body { 'Show this code at the door.' }
    end
  end
end

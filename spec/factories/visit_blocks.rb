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

    trait :non_digital_ticket do
      kind { VisitBlock::NON_DIGITAL_TICKET }
      body { 'Collect your tickets at the box office.' }
    end
  end
end

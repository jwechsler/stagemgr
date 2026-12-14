FactoryBot.define do
  factory :scanner_device do
    sequence(:name) { |n| "Usher Phone #{n}" }
  end

  factory :ticket_scan do
    scanner_device
    order { nil }
    result { TicketScan::ADMITTED }
    scanned_at { Time.current }
    offline { false }
  end
end

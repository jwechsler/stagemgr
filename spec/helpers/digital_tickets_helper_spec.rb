require 'rails_helper'

# The public ticket page's lines once the order is Fulfilled: the performance
# in the house date and time format, and the seating read from the order's
# door_seating (the same hash the scanner reads).
RSpec.describe DigitalTicketsHelper, type: :helper do
  describe '#digital_ticket_performance_line' do
    it 'gives the day, date and curtain time in the house format' do
      performance = FactoryBot.build(:performance, performance_date: Date.new(2026, 12, 17),
                                                   performance_time: Time.zone.parse('2000-01-01 19:30'))

      expect(helper.digital_ticket_performance_line(performance)).to eq('Thursday, December 17 2026 7:30PM')
    end

    it 'has no padding before a two-digit hour or a single-digit one' do
      performance = FactoryBot.build(:performance, performance_date: Date.new(2027, 1, 3),
                                                   performance_time: Time.zone.parse('2000-01-01 14:00'))

      expect(helper.digital_ticket_performance_line(performance)).to eq('Sunday, January 03 2027 2:00PM')
    end

    it 'matches the performance formatted with to_formatted_s' do
      performance = FactoryBot.build(:performance, performance_date: Date.current + 7.days,
                                                   performance_time: Time.zone.parse('2000-01-01 20:00'))
      expected = "#{performance.performance_date.to_formatted_s(:long_with_day_of_week)} " \
                 "#{performance.performance_at.to_formatted_s(:hour_min).strip}"

      expect(helper.digital_ticket_performance_line(performance)).to eq(expected)
    end
  end

  describe '#digital_ticket_seating' do
    def order_with(seating)
      instance_double(TicketOrder, door_seating: seating)
    end

    it 'says "Your seat" for one reserved seat' do
      seating = helper.digital_ticket_seating(order_with(seating: 'reserved', seats: ['A-1']))

      expect(seating).to eq(label: 'Your seat', seats: ['A-1'])
    end

    it 'says "Your seats" for two reserved seats, keeping their order' do
      seating = helper.digital_ticket_seating(order_with(seating: 'reserved', seats: %w[A-1 A-2]))

      expect(seating).to eq(label: 'Your seats', seats: %w[A-1 A-2])
    end

    it 'has no label and no seats for reserved seating with no seat labels' do
      seating = helper.digital_ticket_seating(order_with(seating: 'reserved', seats: []))

      expect(seating[:label]).to be_blank
      expect(seating[:seats]).to eq([])
    end

    it 'counts one general admission ticket in the singular' do
      seating = helper.digital_ticket_seating(order_with(seating: 'general', ticket_count: 1))

      expect(seating).to eq(label: 'General admission · 1 ticket', seats: [])
    end

    it 'counts general admission tickets in the plural' do
      seating = helper.digital_ticket_seating(order_with(seating: 'general', ticket_count: 2))

      expect(seating).to eq(label: 'General admission · 2 tickets', seats: [])
    end
  end
end

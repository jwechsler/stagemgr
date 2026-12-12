require 'rails_helper'

RSpec.describe TicketAdmission do
  it 'defines the four admission values' do
    expect(described_class::ADMISSIONS.values).to eq(%w[in_person physical_only virtual other])
  end

  describe 'predicates' do
    # admission => [attended_in_person?, physical_only?, prints_ticket?]
    {
      'in_person' => [true, false, true],
      'physical_only' => [true, true, true],
      'virtual' => [false, false, false],
      'other' => [false, false, false]
    }.each do |admission, (attends, physical, prints)|
      [TicketClass, DefaultTicketClass, ResourcedTicketClass].each do |model|
        it "#{model.name} #{admission}: attended_in_person? #{attends}, physical_only? #{physical}, " \
           "prints_ticket? #{prints}" do
          ticket_class = model.new(admission: admission)

          expect(ticket_class.attended_in_person?).to be attends
          expect(ticket_class.physical_only?).to be physical
          expect(ticket_class.prints_ticket?).to be prints
        end
      end
    end
  end

  describe '.attended_in_person scope' do
    it 'returns the in_person and physical_only classes only' do
      production = FactoryBot.create(:production)
      classes = %w[in_person physical_only virtual other].to_h do |admission|
        [admission, FactoryBot.create(:ticket_class, production: production,
                                                     class_code: "ADM#{admission[0, 3].upcase}",
                                                     admission: admission)]
      end

      expect(production.ticket_classes.attended_in_person)
        .to include(classes['in_person'], classes['physical_only'])
      expect(production.ticket_classes.attended_in_person)
        .not_to include(classes['virtual'], classes['other'])
    end
  end

  describe '.admission_options' do
    it 'lists label/value pairs in form order' do
      expect(described_class.admission_options).to eq([%w[Digital/Physical in_person],
                                                       ['Physical Only', 'physical_only'],
                                                       %w[Virtual virtual],
                                                       %w[Other other]])
    end
  end

  describe '.admission_label' do
    it 'labels each stored value' do
      expect(described_class.admission_label('in_person')).to eq('Digital/Physical')
      expect(described_class.admission_label(:physical_only)).to eq('Physical Only')
      expect(described_class.admission_label('virtual')).to eq('Virtual')
      expect(described_class.admission_label('other')).to eq('Other')
    end

    it 'is nil for an unknown value' do
      expect(described_class.admission_label('bogus')).to be_nil
    end
  end

  describe '#admission_label' do
    it 'labels the record by its admission' do
      expect(TicketClass.new(admission: 'physical_only').admission_label).to eq('Physical Only')
      expect(DefaultTicketClass.new(admission: 'in_person').admission_label).to eq('Digital/Physical')
    end
  end
end

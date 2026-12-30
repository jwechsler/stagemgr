require 'rails_helper'

RSpec.describe LogFilterParameters do
  # The whole list as production has it: the shared list plus the production one.
  let(:production_filters) { Rails.application.config.filter_parameters + described_class.for('production') }
  let(:filter) { ActiveSupport::ParameterFilter.new(production_filters) }

  %w[uuid order_uuid ticket_order_uuid flex_pass_code member_code cart_token].each do |name|
    it "masks #{name} in production, at the top level and inside an order" do
      expect(filter.filter(name => 'v')).to eq(name => '[FILTERED]')
      expect(filter.filter('ticket_order' => { name => 'v' })).to eq('ticket_order' => { name => '[FILTERED]' })
    end
  end

  %w[id order_id ticket_order_id performance_id use_member_friend_code].each do |name|
    it "leaves #{name} readable in production" do
      expect(filter.filter(name => '42')).to eq(name => '42')
    end
  end

  it 'masks a uuid in the address of the "Started GET" line' do
    request = ActionDispatch::Request.new(
      Rack::MockRequest.env_for('/performances/7/seat_assignments?ticket_order_uuid=abc-123&order_id=42')
                       .merge('action_dispatch.parameter_filter' => production_filters)
    )

    expect(request.filtered_path)
      .to eq('/performances/7/seat_assignments?ticket_order_uuid=[FILTERED]&order_id=42')
  end

  it 'adds nothing in development and test' do
    expect([described_class.for('development'), described_class.for('test')]).to eq([[], []])
    current = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    expect(current.filter('order_uuid' => 'abc')).to eq('order_uuid' => 'abc')
  end
end

require 'rails_helper'

# The buttons under the general admin order form.
RSpec.describe 'admin/orders/_confirm_button', type: :view do
  let(:theater) { FactoryBot.create(:theater, accepts_donations: true) }
  let(:order) { FactoryBot.create(:donation_order, theater: theater, status: Order::HOLD) }

  def cancel_links_for(user)
    ability = Ability.new(user)
    allow(view).to receive(:can?) { |action, subject| ability.can?(action, subject) }
    form = nil
    view.simple_form_for(order, url: '/admin/orders') { |builder| form = builder }
    render partial: 'admin/orders/confirm_button', locals: { order_form: form }
    Nokogiri::HTML(rendered).css('a').select { |node| node.text.squish == 'Cancel Order' }.pluck('href')
  end

  it 'has Cancel Order on a held order for box office staff' do
    expect(cancel_links_for(FactoryBot.create(:user, :box_office))).to eq(["/admin/orders/#{order.id}/cancel"])
  end

  it 'has Cancel Order on a held order for an administrator' do
    expect(cancel_links_for(FactoryBot.create(:admin_user))).to eq(["/admin/orders/#{order.id}/cancel"])
  end

  it 'has no Cancel Order for a user who may not cancel the order' do
    expect(cancel_links_for(FactoryBot.create(:user, :producer, theaters: [theater]))).to be_empty
  end
end

require 'rails_helper'
require Rails.root.join('spec/support/hostile_text')

# The tag line under the patron's name on admin order pages.
RSpec.describe 'admin/address_tags/_tags_as_list', type: :view do
  include HostileText

  let(:theater) { FactoryBot.create(:theater, theater_class: Theater::VISITING) }
  let(:address) { FactoryBot.create(:address) }

  before do
    admin = FactoryBot.create(:admin_user)
    view.define_singleton_method(:current_user) { admin }
  end

  def render_tag(label:, value:, theater_name:)
    theater.update_columns(name: theater_name)
    address.address_tags.create!(tag_label: label, tag_value: value, theater: theater)
    render partial: 'admin/address_tags/tags_as_list', locals: { address_tags: address.address_tags.reload }
    rendered
  end

  it 'prints a hostile label, theater name and value as text' do
    expect(theater).not_to be_producing
    hostile = HostileText::HOSTILE

    expect_inert(render_tag(label: hostile, value: hostile, theater_name: hostile), times: 3)
  end

  it 'prints ordinary punctuation escaped once, inside the label pill' do
    typed = HostileText::ORDINARY
    html = render_tag(label: typed, value: typed, theater_name: typed)

    expect_escaped_once(html, times: 3)
    expect(Nokogiri::HTML.fragment(html).at_css('#address_tags i > span.label').text.strip)
      .to eq("#{typed} [#{typed}] (#{typed})")
  end
end

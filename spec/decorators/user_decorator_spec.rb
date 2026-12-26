require 'rails_helper'

RSpec.describe UserDecorator do
  describe '#privs' do
    it 'labels an administrator' do
      html = FactoryBot.create(:admin_user).decorate.privs

      expect(html).to include('<span class="success label">Administrator</span>')
    end

    it 'labels a theater user with each of their theaters' do
      theaters = [FactoryBot.create(:theater, name: 'North Company'), FactoryBot.create(:theater, name: 'South Company')]
      labels = Nokogiri::HTML.fragment(FactoryBot.create(:user, :producer, theaters: theaters).decorate.privs)
                             .css('span.label.secondary').map(&:text)

      expect(labels).to contain_exactly('North Company', 'South Company')
    end

    it 'shows a theater name containing markup as text' do
      theater = FactoryBot.create(:theater, name: 'Smith <b>& Sons</b>')
      html = FactoryBot.create(:user, :producer, theaters: [theater]).decorate.privs

      expect(html).to be_html_safe
      expect(html).to include('Smith &lt;b&gt;&amp; Sons&lt;/b&gt;')
      expect(Nokogiri::HTML.fragment(html).css('b')).to be_empty
    end
  end
end

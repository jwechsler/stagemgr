require 'rails_helper'

# apply_stylesheet_media_default is off, so a stylesheet_link_tag without
# media: would print too. Every screen-only sheet names media="screen";
# application stays media="all".
RSpec.describe 'Stylesheet media attributes', type: :request do
  def stylesheet_media(prefix)
    link = Nokogiri::HTML(response.body).css('link[rel="stylesheet"]').find do |l|
      File.basename(l['href'].to_s).start_with?("#{prefix}-", "#{prefix}.")
    end
    expect(link).not_to be_nil, "no stylesheet link for #{prefix} in the page"
    link['media']
  end

  it 'marks jquery-ui and backend as screen and application as all in the application layout' do
    user = FactoryBot.create(:user)
    post user_session_path, params: { user_session: { email: user.email, password: 'password' } }

    get current_user_account_path

    expect(response).to have_http_status(:ok)
    expect(stylesheet_media('jquery-ui')).to eq('screen')
    expect(stylesheet_media('backend')).to eq('screen')
    expect(stylesheet_media('application')).to eq('all')
  end

  it 'marks frontend as screen in the standalone layout' do
    get box_office_productions_path

    expect(response).to have_http_status(:ok)
    expect(stylesheet_media('frontend')).to eq('screen')
  end
end

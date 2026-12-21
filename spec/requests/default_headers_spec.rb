require 'rails_helper'

# The Rails 7.1 action_dispatch.default_headers set, in force since the
# defaults flip (new_framework_defaults_7_1.rb).
RSpec.describe 'Default response headers', type: :request do
  it 'sends the Rails 7.1 security headers on a public page' do
    get box_office_productions_path

    expect(response).to have_http_status(:ok)
    expect(response.headers).to include(
      'X-Frame-Options' => 'SAMEORIGIN',
      'X-XSS-Protection' => '0',
      'X-Content-Type-Options' => 'nosniff',
      'X-Permitted-Cross-Domain-Policies' => 'none',
      'Referrer-Policy' => 'strict-origin-when-cross-origin'
    )
  end

  it 'no longer sends X-Download-Options' do
    get box_office_productions_path

    expect(response.headers.keys.map(&:downcase)).not_to include('x-download-options')
  end
end

require 'rails_helper'

RSpec.describe 'The Stripe webhook', type: :request do
  let(:secret) { 'whsec_test' }
  let(:payload) do
    { id: 'evt_1', object: 'event', type: 'customer.created', data: { object: { id: 'cus_1', object: 'customer' } } }.to_json
  end

  around do |example|
    original = StripeEvent.signing_secrets
    StripeEvent.signing_secret = secret
    example.run
  ensure
    StripeEvent.signing_secrets = original
  end

  def deliver(signature)
    post '/stripecb', params: payload, headers: { 'CONTENT_TYPE' => 'application/json', 'HTTP_STRIPE_SIGNATURE' => signature }
  end

  def signature_with(key)
    time = Time.current
    digest = Stripe::Webhook::Signature.compute_signature(time, payload, key)
    Stripe::Webhook::Signature.generate_header(time, digest)
  end

  it 'accepts a signed event' do
    deliver(signature_with(secret))
    expect(response).to have_http_status(:ok)
  end

  it 'rejects an event signed with another key, or not signed' do
    deliver(signature_with('whsec_other'))
    expect(response).to have_http_status(:bad_request)
    deliver(nil)
    expect(response).to have_http_status(:bad_request)
  end
end

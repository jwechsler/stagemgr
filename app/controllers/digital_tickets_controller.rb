# The public page a digital ticket's QR code opens: the order's production,
# performance, seats and the code itself, with where the ticket stands.
# Read-only: it never changes the order. Only the usher app's authenticated
# scan admits anyone.
class DigitalTicketsController < ApplicationController
  layout Rails.configuration.x.server_config['ext_site_wrapper']

  before_action :keep_private

  def show
    token = params[:token].to_s
    @ticket_order = TicketOrder.find_by(ticket_token: token) if token.present?
    return render('/general/unavailable', status: :not_found) if @ticket_order.nil?

    @qr_src = DigitalTicket::QrCode.new(DigitalTicket.url_for(@ticket_order)).data_uri
  end

  private

  # A ticket page is for its holder: never indexed, never cached.
  def keep_private
    response.headers['X-Robots-Tag'] = 'noindex'
    no_store
  end
end

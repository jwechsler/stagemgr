# frozen_string_literal: true

# Parameters masked in the log for one environment only, on top of the list in
# config/initializers/filter_parameter_logging.rb. A module of its own, required
# by that initializer before the autoloaders are ready, so that the production
# list can be tested from the test environment.
module LogFilterParameters
  # An order's long id, flex pass codes and member codes, under every name a
  # form or an address gives them. Anchored: a plain name matches as a
  # substring. The numeric ids (id, order_id, ticket_order_id) stay readable.
  PRODUCTION = [
    /\Auuid\z/,
    /\Aorder_uuid\z/,
    /\Aticket_order_uuid\z/,
    /\Aflex_pass_code\z/,
    /\Amember_code\z/
  ].freeze

  def self.for(environment)
    environment.to_s == 'production' ? PRODUCTION : []
  end
end

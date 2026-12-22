class OrderDecorator < ApplicationDecorator
  delegate_all

  DIGITAL_ICON_LABEL = 'Digital ticket'.freeze
  DIGITAL_ICON_ATTRIBUTES = {
    'class' => 'digital-order-icon', 'viewBox' => '0 0 16 16', 'width' => '15', 'height' => '15',
    'fill' => 'none', 'stroke' => 'currentColor', 'stroke-width' => '1.5', 'stroke-linecap' => 'round',
    'stroke-linejoin' => 'round', 'role' => 'img', 'aria-label' => DIGITAL_ICON_LABEL
  }.freeze

  # Define presentation-specific methods here. Helpers are accessed through
  # `helpers` (aka `h`). You can override attributes, for example:
  #
  #   def created_at
  #     helpers.content_tag :span, class: 'time' do
  #       object.created_at.strftime("%a %m/%d/%y")
  #     end
  #   end

  # The order number linked to the order page, followed by a phone icon when
  # the order is a digital ticket order. Every admin order listing shows the
  # number through this method; sorting and searching use orders.id.
  def id
    h.safe_join([h.link_to(object.id, [:admin, object]), digital_icon].compact)
  end

  # A ticket order emailed as a QR code. Reads only the order's own column, so
  # the listing adds no query for it. Built with tag helpers: h.render returns
  # an empty string inside datatable JSON.
  def digital_icon
    return unless object.is_a?(TicketOrder) && object.digital_ticket?

    h.content_tag(:svg, DIGITAL_ICON_ATTRIBUTES) do
      h.safe_join([
                    h.content_tag(:title, DIGITAL_ICON_LABEL),
                    h.tag.rect(x: '4', y: '1.5', width: '8', height: '13', rx: '1.5'),
                    h.tag.path(d: 'M7 12.5h2')
                  ])
    end
  end

  def total_paid
    h.number_to_currency(object.total_paid)
  end

  def total
    h.number_to_currency(object.total)
  end

  # Listings: the status tag and the review flag. Digital delivery shows as
  # an icon after the order number (#id) instead.
  def status
    h.safe_join([status_label, review_label].compact, ' ')
  end

  def address
    if object.address.nil?
      '???'
    else
      display = ''
      unless object.hold_under.blank? || object.hold_under.eql?(object.address.full_name) || object.display_code.eql?('DONATION')
        display += "<br/>(h/u #{ERB::Util.html_escape(object.hold_under)})"
      end
      h.link_to(object.address.full_name, [:admin, object.address]) + h.raw(display)
    end
  end

  def seats
    object.seats.map { |s| s.seat.location }.sort.join(', ') unless object.seats.empty?
  end

  def description
    result = ''
    if (object.is_a? FlexPassOrder) && !object.flex_pass.nil? && !order.flex_pass.active?
      result = h.raw('<span class="label warning">Expired</span> ')
    end
    result + order.description
  end

  # Admin orders listing: the description followed by the date the order was
  # placed, e.g. "Muses on 09/20 14:30 (2 COMP), placed 09/19". The placed date
  # is created_at, the same value OrderReport and RevenueCalculator treat as the
  # order date.
  def description_with_placed_date
    description + ", placed #{object.created_at.to_date.to_formatted_s(:numeric_month_and_day)}"
  end

  private

  def status_label
    if (object.is_a? MembershipOrder) && !object.membership.nil?
      if object.membership.active?
        label(order.status, order_status_severity_class)
      elsif object.membership.pending?
        label(object.membership.status, 'secondary')
      else
        label(object.membership.status, 'alert')
      end
    else
      label(order.status, order_status_severity_class)
    end
  end

  # Reads only the order's own columns, so the listing adds no query for it.
  def review_label
    return unless object.needs_review?

    h.content_tag(:span, 'Review', class: 'label alert review-flag', title: object.review_reason)
  end

  def label(text, severity)
    h.content_tag(:span, text, class: "label #{severity}")
  end

  def order_status_severity_class
    case object.status
    when Order::FULFILLED
      'success'
    when Order::REFUNDED
      'alert'
    when Order::CANCELED
      'alert'
    when Order::HOLD
      'alert'
    when Order::PROCESSING
      'alert'
    else
      'secondary'
    end
  end
end

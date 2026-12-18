class VenueDecorator < ApplicationDecorator
  delegate_all

  def name
    h.link_to(object.name, [:admin, object])
  end

  def location_link
    h.link_to(object.location.standalone_name, [:admin, object.location])
  end

  # The box office whose printer prints this venue's tickets.
  def box_office
    h.venue_ticket_printer_label(object)
  end

  def dt_actions
    actions = []
    if h.current_user.can?(
      :edit, object
    )
      actions << ('<li>' + h.link_to('Edit', [:edit, :admin, object],
                                     id: "edit_#{object.name.downcase.gsub(' ', '_')}", class: 'tiny button') + '</li>')
    end
    if h.current_user.can?(
      :destroy, object
    )
      actions << ('<li>' + h.link_to('Destroy', [:admin, object], data: h.destroy_confirm_data, method: :delete,
                                                                  class: 'tiny alert button') + '</li>')
    end
    h.raw('<ul class="button-group">' + actions.join(' ') + '</ul>')
  end
end

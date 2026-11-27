Feature: Staff mark a wheelchair in use on a booked seat
  As a box office user who learns of a wheelchair after the booking
  I want to turn the wheelchair space on or off for the order's seat
  So that the block's overflow seat is held or put back on sale

  # Seat 1 (wheelchair) and seat 2 (overflow) share block W1. The switch is
  # app/views/admin/ticket_orders/_wheelchair_conversions.html.haml; the
  # staff-only map markers come from SeatMapHelper#seat_staff_modifiers.
  Background:
    Given a theater with reserved seating exists
    And a test performance "PROD01A" exists
    And the seat map for "Production One" is plotted
    And "ADULT" tickets are sold online with public credit card payments
    And seat 1 of the "Production One" map is a wheelchair seat in block "W1"
    And seat 2 of the "Production One" map is an overflow seat in block "W1"
    And I am a box office user
    And I am logged in

  Scenario: Staff turn wheelchair in use on and off
    Given a processed order for seat 1 of the "Production One" map at "PROD01A" paid in cash
    When I visit the admin page for that order
    Then the wheelchair switch shows the wheelchair seat "off"
    When I press "Turn on"
    Then the notice says the wheelchair space was set and the overflow seat is now held
    And the overflow seat is held by the house for "PROD01A"
    And the wheelchair switch shows the wheelchair seat "on"
    When I press "Turn off"
    Then the notice says the wheelchair space was removed and the overflow seat is back on sale
    And the overflow seat is available for "PROD01A"
    And the wheelchair switch shows the wheelchair seat "off"

  Scenario: An order with no wheelchair seat shows no switch
    Given a processed order for seat 3 of the "Production One" map at "PROD01A" paid in cash
    When I visit the admin page for that order
    Then the order page lists its seat but has no wheelchair switch

  Scenario: Turning on while the overflow seat is booked warns staff
    Given a processed order for seat 2 of the "Production One" map at "PROD01A" paid in cash
    And a processed order for seat 1 of the "Production One" map at "PROD01A" paid in cash
    When I visit the admin page for that order
    And I press "Turn on"
    Then the notice says the wheelchair space was set
    And the page warns that the overflow seat is already booked on the first order
    And the overflow seat is still sold for "PROD01A"

  @javascript
  Scenario: Staff see the seat markers, patrons do not
    Given seat 3 of the "Production One" map is a removable seat in block "W1"
    And a processed order for seat 1 of the "Production One" map at "PROD01A" paid in cash
    And that order's wheelchair seat is in use
    And the overflow seat is held by the house for "PROD01A"
    And a processed order for seat 4 of the "Production One" map at "PROD01A" paid in cash
    When I visit the admin page for that order
    And I open Change Seating
    Then Change Seating marks the wheelchair in use, overflow and removable seats
    And the Change Seating legend lists "Removable", "Overflow" and "Wheelchair in use"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the public seat map has no staff markers

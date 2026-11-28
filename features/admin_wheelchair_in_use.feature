Feature: Staff set the wheelchair on a booked seat
  As a box office user who learns of a wheelchair after the booking
  I want to mark the order's seat as remaining in the chair, transferring or not in use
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

  # Only "Remains in chair" holds the overflow seat; a transfer holds nothing.
  Scenario: Staff switch the wheelchair between remains, transfers and not in use
    Given a processed order for seat 1 of the "Production One" map at "PROD01A" paid in cash
    When I visit the admin page for that order
    Then the wheelchair switch shows the wheelchair seat "not in use"
    When I press "Remains in chair"
    Then the notice says the wheelchair space was set and the overflow seat is now held
    And the overflow seat is held by the house for "PROD01A"
    And the wheelchair switch shows the wheelchair seat "remains in wheelchair"
    When I press "Transfers"
    Then the notice says the patron transfers and the overflow seat is back on sale
    And the overflow seat is available for "PROD01A"
    And the wheelchair switch shows the wheelchair seat "transfers to seat"
    When I press "Not in use"
    Then the notice says the wheelchair space was removed
    And the overflow seat is available for "PROD01A"
    And the wheelchair switch shows the wheelchair seat "not in use"
    When I press "Remains in chair"
    Then the overflow seat is held by the house for "PROD01A"
    When I press "Not in use"
    Then the notice says the wheelchair space was removed and the overflow seat is back on sale
    And the overflow seat is available for "PROD01A"

  Scenario: An order with no wheelchair seat shows no switch
    Given a processed order for seat 3 of the "Production One" map at "PROD01A" paid in cash
    When I visit the admin page for that order
    Then the order page lists its seat but has no wheelchair switch

  Scenario: Remains in chair while the overflow seat is booked holds another seat of the block
    Given seat 3 of the "Production One" map is a removable seat in block "W1"
    And a processed order for seat 2 of the "Production One" map at "PROD01A" paid in cash
    And a processed order for seat 1 of the "Production One" map at "PROD01A" paid in cash
    When I visit the admin page for that order
    And I press "Remains in chair"
    Then the notice says the wheelchair space was set
    And the notice says the removable seat is now held and nothing needs reseating
    And the overflow seat is still sold for "PROD01A"
    And the removable seat is held by the house for "PROD01A"

  # Block W1 here has no other seat to give up.
  Scenario: Remains in chair while the overflow seat is booked warns staff
    Given a processed order for seat 2 of the "Production One" map at "PROD01A" paid in cash
    And a processed order for seat 1 of the "Production One" map at "PROD01A" paid in cash
    When I visit the admin page for that order
    And I press "Remains in chair"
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
    Then Change Seating shows the wheelchair in use as a taken seat and marks the overflow and removable seats
    And the Change Seating legend lists "Removable" and "Overflow" only
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the public seat map has no staff markers

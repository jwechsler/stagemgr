@javascript
Feature: A patron picks reserved seats on the public order page
  As a patron buying tickets for a reserved-seating performance
  I want the seat picker, its notices and Place Order to work on the public page
  So that I can choose my seats and buy them

  # The public order layout has no application bundle; it includes the
  # frontend bundle (one copy each of jQuery, jquery_ujs, Foundation and
  # reveal_confirm), and the page adds seat_assignment, which carries only the
  # seat picker's own code.
  Background:
    Given a theater with reserved seating exists
    And a test performance "PROD01A" exists
    And the seat map for "Production One" is plotted
    And "ADULT" tickets are sold online with public credit card payments
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the order page loads frontend.js and seat_assignment.js once each and no admin or application bundle
    And the seat picker's libraries are ready on the page's jQuery

  Scenario: Picking a seat and placing the order
    When I pick "Adult" for open seat 1
    Then open seat 1 has one ticket row
    When I enter my contact information
    And I enter a valid credit card as payment
    And I press "Review Order" with the form's submission held back
    Then jquery_ujs has disabled the "Review Order" button
    When I release the held-back form and press "Review Order"
    Then the picked seat has one line item on the order
    When I press "Order Tickets"
    Then I should see "Your ticket reservation has been made"

  Scenario: A seat taken by someone else shows one notice
    When I hold seat requests
    And I pick "Adult" for open seat 1
    Then 1 seat request is held
    When I reject held request 1 with status 422 and message "Sorry, that seat is no longer available"
    Then the page has one notice dialog, saying "Sorry, that seat is no longer available"
    And an alert said "Sorry, that seat is no longer available"
    And open seat 1 has no ticket rows

  Scenario: Wheelchair seats carry an icon and taken seats a cross
    Given seat 1 of the "Production One" map is a wheelchair seat
    And seat 2 of the "Production One" map is sold to another order for "PROD01A"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the wheelchair seat shows its wheelchair icon
    And the sold seat shows its cross and seat 3 of the "Production One" map does not
    And the seat map legend lists "Wheelchair accessible" and "Taken"

  # The ticket-type dialog's wheelchair choice (not using / transfer /
  # remain) shows only for a featured seat, and the choice is stored on that
  # seat's assignment.
  Scenario: Only a wheelchair seat's dialog offers the wheelchair choices
    Given seat 1 of the "Production One" map is a wheelchair seat
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    Then the ticket dialog offers the wheelchair choices, with "not using a wheelchair" selected
    When I close the ticket dialog
    And I open the ticket dialog for seat 3 of the "Production One" map
    Then the ticket dialog does not offer the wheelchair choices

  Scenario: An overflow seat shows the wheelchair icon and its dialog offers the wheelchair choices
    Given seat 1 of the "Production One" map is a wheelchair seat in block "W1"
    And seat 2 of the "Production One" map is an overflow seat in block "W1"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the overflow seat shows its wheelchair icon
    When I open the ticket dialog for seat 2 of the "Production One" map
    Then the ticket dialog offers the wheelchair choices, with "not using a wheelchair" selected
    When I choose to remain in my wheelchair
    And I select "Adult" in the ticket dialog
    Then the picked seat is held with a wheelchair space

  Scenario: Choosing to remain in the wheelchair stores it on the held seat
    Given seat 1 of the "Production One" map is a wheelchair seat
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I choose to remain in my wheelchair
    And I select "Adult" in the ticket dialog
    Then the picked seat is held with a wheelchair space

  Scenario: Choosing to transfer to the seat stores the transfer on the held seat
    Given seat 1 of the "Production One" map is a wheelchair seat
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I choose to transfer to the seat
    And I select "Adult" in the ticket dialog
    Then the picked seat is held with a transfer from a wheelchair

  Scenario: Leaving "not using a wheelchair" selected stores nothing
    Given seat 1 of the "Production One" map is a wheelchair seat
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I select "Adult" in the ticket dialog
    Then the picked seat is held without a wheelchair space

  Scenario: A wheelchair choice does not carry over to the next seat
    Given seat 1 of the "Production One" map is a wheelchair seat
    And seat 2 of the "Production One" map is a wheelchair seat
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I choose to remain in my wheelchair
    And I close the ticket dialog
    And I open the ticket dialog for seat 2 of the "Production One" map
    Then the ticket dialog offers the wheelchair choices, with "not using a wheelchair" selected
    When I select "Adult" in the ticket dialog
    Then the picked seat is held without a wheelchair space

  Scenario: The confirmation email names the wheelchair space
    Given seat 1 of the "Production One" map is a wheelchair seat
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I choose to remain in my wheelchair
    And I select "Adult" in the ticket dialog
    Then the picked seat is held with a wheelchair space
    When I enter my contact information
    And I enter a valid credit card as payment
    And I press "Review Order"
    And I press "Order Tickets"
    Then I should see "Your ticket reservation has been made"
    And the order's confirmation email says "A wheelchair space is set for" the picked seat

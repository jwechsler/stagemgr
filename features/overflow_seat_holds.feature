@javascript
Feature: Overflow seats are held while a patron remains in a wheelchair in their block
  As a box office
  I want an overflow seat taken off sale while a wheelchair uses its block
  So that nobody buys a seat the wheelchair space needs

  # Seat 1 (wheelchair) and seat 2 (overflow) share block W1; seat 3 is plain.
  # Only a patron who remains in the wheelchair puts the block in use; one
  # who transfers to the seat holds nothing.
  # See the header comment of app/models/overflow_hold.rb for the rule.
  Background:
    Given a theater with reserved seating exists
    And a test performance "PROD01A" exists
    And the seat map for "Production One" is plotted
    And "ADULT" tickets are sold online with public credit card payments
    And seat 1 of the "Production One" map is a wheelchair seat in block "W1"
    And seat 2 of the "Production One" map is an overflow seat in block "W1"

  Scenario: Completing an order remaining in the wheelchair holds the block's overflow seat
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I choose to remain in my wheelchair
    And I select "Adult" in the ticket dialog
    Then the picked seat is held with a wheelchair space
    And the overflow seat is available for "PROD01A"
    When I enter my contact information
    And I enter a valid credit card as payment
    And I press "Review Order"
    And I press "Order Tickets"
    Then I should see "Your ticket reservation has been made"
    And the picked seat is sold with a wheelchair space
    And the overflow seat is held by the house for "PROD01A"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the overflow seat shows as taken on the map and seat 3 of the "Production One" map is open
    When I open the ticket dialog for seat 3 of the "Production One" map
    And I select "Adult" in the ticket dialog
    Then the picked seat is held without a wheelchair space
    And seat 3 of the "Production One" map is mine and the overflow seat still shows as taken

  Scenario: Not using a wheelchair leaves the overflow seat on sale
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I select "Adult" in the ticket dialog
    Then the picked seat is held without a wheelchair space
    When I enter my contact information
    And I enter a valid credit card as payment
    And I press "Review Order"
    And I press "Order Tickets"
    Then I should see "Your ticket reservation has been made"
    And the overflow seat is available for "PROD01A"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the overflow seat is open on the map
    When I open the ticket dialog for seat 2 of the "Production One" map
    And I select "Adult" in the ticket dialog
    Then the picked seat is held without a wheelchair space

  Scenario: Transferring to the seat is recorded and leaves the overflow seat on sale
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I choose to transfer to the seat
    And I select "Adult" in the ticket dialog
    Then the picked seat is held with a transfer from a wheelchair
    When I enter my contact information
    And I enter a valid credit card as payment
    And I press "Review Order"
    And I press "Order Tickets"
    Then I should see "Your ticket reservation has been made"
    And the picked seat is sold with a transfer from a wheelchair
    And the overflow seat is available for "PROD01A"
    And the order's confirmation email says "We have noted that you will transfer from your wheelchair at" the picked seat
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the overflow seat is open on the map

  # The wheelchair in the overflow seat itself: the block gives up its
  # nearest other seat instead, here the wheelchair seat.
  Scenario: Remaining in the wheelchair in the overflow seat holds a neighbouring seat until refund
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 2 of the "Production One" map
    And I choose to remain in my wheelchair
    And I select "Adult" in the ticket dialog
    Then the picked seat is held with a wheelchair space
    When I enter my contact information
    And I enter a valid credit card as payment
    And I press "Review Order"
    And I press "Order Tickets"
    Then I should see "Your ticket reservation has been made"
    And the picked seat is sold with a wheelchair space
    And the wheelchair seat is held by the house for "PROD01A"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the wheelchair seat shows as taken on the map and seat 3 of the "Production One" map is open
    Given the picked seat's order is the ticket order
    And I am a box office user
    And I am logged in
    When I go to the admin order page for the ticket order
    And I follow "Refund Order"
    And I press "Process Refund"
    Then I should see "Order was successfully refunded"
    And the wheelchair seat is available for "PROD01A"
    And the overflow seat is available for "PROD01A"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the wheelchair seat is open on the map

  Scenario: Refunding the wheelchair order frees the overflow seat
    Given a cash-paid order for the wheelchair seat on "PROD01A" is completed with a wheelchair space
    And the overflow seat is held by the house for "PROD01A"
    And I am a box office user
    And I am logged in
    When I go to the admin order page for the ticket order
    And I follow "Refund Order"
    And I press "Process Refund"
    Then I should see "Order was successfully refunded"
    And the overflow seat is available for "PROD01A"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the overflow seat is open on the map

  # Block W1 here has no other seat to give up, so the overflow seat is
  # reported for the box office to reseat and nothing is held.
  Scenario: An overflow seat a patron already has stays theirs
    Given the overflow seat is sold to another order for "PROD01A"
    And a cash-paid order for the wheelchair seat on "PROD01A" is completed with a wheelchair space
    Then the overflow seat is still sold for "PROD01A"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the overflow seat shows as taken on the map and seat 3 of the "Production One" map is open

  # With seat 3 in the block too, the block gives up seat 3 instead.
  Scenario: An overflow seat another patron has stays theirs and a neighbouring seat is held
    Given seat 3 of the "Production One" map is a removable seat in block "W1"
    And the overflow seat is sold to another order for "PROD01A"
    And a cash-paid order for the wheelchair seat on "PROD01A" is completed with a wheelchair space
    Then the overflow seat is still sold for "PROD01A"
    And the removable seat is held by the house for "PROD01A"

  # One order has the wheelchair seat (remaining in the chair) and the
  # overflow seat (no wheelchair): the overflow seat is the patron's, so the
  # block gives up its other seat, seat 3.
  Scenario: Buying the wheelchair seat and the overflow seat together holds a neighbouring seat
    Given seat 3 of the "Production One" map is a removable seat in block "W1"
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I choose to remain in my wheelchair
    And I select "Adult" in the ticket dialog
    Then the picked seat is held with a wheelchair space
    When I open the ticket dialog for seat 2 of the "Production One" map
    And I select "Adult" in the ticket dialog
    Then the picked seat is held without a wheelchair space
    When I enter my contact information
    And I enter a valid credit card as payment
    And I press "Review Order"
    And I press "Order Tickets"
    Then I should see "Your ticket reservation has been made"
    And the overflow seat is still sold for "PROD01A"
    And the removable seat is held by the house for "PROD01A"

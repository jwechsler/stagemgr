@javascript
Feature: Overflow seats are held while their block's wheelchair seat is in use
  As a box office
  I want an overflow seat taken off sale while a wheelchair uses its block
  So that nobody buys a seat the wheelchair space needs

  # Seat 1 (wheelchair) and seat 2 (overflow) share block W1; seat 3 is plain.
  # See the header comment of app/models/overflow_hold.rb for the rule.
  Background:
    Given a theater with reserved seating exists
    And a test performance "PROD01A" exists
    And the seat map for "Production One" is plotted
    And "ADULT" tickets are sold online with public credit card payments
    And seat 1 of the "Production One" map is a wheelchair seat in block "W1"
    And seat 2 of the "Production One" map is an overflow seat in block "W1"

  Scenario: Completing a wheelchair order holds the block's overflow seat
    When I go to new web order for production "Production One" and performance "PROD01A"
    And I open the ticket dialog for seat 1 of the "Production One" map
    And I tick the wheelchair box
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

  Scenario: Without the wheelchair box the overflow seat stays on sale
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

  Scenario: An overflow seat a patron already has stays theirs
    Given the overflow seat is sold to another order for "PROD01A"
    And a cash-paid order for the wheelchair seat on "PROD01A" is completed with a wheelchair space
    Then the overflow seat is still sold for "PROD01A"
    When I go to new web order for production "Production One" and performance "PROD01A"
    Then the overflow seat shows as taken on the map and seat 3 of the "Production One" map is open

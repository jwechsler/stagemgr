Feature: Digital tickets
  As a patron at a venue that offers digital tickets
  I want my ticket emailed as a code I can show at the door
  So that I can skip the box office line, or still pick up paper if I prefer

  Background:
    Given a sample theater exists

  Scenario: Public checkout at a digital venue sends a digital ticket
    Given the venue offers digital tickets
    And I go to new web order for production "Production One" and performance "TEST01"
    Then I should see the delivery choice with "Email me a digital ticket" selected
    When I enter my contact information
    And I select "2" from "ticket_order_ticket_line_items_attributes_2_ticket_count"
    And I enter a valid credit card as payment
    And I press "Review Order"
    Then I should see "Tickets: digital ticket by email"
    When I press "Order Tickets"
    Then I should see "Your digital ticket has been emailed to"
    And I should not see "available for pickup"
    And the order should be a digital ticket
    And the confirmation email should contain the digital ticket

  Scenario: Public checkout choosing box office pickup
    Given the venue offers digital tickets
    And I go to new web order for production "Production One" and performance "TEST01"
    When I enter my contact information
    And I select "2" from "ticket_order_ticket_line_items_attributes_2_ticket_count"
    And I choose "Pick up at the box office"
    And I enter a valid credit card as payment
    And I press "Review Order"
    Then I should see "Tickets: pick up at the box office"
    When I press "Order Tickets"
    Then I should see "available for pickup"
    And I should not see "Your digital ticket has been emailed"
    And the order should be for box office pickup
    And the confirmation email should not contain a digital ticket

  Scenario: A venue without digital tickets offers no delivery choice
    Given I go to new web order for production "Production One" and performance "TEST01"
    Then I should not see the delivery choice
    When I enter my contact information
    And I select "2" from "ticket_order_ticket_line_items_attributes_2_ticket_count"
    And I enter a valid credit card as payment
    And I press "Review Order"
    And I press "Order Tickets"
    Then I should see "available for pickup"
    And the order should be for box office pickup
    And the confirmation email should not contain a digital ticket

  @javascript
  Scenario: Box office entry places a digital order when the patron has an email address
    Given the venue offers digital tickets
    And the system accepts checks
    And I am a box office user
    And I am logged in
    And I visit the new admin ticket order page
    Then I should see the delivery choice with "Pickup at box office" selected
    When I enter performance code "TEST01"
    And I enter 2 "CHEAP" tickets
    And I enter my contact information
    And I choose "Email a digital ticket"
    And I enter a check number "1224" as payment
    And I place the order
    Then I should see "Order was successfully processed"
    And the order should be a digital ticket

  @javascript
  Scenario: Box office entry refuses a digital order without an email address
    Given the venue offers digital tickets
    And the system accepts checks
    And I am a box office user
    And I am logged in
    And I visit the new admin ticket order page
    When I enter performance code "TEST01"
    And I enter 2 "CHEAP" tickets
    And I enter my contact information
    And I clear the patron's email
    And I choose "Email a digital ticket"
    And I enter a check number "1224" as payment
    And I place the order
    Then I should see "A digital ticket needs an email address to send it to."
    And no ticket order should have been placed

  @javascript
  Scenario: A pickup-only ticket class keeps the order at the box office
    Given the venue offers digital tickets
    And the "CHEAP" ticket class must be picked up at the box office
    And the system accepts checks
    And I am a box office user
    And I am logged in
    And I visit the new admin ticket order page
    When I enter performance code "TEST01"
    And I choose "Email a digital ticket"
    And I enter 2 "CHEAP" tickets
    Then the digital ticket choice should be disabled
    And I should see the pickup-only notice for "Cheap Ticket"
    When I enter my contact information
    And I force the digital ticket choice
    And I enter a check number "1224" as payment
    And I place the order
    Then I should see "Order was successfully processed"
    And the order should be for box office pickup

  Scenario: Box office switches a placed order between digital and pickup
    Given the venue offers digital tickets
    And a processed digital ticket order for performance "TEST01" exists
    And I am a box office user
    And I am logged in
    When I visit the admin page for the digital order
    Then I should see "Tickets: Digital ticket"
    When I choose "Pickup at box office"
    And I press "Save update"
    Then I should see "Tickets: Box office pickup"
    And the order should be for box office pickup
    When I choose "Email a digital ticket"
    And I press "Save update"
    Then I should see "Tickets: Digital ticket"
    And the order should be a digital ticket

  Scenario: Fulfill Order on a digital order switches it to pickup and prints it
    Given the venue offers digital tickets
    And a processed digital ticket order for performance "TEST01" exists
    And I am a box office user
    And I am logged in
    When I visit the admin page for the digital order
    And I follow "Fulfill Order"
    Then I should see "Switched to box office pickup."
    And the digital order should be switched to pickup and queued for printing

  Scenario: The public ticket page shows only the production and changes nothing
    Given the venue offers digital tickets
    And a processed digital ticket order for performance "TEST01" exists
    When I visit the ticket page for the digital order
    Then I should see only the production and the usher line
    And the digital order should be unchanged

  Scenario: An unknown ticket token gives the not-found page
    When I visit the ticket page for an unknown token
    Then I should get the not-found page

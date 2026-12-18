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
    And performance "TEST01" starts in 10 days
    And the system accepts checks
    And I am a box office user
    And I am logged in
    And I visit the new admin ticket order page
    Then I should see the delivery choice with "Pickup at box office" selected
    When I enter performance code "TEST01"
    Then I should see the delivery choice with "Email a digital ticket" selected
    And I enter 2 "CHEAP" tickets
    And I enter my contact information
    And I choose "Email a digital ticket"
    And I enter a check number "1224" as payment
    And I place the order
    Then I should see "Order was successfully processed"
    And the order should be a digital ticket

  @javascript
  Scenario: Box office entry places a digital order without an email address as pickup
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
    Then I should see "Order was successfully processed"
    And I should see "No email address was entered, so the tickets will be picked up at the box office."
    And the order should be for box office pickup

  @javascript
  Scenario: Box office entry defaults delivery by how soon the picked performance starts
    Given the venue offers digital tickets
    And performance "TEST01" starts in 10 days
    And a performance "TEST02" of production "TEST" starts in 30 minutes
    And I am a box office user
    And I am logged in
    And I visit the new admin ticket order page
    When I enter performance code "TEST01"
    Then I should see the delivery choice with "Email a digital ticket" selected
    When I enter performance code "TEST02"
    Then I should see the delivery choice with "Pickup at box office" selected
    When I enter performance code "TEST01"
    Then I should see the delivery choice with "Email a digital ticket" selected
    When I choose "Pickup at box office"
    And I enter performance code "TEST02"
    And I enter performance code "TEST01"
    Then I should see the delivery choice with "Pickup at box office" selected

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
    Then I should see "Digital ticket"
    And I should not see the delivery choice
    And I should not see "Issue Digital Ticket"
    When I note the emails sent so far
    And I follow "Issue Paper Ticket"
    Then I should see "This order is now a box office pickup. The digital ticket code will no longer admit."
    And I should see "Box office pickup"
    And I should not see "Issue Paper Ticket"
    And the digital order should be for box office pickup
    And no email should have been sent since
    When I follow "Issue Digital Ticket"
    Then I should see "Digital ticket issued. Resent confirmation email."
    And I should see "Digital ticket"
    And the digital order should be a digital ticket
    And the confirmation email sent since should contain the digital ticket

  Scenario: A pickup order whose patron has no email address cannot be issued a digital ticket
    Given the venue offers digital tickets
    And a processed pickup order without an email address for performance "TEST01" exists
    And I am a box office user
    And I am logged in
    When I visit the admin page for the order
    Then I should see "Box office pickup"
    And I should not see "Issue Digital Ticket"
    And I should not see "Issue Paper Ticket"

  Scenario: A digital order has no Fulfill Order button until it is issued on paper
    Given the venue offers digital tickets
    And a processed digital ticket order for performance "TEST01" exists
    And I am a box office user
    And I am logged in
    When I visit the admin page for the digital order
    Then I should see "Digital ticket"
    And I should not see "Fulfill Order"
    When I follow "Issue Paper Ticket"
    Then I should see "Box office pickup"
    And I should see "Fulfill Order"
    When I follow "Fulfill Order"
    Then the digital order should be switched to pickup and queued for printing

  Scenario: A paper order can be fulfilled without printing
    Given a processed pickup order without an email address for performance "TEST01" exists
    And I am a box office user
    And I am logged in
    When I visit the admin page for the order
    Then I should see "Fulfill Order"
    And I should see "Fulfill without printing"
    When I follow "Fulfill without printing"
    Then I should see "Order marked fulfilled. No tickets were printed."
    And the order should be fulfilled without a fulfillment method

  Scenario: The public ticket page shows only the production and changes nothing
    Given the venue offers digital tickets
    And a processed digital ticket order for performance "TEST01" exists
    When I visit the ticket page for the digital order
    Then I should see only the production and the usher line
    And the digital order should be unchanged

  Scenario: An unknown ticket token gives the not-found page
    When I visit the ticket page for an unknown token
    Then I should get the not-found page

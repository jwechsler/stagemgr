@javascript
Feature: Fulfill Selected on the orders list asks first
  As box office staff
  I want Fulfill Selected to ask before it sends orders to the printer
  So that a stray click does not print tickets

  Background:
    Given a sample theater exists
    And a processed pickup order for "Patron Fulfillson" at performance "TEST01" exists
    And I am logged in as an administrator
    And I go to the existing orders page
    And I select the order for "Fulfillson" in the orders list
    And I click the "Fulfill Selected" bulk action

  Scenario: Cancelling the confirmation leaves the order alone
    When I cancel fulfilling the selected orders
    Then the order should still be Processed with nothing queued for printing

  Scenario: Confirming sends the order to the printer
    When I confirm fulfilling the selected orders
    Then the order should be queued for printing

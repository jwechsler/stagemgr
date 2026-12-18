Feature: Scanner device venues
  In order to stop an usher at one room's door admitting tickets for another room
  As an administrator
  I want to assign each scanner device to a venue, or leave it on all venues

  Background:
    Given a sample theater exists
      And a venue "Studio One" exists
      And a venue "Studio Two" exists
      And I am an Administrator
      And I am logged in

  Scenario: The new device form defaults to All venues
    When I go to the new admin scanner device page
    Then "All venues" should be selected for "Venue"

  Scenario: An administrator adds a device for one venue and the list shows it
    When I go to the new admin scanner device page
      And I fill in "Name" with "Studio One door"
      And I select "Studio One" from "Venue"
      And I press "Add device"
     Then I should see the pairing QR
     When I go to the admin scanner devices page
     Then the scanner device "Studio One door" should be listed with venue "Studio One"

  Scenario: An administrator moves a device to All venues without re-pairing it
    Given a paired scanner device "Studio One door" for venue "Studio One" exists
      And I go to the admin scanner devices page
     When I follow "Studio One door"
      And I follow "Edit"
     Then "Studio One" should be selected for "Venue"
     When I select "All venues" from "Venue"
      And I press "Save device"
     Then I should see "Studio One door was saved."
      And I should see "Venue: All venues"
      And I should not see the pairing QR
      And the scanner device "Studio One door" should still be paired

  Scenario: A revoked device has no Edit button
    Given a paired scanner device "Old phone" for venue "Studio Two" exists
      And the scanner device "Old phone" is revoked
     When I go to the admin scanner devices page
      And I follow "Old phone"
     Then I should see "Venue: Studio Two"
      And I should not see a "Edit" link

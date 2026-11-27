Feature: Typed toolbar values apply when focus leaves the box in the seat map editor
  In order not to lose a value I typed into the editor toolbar
  As an administrator
  I want a typed value applied when I click elsewhere, to the seats I was editing

  Background:
    Given a sample theater exists
      And a venue "Main Stage" exists
      And the seat map for venue "Main Stage" is plotted
      And the seats of the seat map for venue "Main Stage" are all in zone "A"
      And I am an Administrator
      And I am logged in
      And I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors

  @javascript
  Scenario: Clicking another seat applies the typed zone to the seat selected while typing
     When I click the first seat in the seat map editor
      And I type "B" in the editor's Zone box
      And I click the second seat in the seat map editor
     Then the zone key should list:
       | label        | palette |
       | A (7 seats)  | 0       |
       | B (1 seat)   | 1       |
      And the editor's Zone box should show "A"
      And the editor should show unsaved changes
     When I save the seat map editor
     Then the first seat should be in zone "B" and the second in zone "A"
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Clicking Save straight after typing applies and saves the zone
     When I click the first seat in the seat map editor
      And I type "B" in the editor's Zone box
      And I save the seat map editor
     Then the first seat should be in zone "B" and the second in zone "A"
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Clicking the background applies the typed zone and clears the selection
     When I click the first seat in the seat map editor
      And I type "B" in the editor's Zone box
      And I click the background of the seat map editor
     Then the zone key should list:
       | label        | palette |
       | A (7 seats)  | 0       |
       | B (1 seat)   | 1       |
      And the seat map editor should have no seats selected
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Escape discards the typed zone
     When I click the first seat in the seat map editor
      And I type "B" in the editor's Zone box
      And I press Escape in the editor's Zone box
     Then the editor's Zone box should show "A"
      And the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
      And the editor should not show unsaved changes
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Clicking in and out of an untouched box changes nothing
     When I click the first seat in the seat map editor
      And I click into the editor's Zone box
      And I click the second seat in the seat map editor
     Then the editor's Zone box should show "A"
      And the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
      And the editor's Undo button should be disabled
      And the editor should not show unsaved changes
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: An invalid typed zone shows the error and is not applied
     When I click the first seat in the seat map editor
      And I type "**" in the editor's Zone box
      And I click the second seat in the seat map editor
     Then the editor status should be the error "Zone must be 1-2 characters A-Z or 0-9"
      And the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
      And the editor's Zone box should show "A"
      And the editor should not show unsaved changes
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: A typed block code applies on a background click like the zone
     When I click the first seat in the seat map editor
      And I type "w9" in the editor's Block box
      And I click the background of the seat map editor
     Then the editor status should be "Block W9 applied to 1 seat(s)"
     When I save the seat map editor
     Then the first seat should have feature "" and block "W9"
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Enter still applies the typed zone at once
     When I click the first seat in the seat map editor
      And I type "B" in the editor's Zone box
      And I press Enter in the editor's Zone box
     Then the editor status should be "Zone B applied to 1 seat(s)"
      And the zone key should list:
       | label        | palette |
       | A (7 seats)  | 0       |
       | B (1 seat)   | 1       |
      And the seat map editor should have raised no JavaScript errors

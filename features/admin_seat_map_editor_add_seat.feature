Feature: Cmd-click (macOS) or Ctrl-click (Windows, Linux) adds a seat in the seat map editor
  In order to add a seat to a seat map quickly
  As an administrator
  I want a modified click on an empty spot of the map to add a seat there

  Background:
    Given a sample theater exists
      And a venue "Main Stage" exists
      And the seat map for venue "Main Stage" is plotted
      And the seats of the seat map for venue "Main Stage" are all in zone "A"
      And I am an Administrator
      And I am logged in

  @javascript
  Scenario Outline: A <modifier>-click on an empty spot adds a seat there and Save stores it
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I <modifier>-click the map at 600, 500 in the seat map editor
     Then the zone key should list:
       | label        | palette |
       | A (9 seats)  | 0       |
      And the toolbar should show the added seat with the map's standard radius
      And the editor status should be "Edit its details in the toolbar."
      And the editor should show unsaved changes
     When I save the seat map editor
     Then the seat map should have 9 seats including the added seat in zone "A"
      And the seat map editor should have raised no JavaScript errors

    Examples:
      | modifier |
      | Cmd/Ctrl |
      | Cmd      |

  @javascript
  Scenario: Undo removes the added seat
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I Cmd/Ctrl-click the map at 600, 500 in the seat map editor
      And I press Undo in the seat map editor
     Then the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
      And the editor's Save button should be disabled
      And the editor should not show unsaved changes
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Cmd/Ctrl-click on an existing seat selects it and adds nothing
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I Cmd/Ctrl-click the second seat in the seat map editor
     Then the editor's Label box should show the second seat's label
      And the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
      And the editor should not show unsaved changes
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: A plain click on an empty spot adds nothing and clears the selection
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I click the first seat in the seat map editor
      And I click the map at 600, 500 in the seat map editor
     Then the seat map editor should have no seats selected
      And the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
      And the editor should not show unsaved changes
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: A Cmd/Ctrl-drag on the background selects the seats inside and adds nothing
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I Cmd/Ctrl-drag on the map from 50, 120 to 420, 280 in the seat map editor
     Then the editor's Row box should show "AA"
      And the editor's Number box should show "mult." and be disabled
      And the editor's Label box should show "mult." and be disabled
      And the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
      And the editor should not show unsaved changes
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Two Cmd/Ctrl-clicks add two seats with distinct labels
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I Cmd/Ctrl-click the map at 600, 500 in the seat map editor
      And I Cmd/Ctrl-click the map at 300, 650 in the seat map editor
     Then the zone key should list:
       | label        | palette |
       | A (10 seats) | 0       |
      And the toolbar should show the added seat with the map's standard radius
     When I save the seat map editor
     Then the seat map should have 10 seats including the added seats in zone "A"
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: A typed zone applies to the selected seat before the Cmd/Ctrl-click adds a seat
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I click the first seat in the seat map editor
      And I type "B" in the editor's Zone box
      And I Cmd/Ctrl-click the map at 600, 500 in the seat map editor
     Then the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
       | B (1 seat)   | 1       |
      And the toolbar should show the added seat with the map's standard radius
      And the editor's Zone box should show "A"
     When I save the seat map editor
     Then the first seat should be in zone "B" and the second in zone "A"
      And the seat map should have 9 seats including the added seat in zone "A"
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Adding a seat does not move the canvas
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I note the position of the seat map editor canvas
      And I Cmd/Ctrl-click the map at 600, 500 in the seat map editor
     Then the seat map editor canvas should not have moved
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: The added seat skips a label already used elsewhere on the map
    Given the label the next added seat would get is taken by the first seat of the seat map for venue "Main Stage"
      And I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I Cmd/Ctrl-click the map at 600, 500 in the seat map editor
     Then the added seat's label should not be the taken label
      And the toolbar should show the added seat with the map's standard radius
     When I save the seat map editor
     Then the seat map should have 9 seats including the added seat in zone "A"
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: The added seat takes the label style of the nearest seat
    Given the seats of the seat map for venue "Main Stage" are labelled "A-01", "A-02" and so on in row "A"
      And I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I Cmd/Ctrl-click the map at 600, 500 in the dash-labelled seat map editor
     Then the editor's Label box should show the added seat's label and its Number box the added seat's number
     When I save the seat map editor
     Then the seat map should have 9 seats including the added seat in zone "A"
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: The added seat in the nearest seat's label style skips a label taken in another row
    Given the seats of the seat map for venue "Main Stage" are labelled "A-01", "A-02" and so on in row "A"
      And the last seat of the seat map for venue "Main Stage" is in row "B" and holds the label row "A" would get next
      And I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I Cmd/Ctrl-click the map at 600, 500 in the dash-labelled seat map editor
     Then the editor's Label box should show the added seat's label and its Number box the added seat's number
      And the added seat should be numbered one past the taken label's number
     When I save the seat map editor
     Then the seat map should have 9 seats including the added seat in zone "A"
      And the seat map editor should have raised no JavaScript errors

Feature: Seat features and wheelchair blocks in the graphical seat map editor
  In order to mark wheelchair, removable and overflow seats
  As an administrator
  I want to tag seats with a feature and a block in the seat map editor

  Background:
    Given a sample theater exists
      And a venue "Main Stage" exists
      And the seat map for venue "Main Stage" is plotted
      And I am an Administrator
      And I am logged in

  @javascript
  Scenario: Admin tags a seat as a wheelchair seat in a block
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     Then the editor's Feature select should offer none, each seat feature and a disabled "mult."
     When I click the first seat in the seat map editor
      And I pick "wheelchair" in the editor's Feature select
     Then the editor status should be "Feature wheelchair applied to 1 seat(s)"
     When I enter "w1" in the editor's Block box
     Then the editor status should be "Block W1 applied to 1 seat(s)"
      And the editor should show unsaved changes
     When I save the seat map editor
     Then the first seat should have feature "wheelchair" and block "W1"
      And the seat map editor should have raised no JavaScript errors
     When I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
      And I click the first seat in the seat map editor
     Then the editor's Feature select should show "wheelchair"
      And the editor's Block box should show "W1"
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Admin clears a seat's feature and block
    Given the first seat of the seat map for venue "Main Stage" has feature "wheelchair" and block "W1"
      And I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I click the first seat in the seat map editor
     Then the editor's Feature select should show "wheelchair"
     When I pick "none" in the editor's Feature select
      And I enter "" in the editor's Block box
     Then the editor status should be "Block cleared on 1 seat(s)"
     When I save the seat map editor
     Then the first seat should have feature "" and block ""
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: The editor refuses an overflow seat with no block
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I click the first seat in the seat map editor
      And I pick "overflow" in the editor's Feature select
     Then the editor status should be the error "Give the seat(s) a block before marking them overflow"
      And the editor's Feature select should show "none"
      And the editor should not show unsaved changes
      And the first seat should have feature "" and block ""
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Saving an overflow seat whose block has no wheelchair seat shows the server's error
    Given I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I click the first seat in the seat map editor
      And I enter "W1" in the editor's Block box
      And I pick "overflow" in the editor's Feature select
      And I press Save in the seat map editor
     Then the editor status should be the error "Block W1 has an overflow seat but no wheelchair or removable seat."
      And the editor should show unsaved changes
      And the first seat should have feature "" and block ""
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Selecting seats with different features shows mult.
    Given the first seat of the seat map for venue "Main Stage" has feature "wheelchair" and block "W1"
      And I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I click the first seat in the seat map editor
     Then the editor's Feature select should show "wheelchair"
     When I shift-click the second seat in the seat map editor
     Then the editor's Feature select should show "mult."
      And the editor's Block box should show "mult."
      And the seat map editor should have raised no JavaScript errors

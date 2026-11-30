Feature: Zone key in the graphical seat map editor
  In order to tell the zones of a seat map apart while editing it
  As an administrator
  I want a key under the editor toolbar listing each zone's colour and seat count

  Background:
    Given a sample theater exists
      And a venue "Main Stage" exists
      And the seat map for venue "Main Stage" is plotted
      And I am an Administrator
      And I am logged in

  @javascript
  Scenario Outline: A single-zone map shows one zone entry and the lock entry whether or not it is presented as zoned
    Given the seats of the seat map for venue "Main Stage" are all in zone "A"
      And the seat map for venue "Main Stage" is <presented> as zoned
      And I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     Then the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
      And the seat map editor should have raised no JavaScript errors

    Examples:
      | presented     |
      | not presented |
      | presented     |

  @javascript
  Scenario: Stamping a new zone adds it to the key and undo removes it
    Given the seats of the seat map for venue "Main Stage" are all in zone "A"
      And I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     When I click the first seat in the seat map editor
      And I enter "B" in the editor's Zone box
     Then the zone key should list:
       | label        | palette |
       | A (7 seats)  | 0       |
       | B (1 seat)   | 1       |
      And the editor should show unsaved changes
     When I press Undo in the seat map editor
     Then the zone key should list:
       | label        | palette |
       | A (8 seats)  | 0       |
      And the seat map editor should have raised no JavaScript errors

  @javascript
  Scenario: Zones are listed in order and coloured by their position among the map's zones
    Given the seats of the seat map for venue "Main Stage" are all in zone "C"
      And the first 3 seats of the seat map for venue "Main Stage" are in zone "A"
      And I go to the seat map editor for venue "Main Stage"
      And the seat map editor has loaded 8 seats
      And I watch the seat map editor for JavaScript errors
     Then the zone key should list:
       | label        | palette |
       | A (3 seats)  | 0       |
       | C (5 seats)  | 1       |
      And the seat map editor should have raised no JavaScript errors
